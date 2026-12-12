import 'package:flutter/cupertino.dart' show CupertinoAlertDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/account/third_party_access_widgets.dart';
import 'package:tripline/features/bot/connect/bot_connect_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

String _isoFromNow(Duration offset) =>
    DateTime.now().toUtc().add(offset).toIso8601String();

void main() {
  late MockAccountRepository repository;
  late List<String?> clipboard;

  setUpAll(() => registerFallbackValue(const TripRange.all()));

  const trips = [
    TripSummary(tripId: 'okinawa', name: '沖繩五日自駕', role: 'owner'),
    TripSummary(tripId: 'kyoto', name: '京都賞楓', role: 'viewer'),
  ];

  final oldToken = AccessToken(
    id: 'at_old',
    name: '個人筆記同步',
    tokenHint: 'b21c',
    scopes: const ['trips:read', 'trips:write', 'favorites:read'],
    tripRange: const TripRange.selected(['kyoto']),
    expiresAt: _isoFromNow(const Duration(days: 5)),
    createdAt: _isoFromNow(const Duration(days: -55)),
  );

  CreatedAccessToken createdToken(String name) => CreatedAccessToken(
    token: 'tripline_pat_SECRET1234',
    accessToken: AccessToken(
      id: 'at_new',
      name: name,
      tokenHint: '1234',
      scopes: const ['trips:read'],
      tripRange: const TripRange.all(),
      expiresAt: _isoFromNow(const Duration(days: 30)),
      createdAt: _isoFromNow(Duration.zero),
    ),
  );

  setUp(() {
    repository = MockAccountRepository();
    when(
      () => repository.fetchAccessTokens(),
    ).thenAnswer((_) async => [oldToken]);
    when(() => repository.revokeAccessToken(any())).thenAnswer((_) async {});
    when(() => repository.fetchConnectedApps()).thenAnswer((_) async => []);
    when(
      () => repository.createAccessToken(
        name: any(named: 'name'),
        scopes: any(named: 'scopes'),
        tripRange: any(named: 'tripRange'),
        expiresInDays: any(named: 'expiresInDays'),
      ),
    ).thenAnswer(
      (invocation) async =>
          createdToken(invocation.namedArguments[#name] as String),
    );
    clipboard = [];
  });

  Future<void> pumpFlow(
    WidgetTester tester, {
    String location = '/bot/connect',
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final router = GoRouter(
      initialLocation: '/bot',
      routes: [
        GoRoute(
          path: '/bot',
          builder: (context, state) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push(location),
                child: const Text('bot-list'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/bot/connect',
          pageBuilder: (context, state) => MaterialPage<void>(
            fullscreenDialog: true,
            child: BotConnectScreen(
              fromTokenId: state.uri.queryParameters['from'],
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          accountRepositoryProvider.overrideWithValue(repository),
          myTripsProvider.overrideWith((ref) => Stream.value(trips)),
        ],
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('bot-list'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) => tapKey(tester, 'bot-connect-next');

  bool primaryEnabled(WidgetTester tester, String key) {
    final button = find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    return tester.widget<ButtonStyleButton>(button.first).enabled;
  }

  bool scopeOn(WidgetTester tester, String scope) => tester
      .widget<Switch>(find.byKey(ValueKey('bot-connect-scope-$scope')))
      .value;

  group('第一步選擇連線方式', () {
    testWidgets('列出登入授權與存取權杖，各自說明並舉例適合的 Bot', (tester) async {
      await pumpFlow(tester);

      expect(find.text('接上新的 Bot'), findsOneWidget);
      expect(find.text('選擇連線方式'), findsOneWidget);
      expect(find.text('登入授權（OAuth）'), findsOneWidget);
      expect(find.textContaining('例如 Claude、ChatGPT'), findsOneWidget);
      expect(find.text('存取權杖'), findsOneWidget);
      expect(find.textContaining('例如 MuseBot、群組聊天 bot、自己寫的腳本'), findsOneWidget);
      expect(find.byKey(const ValueKey('bot-connect-progress')), findsNothing);
    });

    testWidgets('登入授權：不建立權杖，可複製 MCP 網址、通用步驟，完成回清單', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-oauth');

      expect(find.text(kPublicMcpUrl), findsOneWidget);
      await tester.tap(find.byTooltip('複製 MCP 網址'));
      await tester.pumpAndSettle();
      expect(clipboard, [kPublicMcpUrl]);

      expect(find.textContaining('連接器或 MCP 設定加入上面的網址'), findsOneWidget);
      expect(find.textContaining('跳出 Tripline 登入頁'), findsOneWidget);
      expect(find.textContaining('按同意'), findsOneWidget);
      expect(find.textContaining('它會出現在「我的 Bot」'), findsOneWidget);
      expect(find.textContaining('Claude Code'), findsNothing);

      await tapKey(tester, 'bot-connect-oauth-done');
      expect(find.text('bot-list'), findsOneWidget);
      verifyNever(
        () => repository.createAccessToken(
          name: any(named: 'name'),
          scopes: any(named: 'scopes'),
          tripRange: any(named: 'tripRange'),
          expiresInDays: any(named: 'expiresInDays'),
        ),
      );
    });
  });

  group('權杖五步', () {
    testWidgets('只有我自己：預設查看＋修改、全部行程，建立後顯示一次權杖與通用設定、範例 mcp.json', (
      tester,
    ) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');

      expect(find.text('第 1 步，共 5 步'), findsOneWidget);
      expect(find.textContaining('會建立一組存取權杖'), findsOneWidget);
      expect(primaryEnabled(tester, 'bot-connect-next'), isFalse);
      await tapKey(tester, 'bot-connect-audience-self');
      expect(find.byType(GroupBotWarning), findsNothing);
      await next(tester);

      expect(find.text('第 2 步，共 5 步'), findsOneWidget);
      expect(scopeOn(tester, 'trips:read'), isTrue);
      expect(scopeOn(tester, 'trips:write'), isTrue);
      expect(scopeOn(tester, 'trips:delete'), isFalse);
      expect(scopeOn(tester, 'trips:manage'), isFalse);
      await next(tester);

      expect(find.text('第 3 步，共 5 步'), findsOneWidget);
      await next(tester);

      expect(find.text('第 4 步，共 5 步'), findsOneWidget);
      expect(primaryEnabled(tester, 'bot-connect-create'), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '我的行程助理',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');

      verify(
        () => repository.createAccessToken(
          name: '我的行程助理',
          scopes: ['trips:read', 'trips:write'],
          tripRange: any(
            named: 'tripRange',
            that: isA<TripRange>().having((r) => r.isAll, 'isAll', isTrue),
          ),
          expiresInDays: 30,
        ),
      ).called(1);

      expect(find.text('第 5 步，共 5 步'), findsOneWidget);
      expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
      expect(find.text('Bearer tripline_pat_SECRET1234'), findsOneWidget);
      expect(find.text('範例：常見的 mcp.json 格式'), findsOneWidget);
      expect(find.textContaining('MuseBot'), findsNothing);
      await tester.ensureVisible(find.byTooltip('複製 Authorization header'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('複製 Authorization header'));
      await tester.pumpAndSettle();
      expect(clipboard.single, 'Bearer tripline_pat_SECRET1234');
      await tester.ensureVisible(find.byTooltip('複製範例 mcp.json'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('複製範例 mcp.json'));
      await tester.pumpAndSettle();
      expect(clipboard.last, contains('"url": "$kPublicMcpUrl"'));
      expect(clipboard.last, contains('Bearer tripline_pat_SECRET1234'));

      await tapKey(tester, 'bot-connect-done');
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(find.text('bot-list'), findsOneWidget);
      expect(find.text('tripline_pat_SECRET1234'), findsNothing);
    });

    testWidgets('群組 bot：只勾查看、顯示警告，指定行程至少挑一個才能下一步', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-group');

      expect(find.byType(GroupBotWarning), findsOneWidget);
      await next(tester);

      expect(find.byType(GroupBotWarning), findsOneWidget);
      expect(scopeOn(tester, 'trips:read'), isTrue);
      expect(scopeOn(tester, 'trips:write'), isFalse);
      await next(tester);

      expect(primaryEnabled(tester, 'bot-connect-next'), isFalse);
      expect(find.textContaining('你的角色'), findsNothing);
      await tapKey(tester, 'bot-connect-trip-okinawa');
      expect(primaryEnabled(tester, 'bot-connect-next'), isTrue);
      await next(tester);

      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '旅遊群組 bot',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');

      verify(
        () => repository.createAccessToken(
          name: '旅遊群組 bot',
          scopes: ['trips:read'],
          tripRange: any(
            named: 'tripRange',
            that: isA<TripRange>().having((r) => r.tripIds, 'tripIds', [
              'okinawa',
            ]),
          ),
          expiresInDays: 30,
        ),
      ).called(1);
      expect(find.text('Bearer tripline_pat_SECRET1234'), findsOneWidget);
    });

    testWidgets('存取範圍全部關掉時不能下一步', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-group');
      await next(tester);
      expect(primaryEnabled(tester, 'bot-connect-next'), isTrue);

      await tester.tap(
        find.byKey(const ValueKey('bot-connect-scope-trips:read')),
      );
      await tester.pumpAndSettle();
      expect(primaryEnabled(tester, 'bot-connect-next'), isFalse);
    });

    testWidgets('回上一步保留已選的設定', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-self');
      await next(tester);
      await tester.tap(
        find.byKey(const ValueKey('bot-connect-scope-trips:delete')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 5 步'), findsOneWidget);
      await next(tester);

      expect(scopeOn(tester, 'trips:delete'), isTrue);
    });

    testWidgets('系統返回鍵一次退一步，不直接離開流程', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-self');
      await next(tester);
      expect(find.text('第 2 步，共 5 步'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 5 步'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('接上新的 Bot'), findsOneWidget);
    });

    testWidgets('已達 10 張上限時顯示明確錯誤，保留輸入', (tester) async {
      when(
        () => repository.createAccessToken(
          name: any(named: 'name'),
          scopes: any(named: 'scopes'),
          tripRange: any(named: 'tripRange'),
          expiresInDays: any(named: 'expiresInDays'),
        ),
      ).thenThrow(
        const ApiError(
          status: 409,
          code: 'ACCESS_TOKEN_LIMIT_REACHED',
          message: 'limit',
        ),
      );
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-self');
      await next(tester);
      await next(tester);
      await next(tester);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '我的行程助理',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');

      expect(
        find.text('最多只能有 10 組存取權杖。請先到「我的 Bot」撤銷不用的，再回來建立。'),
        findsOneWidget,
      );
      expect(find.text('第 4 步，共 5 步'), findsOneWidget);
      expect(find.text('我的行程助理'), findsOneWidget);
    });

    testWidgets('建立失敗可直接重試', (tester) async {
      var attempts = 0;
      when(
        () => repository.createAccessToken(
          name: any(named: 'name'),
          scopes: any(named: 'scopes'),
          tripRange: any(named: 'tripRange'),
          expiresInDays: any(named: 'expiresInDays'),
        ),
      ).thenAnswer((invocation) async {
        attempts++;
        if (attempts == 1) {
          throw const ApiError(status: 500, code: 'X', message: 'x');
        }
        return createdToken(invocation.namedArguments[#name] as String);
      });
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-self');
      await next(tester);
      await next(tester);
      await next(tester);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '我的行程助理',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');
      expect(find.byType(ThirdPartyErrorPanel), findsOneWidget);

      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
    });

    testWidgets('沒複製就按完成會提醒', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await tapKey(tester, 'bot-connect-audience-self');
      await next(tester);
      await next(tester);
      await next(tester);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        'x',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');
      await tapKey(tester, 'bot-connect-done');

      expect(find.text('還沒複製存取權杖'), findsOneWidget);
      await tester.tap(find.text('返回複製'));
      await tester.pumpAndSettle();
      expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
    });
  });

  group('重新建立', () {
    Future<void> createFromOld(WidgetTester tester) async {
      await pumpFlow(tester, location: '/bot/connect?from=at_old');

      expect(find.text('第 1 步，共 5 步'), findsOneWidget);
      expect(find.textContaining('個人筆記同步'), findsOneWidget);
      await next(tester);
      expect(scopeOn(tester, 'trips:read'), isTrue);
      expect(scopeOn(tester, 'trips:write'), isTrue);
      expect(scopeOn(tester, 'favorites:read'), isTrue);
      expect(scopeOn(tester, 'trips:delete'), isFalse);
      await next(tester);
      expect(find.text('已選 1 個行程'), findsOneWidget);
      await next(tester);
      expect(find.text('個人筆記同步'), findsOneWidget);
      await tapKey(tester, 'bot-connect-create');

      verify(
        () => repository.createAccessToken(
          name: '個人筆記同步',
          scopes: ['trips:read', 'trips:write', 'favorites:read'],
          tripRange: any(
            named: 'tripRange',
            that: isA<TripRange>().having((r) => r.tripIds, 'tripIds', [
              'kyoto',
            ]),
          ),
          expiresInDays: 60,
        ),
      ).called(1);
      await tester.tap(find.byTooltip('複製存取權杖'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-done');
      expect(find.text('撤銷舊的「個人筆記同步」？'), findsOneWidget);
      expect(
        find.textContaining('「個人筆記同步」會立即失去存取權，已經貼在工具裡的設定會失效，無法復原'),
        findsOneWidget,
      );
    }

    testWidgets('帶入原設定，建立後選撤銷就撤銷舊權杖並回清單', (tester) async {
      await createFromOld(tester);
      await tester.tap(find.text('撤銷'));
      await tester.pumpAndSettle();

      verify(() => repository.revokeAccessToken('at_old')).called(1);
      expect(find.text('bot-list'), findsOneWidget);
    });

    testWidgets('選先保留就不撤銷', (tester) async {
      await createFromOld(tester);
      await tester.tap(find.text('先保留'));
      await tester.pumpAndSettle();

      verifyNever(() => repository.revokeAccessToken(any()));
      expect(find.text('bot-list'), findsOneWidget);
    });

    testWidgets('撤銷失敗時留在完成頁並可重試', (tester) async {
      when(
        () => repository.revokeAccessToken(any()),
      ).thenThrow(const ApiError(status: 500, code: 'X', message: 'x'));
      await createFromOld(tester);
      await tester.tap(find.text('撤銷'));
      await tester.pumpAndSettle();

      expect(find.textContaining('撤銷舊的存取權杖失敗'), findsOneWidget);
      expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
    });

    testWidgets('找不到原權杖時說明並可離開', (tester) async {
      await pumpFlow(tester, location: '/bot/connect?from=at_gone');

      expect(find.textContaining('找不到這組存取權杖'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('bot-list'), findsOneWidget);
    });
  });

  group('中途離開', () {
    testWidgets('還沒填資料直接離開', (tester) async {
      await pumpFlow(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(find.text('bot-list'), findsOneWidget);
    });

    testWidgets('已填資料離開先確認「放棄這次設定？」', (tester) async {
      await pumpFlow(tester, location: '/bot/connect?from=at_old');
      await tapKey(tester, 'bot-connect-audience-group');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(find.text('放棄這次設定？'), findsOneWidget);
      await tester.tap(find.text('繼續設定'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 5 步'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('放棄這次設定？'), findsOneWidget);
      await tester.tap(find.text('放棄'));
      await tester.pumpAndSettle();
      expect(find.text('bot-list'), findsOneWidget);
    });
  });

  group('版面', () {
    for (final (label, size, scale) in [
      ('320×568', const Size(320, 568), 1.0),
      ('2 倍字級', const Size(390, 844), 2.0),
    ]) {
      testWidgets('$label 每一步都不溢位', (tester) async {
        await pumpFlow(tester, size: size, textScale: scale);
        await tapKey(tester, 'bot-connect-method-token');
        await tapKey(tester, 'bot-connect-audience-group');
        await next(tester);
        await next(tester);
        await tapKey(tester, 'bot-connect-trip-okinawa');
        await next(tester);
        await tester.enterText(
          find.byKey(const ValueKey('bot-connect-name')),
          'x',
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'bot-connect-create');
        expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('寬螢幕內容限寬置中', (tester) async {
      await pumpFlow(tester, size: const Size(1024, 768));
      final row = tester.getRect(
        find.byKey(const ValueKey('bot-connect-method-token')),
      );
      expect(row.width, lessThanOrEqualTo(720));
      expect(row.center.dx, closeTo(512, 1));
    });
  });
}
