import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/cache/cache_keys.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/trip_offline_ops.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_providers.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/models/user.dart';

import '../../helpers/fake_oauth.dart';

class _ControlledApiClient extends ApiClient {
  _ControlledApiClient() : super();

  final responses = <Completer<FlushResult>>[];
  var flushCalls = 0;

  @override
  Future<FlushResult> flushQueue() {
    final response = responses[flushCalls];
    flushCalls++;
    return response.future;
  }
}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late InMemoryCacheStore cache;
  late ProviderContainer container;

  QueuedMutation mut(String id) => QueuedMutation(
    id: id,
    method: 'POST',
    path: '/trips/t/days/1/entries',
    body: const {'title': 'x'},
    type: 'entry.add',
    cacheKey: cacheKeyFor('GET', '/trips/t/days', {'all': '1'}),
    args: const {'dayNum': 1},
    createdAt: 't',
  );

  setUp(() {
    dio = Dio(BaseOptions())..options.validateStatus = (_) => true;
    adapter = DioAdapter(dio: dio);
    cache = InMemoryCacheStore();
    container = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(
          ApiClient(dio: dio, cacheStore: cache),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  ConflictRecord conflict(String id) => ConflictRecord(
    id: id,
    type: 'entry.update',
    path: '/trips/t/entries/7',
    body: const {'title': 'B'},
    args: const {'entryId': 7},
    cacheKey: cacheKeyFor('GET', '/trips/t/days', {'all': '1'}),
    ours: const {'title': 'B'},
    theirs: const {'title': 'C'},
    newVersion: 5,
    conflictFields: const ['title'],
    createdAt: 't',
  );

  // offlinePendingCountProvider 是 StreamProvider(反應式),bare container 需有 listener
  // 才會跑 generator;listen + pump microtask 後讀當前值。
  Future<int> currentCount() async {
    container.listen(offlinePendingCountProvider, (_, _) {});
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return container.read(offlinePendingCountProvider).value ?? -1;
  }

  // syncConflictRecordsProvider 同為反應式 StreamProvider:需 listener 驅動 generator。
  Future<List<ConflictRecord>> currentConflicts() async {
    container.listen(syncConflictRecordsProvider, (_, _) {});
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return container.read(syncConflictRecordsProvider).value ?? const [];
  }

  test('同步有送出時重新讀取帳本', () async {
    final repo = _MockExpenseRepo();
    var reads = 0;
    when(() => repo.watchLedger('t')).thenAnswer((_) {
      reads++;
      return Stream.value(
        ExpenseLedger.fromJson(const {'tripId': 't', 'canWrite': true}),
      );
    });
    final scoped = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(
          ApiClient(dio: dio, cacheStore: cache),
        ),
        expenseRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(scoped.dispose);
    scoped.listen(expenseLedgerProvider('t'), (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(reads, 1);

    await cache.appendMutation(mut('ledger'));
    adapter.onPost(
      '/trips/t/days/1/entries',
      (s) => s.reply(200, {'ok': true}),
      data: Matchers.any,
    );
    await scoped.read(offlineSyncControllerProvider.notifier).sync();
    await Future<void>.delayed(Duration.zero);

    expect(reads, 2);
  });

  test('sync 成功 → 佇列清空、count 歸零', () async {
    await cache.appendMutation(mut('1'));
    adapter.onPost(
      '/trips/t/days/1/entries',
      (s) => s.reply(200, {'ok': true}),
      data: Matchers.any,
    );
    await container.read(offlineSyncControllerProvider.notifier).sync();
    expect(await currentCount(), 0);
  });

  test('前景由離線恢復連線時自動同步，首次線上事件不重複冷啟動同步', () async {
    await cache.appendMutation(mut('reconnect'));
    adapter.onPost(
      '/trips/t/days/1/entries',
      (server) => server.reply(200, {'ok': true}),
      data: Matchers.any,
    );
    final controller = container.read(offlineSyncControllerProvider.notifier);

    controller.handleNetworkAvailability(true);
    await Future<void>.delayed(Duration.zero);
    expect(await cache.readQueue(), hasLength(1));

    final finished = Completer<void>();
    container.listen(offlineSyncControllerProvider, (_, state) {
      if (!state.isLoading && !finished.isCompleted) finished.complete();
    });
    controller.handleNetworkAvailability(false);
    controller.handleNetworkAvailability(true);
    await finished.future;

    expect(await cache.readQueue(), isEmpty);
  });

  test('idle queue 自動同步失敗會進入 controller error state', () async {
    await cache.appendMutation(mut('existing'));
    adapter.onPost(
      '/trips/t/days/1/entries',
      (server) => server.throws(
        495,
        DioException(
          requestOptions: RequestOptions(path: '/trips/t/days/1/entries'),
          type: DioExceptionType.badCertificate,
        ),
      ),
      data: Matchers.any,
    );
    final failed = Completer<void>();
    container.listen(offlineSyncControllerProvider, (_, state) {
      if (state.hasError && !failed.isCompleted) failed.complete();
    });

    await container
        .read(apiClientProvider)
        .sendMutation(
          'POST',
          '/trips/t/days/1/entries',
          body: const {'title': 'later'},
          optimistic: OfflineOp(TripOfflineOps.entryAdd, 't', const {
            'dayNum': 1,
            'title': 'later',
          }),
        );
    await failed.future;

    expect(container.read(offlineSyncControllerProvider).hasError, isTrue);
    expect(await cache.readQueue(), hasLength(2));
  });

  test('重連發生在既有同步期間，會在該輪結束後補跑一次', () async {
    final controlledClient = _ControlledApiClient();
    final first = Completer<FlushResult>();
    final second = Completer<FlushResult>();
    controlledClient.responses.addAll([first, second]);
    final controlledContainer = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(controlledClient),
      ],
    );
    addTearDown(controlledContainer.dispose);
    final controller = controlledContainer.read(
      offlineSyncControllerProvider.notifier,
    );

    final initialSync = controller.sync();
    expect(controlledClient.flushCalls, 1);

    controller.handleNetworkAvailability(false);
    controller.handleNetworkAvailability(true);
    expect(controlledClient.flushCalls, 1);

    first.complete(FlushResult.empty);
    await initialSync;
    for (var attempt = 0; attempt < 10; attempt++) {
      if (controlledClient.flushCalls == 2) break;
      await Future<void>.delayed(Duration.zero);
    }
    expect(controlledClient.flushCalls, 2);

    second.complete(FlushResult.empty);
    await Future<void>.delayed(Duration.zero);
    expect(
      controlledContainer.read(offlineSyncControllerProvider),
      const AsyncData<void>(null),
    );
  });

  test('同步還沒回來就關閉：不丟錯誤，也不補跑', () async {
    for (final fails in [false, true]) {
      final client = _ControlledApiClient();
      final response = Completer<FlushResult>();
      client.responses.add(response);
      final closing = ProviderContainer(
        overrides: [
          cacheStoreProvider.overrideWithValue(cache),
          apiClientProvider.overrideWithValue(client),
        ],
      );
      final controller = closing.read(offlineSyncControllerProvider.notifier);
      final syncing = controller.sync();
      await controller.sync();

      closing.dispose();
      if (fails) {
        response.completeError(Exception('offline'));
      } else {
        response.complete(FlushResult.empty);
      }

      await expectLater(syncing, completes, reason: '同步失敗：$fails');
      await Future<void>.delayed(Duration.zero);
      expect(client.flushCalls, 1);
    }
  });

  // 衝突真相源改為持久化 conflict store(flushQueue/_tryRebase 寫入,api 層測試覆蓋);
  // 此處驗證 syncConflictRecordsProvider 反應式反映 store 內容與變動。
  test('syncConflictRecordsProvider 反映 conflict store 並反應式更新', () async {
    expect(await currentConflicts(), isEmpty);

    await cache.appendConflict(conflict('1'));
    expect((await currentConflicts()).map((c) => c.id), ['1']);

    await cache.removeConflict('1');
    expect(await currentConflicts(), isEmpty);
  });

  test('offlinePendingCountProvider 反映佇列筆數', () async {
    await cache.appendMutation(mut('1'));
    await cache.appendMutation(mut('2'));
    expect(await currentCount(), 2);
  });

  test('入隊後 count 反應式更新(無需手動 invalidate)', () async {
    container.listen(offlinePendingCountProvider, (_, _) {});
    expect(await currentCount(), 0);
    await cache.appendMutation(mut('x')); // 模擬離線寫入入隊
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(container.read(offlinePendingCountProvider).value, 1);
  });

  test('正在登入、還沒確認身分時不送出；換了帳號就不送前一個人的修改', () async {
    final sent = <String>[];
    dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (o, h) {
          sent.add(o.path);
          h.resolve(
            Response(requestOptions: o, statusCode: 200, data: const {}),
          );
        },
      ),
    );
    await cache.writeResponse('__cache_owner__', 'A|a@x.com');
    await cache.appendMutation(mut('1'));
    final repo = _MockAuthRepo();
    final identified = Completer<UserInfo?>();
    when(repo.currentUser).thenAnswer((_) => identified.future);
    final scoped = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(
          ApiClient(dio: dio, cacheStore: cache),
        ),
        authRepositoryProvider.overrideWithValue(repo),
        ...fakeBrowserLoginOverrides(),
      ],
    );
    addTearDown(scoped.dispose);
    expect(await scoped.read(authStateProvider.future), isNull);
    final signingIn = scoped
        .read(authStateProvider.notifier)
        .signInWithBrowser();
    await pumpEventQueue();
    final syncing = scoped.read(offlineSyncControllerProvider.notifier).sync();
    await pumpEventQueue();
    expect(sent, isEmpty);

    identified.complete(const UserInfo(id: 'B', email: 'b@x.com'));
    await signingIn;
    await syncing;
    expect(sent, isEmpty);
    expect(await cache.readQueue(), isEmpty);
  });
}
