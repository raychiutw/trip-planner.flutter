import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/expense_offline_ops.dart';
import 'package:tripline/api/oauth/oauth_config.dart';
import 'package:tripline/api/oauth/oauth_providers.dart';
import 'package:tripline/api/oauth/oauth_repository.dart';
import 'package:tripline/api/oauth/oauth_token_store.dart';
import 'package:tripline/api/oauth/stored_bearer_token_source.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/oauth_tokens.dart';
import 'package:tripline/models/user.dart';

class _Repo extends Mock implements OAuthRepository {}

OAuthTokens _tokens(
  String who,
  String n, {
  bool identified = true,
}) => OAuthTokens(
  accessToken: 'AT-$who$n',
  refreshToken: 'RT-$who$n',
  idToken: identified
      ? 'h.${base64Url.encode(utf8.encode(jsonEncode({'sub': who, 'email': '$who@x.com', 'aud': OAuthConfig.clientId, 'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000}))).replaceAll('=', '')}.s'
      : null,
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
);

void main() {
  late InMemoryOAuthTokenStore store;
  late _Repo repo;
  late InMemoryCacheStore cache;
  late ProviderContainer container;
  late StoredBearerTokenSource source;
  late ApiClient client;
  late Dio dio;

  /// 每個請求的方法、路徑與憑證。
  late List<String> sent;
  late Future<Response<dynamic>> Function(RequestOptions) answer;

  Response<dynamic> reply(RequestOptions o, int status, Object? data) =>
      Response(requestOptions: o, statusCode: status, data: data);

  setUp(() {
    store = InMemoryOAuthTokenStore();
    repo = _Repo();
    cache = InMemoryCacheStore();
    sent = [];
    answer = (o) async => reply(o, 200, {'ok': true});
    when(
      () => repo.refresh(
        refreshToken: any(named: 'refreshToken'),
        clientId: any(named: 'clientId'),
        proofKey: any(named: 'proofKey'),
      ),
    ).thenAnswer((i) async {
      final old = i.namedArguments[#refreshToken] as String;
      return _tokens(old.contains('A') ? 'A' : 'B', '2');
    });
    container = ProviderContainer(
      overrides: [
        oauthTokenStoreProvider.overrideWithValue(store),
        oauthRepositoryProvider.overrideWithValue(repo),
        cacheStoreProvider.overrideWithValue(cache),
      ],
    );
    addTearDown(container.dispose);
    source = container.read(bearerTokenSourceProvider);
    dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) async {
            sent.add('${o.method} ${o.path} ${o.headers['Authorization']}');
            try {
              h.resolve(await answer(o));
            } on DioException catch (e) {
              h.reject(e);
            }
          },
        ),
      );
    client = ApiClient(dio: dio, bearerSource: source, cacheStore: cache);
  });

  /// 重開 App：只有落地的憑證與快取還在。
  void reopenApp() {
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        oauthTokenStoreProvider.overrideWithValue(store),
        oauthRepositoryProvider.overrideWithValue(repo),
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWith((_) => client),
      ],
    );
    addTearDown(container.dispose);
    source = container.read(bearerTokenSourceProvider);
    client = ApiClient(dio: dio, bearerSource: source, cacheStore: cache);
  }

  const patch = LedgerOp.patch(LedgerCollection.expenses, 'x', 1, {
    'amount': 5,
  });

  Future<void> queueEdit() async {
    final op = ExpenseOfflineOps.forOp('t', patch);
    await cache.appendMutation(
      QueuedMutation(
        id: 'q',
        method: 'PATCH',
        path: '/trips/t/expenses/x',
        body: const {'amount': 5, 'expectedVersion': 1},
        type: op.type,
        cacheKey: op.cacheKey,
        args: const {
          'id': 'x',
          'body': {'amount': 5},
          'expectedVersion': 1,
        },
        createdAt: DateTime.now().toIso8601String(),
        base: const {'amount': 1},
        entered: const {'amount': 1},
      ),
    );
  }

  group('A 的請求還在路上，換成 B 登入後才收到 401', () {
    final writes = <String, Future<void> Function()>{
      '連線直接送出的修改': () => client.sendMutation(
        'PATCH',
        '/trips/t/expenses/x',
        body: const {'amount': 5, 'expectedVersion': 1},
        optimistic: ExpenseOfflineOps.forOp('t', patch),
      ),
      '佇列同步': () async {
        await queueEdit();
        await client.flushQueue();
      },
      '一般寫入': () => client.post('/trips/t/share', body: const {'x': 1}),
      '刪除': () => client.delete('/trips/t/entries/1'),
      '串流': () => client.getTextStream('/trips/t/events').drain<void>(),
    };
    final leave = <String, Future<void> Function()>{
      '登出': () => source.clear(),
      '保留生物辨識的登出': () => source.seal(),
    };
    for (final write in writes.entries) {
      for (final out in leave.entries) {
        test('${write.key}（${out.key}）：不用 B 的身分重送', () async {
          await source.adopt(_tokens('A', '1'));
          final started = Completer<void>();
          final hold = Completer<void>();
          answer = (o) async {
            if (!started.isCompleted) started.complete();
            await hold.future;
            if (o.responseType == ResponseType.stream) {
              return reply(o, 401, ResponseBody.fromString('{}', 401));
            }
            return reply(o, 401, {
              'error': {'code': 'AUTH_INVALID', 'message': 'x'},
            });
          };
          final done = write.value().then<Object?>(
            (_) => null,
            onError: (Object e) => e,
          );
          await started.future;
          await out.value();
          await cache.clear();
          await source.adopt(_tokens('B', '1'));
          hold.complete();
          await done;
          expect(sent, hasLength(1));
          expect(sent.single, contains('AT-A1'));
          expect(await source.accessToken(), 'AT-B1');
        });
      }
    }
  });

  test('同一次登入期間收到 401：換新 token 後照常重送', () async {
    await source.adopt(_tokens('A', '1'));
    answer = (o) async => o.headers['Authorization'] == 'Bearer AT-A1'
        ? reply(o, 401, {
            'error': {'code': 'AUTH_INVALID', 'message': 'x'},
          })
        : reply(o, 200, {'ok': true});
    expect(await client.post('/trips/t/share', body: const {}), {'ok': true});
    expect(sent.last, contains('AT-A2'));
  });

  test('請求還在等 token 時換了人：不用 B 的身分送出', () async {
    await source.adopt(_tokens('A', '1'));
    final sending = client
        .post('/trips/t/share', body: const {})
        .then<Object?>((_) => null, onError: (Object e) => e);
    final leaving = source.clear();
    final entering = source.adopt(_tokens('B', '1'));
    final result = await sending;
    await leaving;
    await entering;
    expect(sent.where((s) => s.contains('AT-B')), isEmpty);
    expect(result, isA<ApiError>());
  });

  group('A 換 token 還在路上時換成 B', () {
    late Completer<OAuthTokens> hold;

    setUp(() async {
      hold = Completer();
      when(
        () => repo.refresh(
          refreshToken: 'RT-A1',
          clientId: any(named: 'clientId'),
          proofKey: any(named: 'proofKey'),
        ),
      ).thenAnswer((_) => hold.future);
      await source.adopt(_tokens('A', '1'));
    });

    test('晚到的成功不會蓋掉 B 的憑證', () async {
      final refreshing = source.refresh();
      await pumpEventQueue();
      await source.clear();
      await source.adopt(_tokens('B', '1'));
      hold.complete(_tokens('A', '2'));
      expect(await refreshing, isFalse);
      expect(await source.accessToken(), 'AT-B1');
      expect((await store.read())!.refreshToken, 'RT-B1');
    });

    test('晚到的拒絕不會把 B 登出', () async {
      var signedOut = 0;
      source.signedOut.listen((_) => signedOut++);
      final refreshing = source.refresh();
      await pumpEventQueue();
      await source.clear();
      await source.adopt(_tokens('B', '1'));
      hold.completeError(const ApiError(status: 401, code: 'x', message: 'x'));
      expect(await refreshing, isFalse);
      expect(await source.accessToken(), 'AT-B1');
      expect(signedOut, 0);
    });

    test('B 需要換 token 時用自己的，不共用 A 那一次', () async {
      final refreshing = source.refresh();
      await pumpEventQueue();
      await source.clear();
      await source.adopt(_tokens('B', '1'));
      expect(await source.refresh(), isTrue);
      expect(await source.accessToken(), 'AT-B2');
      hold.complete(_tokens('A', '2'));
      await refreshing;
      expect(await source.accessToken(), 'AT-B2');
    });
  });

  test('A 的刪除在 B 登入後才成功：不動 B 的修改與快取', () async {
    await source.adopt(_tokens('A', '1'));
    final hold = Completer<void>();
    answer = (o) async {
      await hold.future;
      return reply(o, 200, {'ok': true});
    };
    final deleting = client.delete('/trips/t/expenses/x');
    await pumpEventQueue();
    await source.clear();
    await cache.clear();
    await source.adopt(_tokens('B', '1'));
    await queueEdit();
    await cache.writeResponse('GET /trips/t/ledger', {'tripId': 't'});
    hold.complete();
    await deleting;
    expect(await cache.readQueue(), hasLength(1));
    expect(await cache.readResponse('GET /trips/t/ledger'), isNotNull);
  });

  group('A 被登出但修改還沒送出', () {
    setUp(() async {
      await cache.writeResponse('__cache_owner__', 'A|A@x.com');
      await queueEdit();
    });

    test('B 登入：先清掉 A 的修改，B 的 token 才能用', () async {
      final adopting = source.adopt(_tokens('B', '1'));
      final flushing = client.flushQueue();
      await adopting;
      await client.flushQueue();
      await flushing;
      expect(sent.where((s) => s.contains('AT-B')), isEmpty);
      expect(await cache.readQueue(), isEmpty);
    });

    test('A 重新登入：修改還在，照常送出', () async {
      await source.adopt(_tokens('A', '2'));
      await client.flushQueue();
      expect(sent.single, contains('AT-A2'));
    });

    test('認不出是誰時先不清，等確認身分', () async {
      await source.adopt(_tokens('B', '1', identified: false));
      expect(await cache.readQueue(), hasLength(1));
    });
  });

  group('登入後認不出是誰，前一個帳號 A 的修改還沒送出', () {
    late Future<Response<dynamic>> Function(RequestOptions) whoAmI;

    Map<String, Object?> account(String who) => {
      'id': who,
      'email': '$who@x.com',
    };
    final failures =
        <String, Future<Response<dynamic>> Function(RequestOptions)>{
          '401': (o) async => reply(o, 401, {
            'error': {'code': 'AUTH_REQUIRED', 'message': 'x'},
          }),
          '503': (o) async => reply(o, 503, {
            'error': {'code': 'SYS_UNAVAILABLE', 'message': 'x'},
          }),
          '離線': (o) async => throw DioException.connectionError(
            requestOptions: o,
            reason: 'offline',
          ),
        };

    Future<UserInfo?> resolve() async {
      container.invalidate(authStateProvider);
      return container
          .read(authStateProvider.future)
          .then<UserInfo?>((user) => user, onError: (Object _) => null);
    }

    Iterable<String> edits() => sent.where((s) => s.startsWith('PATCH'));

    setUp(() async {
      when(
        () => repo.refresh(
          refreshToken: any(named: 'refreshToken'),
          clientId: any(named: 'clientId'),
          proofKey: any(named: 'proofKey'),
        ),
      ).thenAnswer((i) async {
        final old = i.namedArguments[#refreshToken] as String;
        return _tokens(old.contains('A') ? 'A' : 'B', '2', identified: false);
      });
      reopenApp();
      await cache.writeResponse('__cache_owner__', 'A|A@x.com');
      await cache.writeResponse('GET /oauth/userinfo', account('A'));
      await queueEdit();
      answer = (o) => o.path == '/oauth/userinfo'
          ? whoAmI(o)
          : Future.value(reply(o, 200, {'ok': true}));
    });

    for (final MapEntry(key: name, value: failure) in failures.entries) {
      test('查詢帳號 $name：確認前不送出，重開 App 也一樣', () async {
        whoAmI = failure;
        await source.adopt(_tokens('B', '1', identified: false));
        expect(await resolve(), isNull);
        await client.flushQueue();
        reopenApp();
        expect(await resolve(), isNull);
        await client.flushQueue();
        expect(edits(), isEmpty);
        expect(await cache.readQueue(), hasLength(1));
      });

      test('查詢帳號 $name 之後查到是 B：清掉 A 的修改，不送出', () async {
        whoAmI = failure;
        await source.adopt(_tokens('B', '1', identified: false));
        await resolve();
        await client.flushQueue();
        whoAmI = (o) async => reply(o, 200, account('B'));
        expect((await resolve())?.id, 'B');
        await client.flushQueue();
        expect(edits(), isEmpty);
        expect(await cache.readQueue(), isEmpty);
      });

      test('查詢帳號 $name 之後查到還是 A：這時才送出', () async {
        whoAmI = failure;
        await source.adopt(_tokens('A', '2', identified: false));
        await resolve();
        await client.flushQueue();
        expect(edits(), isEmpty);
        whoAmI = (o) async => reply(o, 200, account('A'));
        expect((await resolve())?.id, 'A');
        await client.flushQueue();
        expect(edits().single, contains('AT-A2'));
        expect(await cache.readQueue(), isEmpty);
      });
    }

    test('A 沒有重新登入、離線開啟：恢復連線後照常送出', () async {
      whoAmI = failures['離線']!;
      await store.write(_tokens('A', '1', identified: false));
      expect((await resolve())?.id, 'A');
      await client.flushQueue();
      expect(edits(), hasLength(1));
    });

    test('同步到一半換成認不出的帳號：剩下的不用新帳號送出', () async {
      await source.adopt(_tokens('A', '1'));
      final first = (await cache.readQueue()).single;
      await cache.appendMutation(
        QueuedMutation(
          id: 'q2',
          method: 'PATCH',
          path: '/trips/t/expenses/y',
          body: first.body,
          type: first.type,
          cacheKey: first.cacheKey,
          args: {...first.args, 'id': 'y'},
          createdAt: first.createdAt,
          base: first.base,
          entered: first.entered,
        ),
      );
      final started = Completer<void>();
      final hold = Completer<void>();
      answer = (o) async {
        if (!started.isCompleted) started.complete();
        await hold.future;
        return reply(o, 200, {'ok': true});
      };
      final flushing = client.flushQueue();
      await started.future;
      await source.adopt(_tokens('B', '1', identified: false));
      hold.complete();
      await flushing;
      expect(sent.where((s) => s.contains('AT-B')), isEmpty);
      expect(await cache.readQueue(), hasLength(1));
    });

    test('A 的帳號查詢在 B 登入後才回來：不算確認過', () async {
      final asked = Completer<void>();
      final hold = Completer<void>();
      whoAmI = (o) async {
        if (!asked.isCompleted) asked.complete();
        await hold.future;
        return reply(o, 200, account('A'));
      };
      await store.write(_tokens('A', '1', identified: false));
      final resolving = resolve();
      await asked.future;
      await source.adopt(_tokens('B', '1', identified: false));
      hold.complete();
      await resolving;
      await client.flushQueue();
      expect(edits(), isEmpty);
      expect(await cache.readQueue(), hasLength(1));
    });
  });
}
