import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/account/third_party_access_widgets.dart';
import 'package:tripline/features/bot/connect/bot_connect_screen.dart';
import 'package:tripline/features/bot/connect/bot_final_step.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_button.dart';
import 'package:tripline/ui/tp_settings_group.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

String _isoFromNow(Duration offset) =>
    DateTime.now().toUtc().add(offset).toIso8601String();

void main() {
  late MockAccountRepository repository;
  late List<String?> clipboard;
  late List<TripSummary> tripList;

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
    tripList = trips;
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
          myTripsProvider.overrideWith((ref) => Stream.value(tripList)),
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

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pump();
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

  void expectNoTechWords() {
    for (final word in [
      'MCP',
      'OAuth',
      'header',
      'mcp.json',
      '群組',
      '誰會使用',
      '其他 API',
    ]) {
      expect(
        find.textContaining(word, findRichText: true),
        findsNothing,
        reason: '畫面不該出現「$word」',
      );
    }
  }

  group('第一步選擇連線方式', () {
    testWidgets('第一步就是兩種連線方式，只講操作、不出現技術字眼', (tester) async {
      await pumpFlow(tester);

      expect(find.text('接上新的 Bot'), findsOneWidget);
      expect(find.text('選擇連線方式'), findsOneWidget);
      expect(find.text('用 Tripline 帳號登入'), findsOneWidget);
      expect(
        find.text('在 Bot 那邊登入 Tripline 帳號並同意權限，不用複製存取權杖。'),
        findsOneWidget,
      );
      expect(find.text('用存取權杖'), findsOneWidget);
      expect(find.text('建立一組存取權杖，填進 Bot 的連線設定。'), findsOneWidget);
      expect(find.byKey(const ValueKey('bot-connect-progress')), findsNothing);
      expectNoTechWords();
    });

    testWidgets('帳號登入：最後一步給網址與「複製給你的 Bot 看」，不建立權杖，完成回清單', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-oauth');

      expect(find.text('用 Tripline 帳號登入'), findsOneWidget);
      expect(find.text('把這個網址交給 Bot'), findsOneWidget);
      expect(find.text('連線時會要求登入 Tripline。'), findsOneWidget);
      expect(find.text(kPublicMcpUrl), findsOneWidget);
      expect(find.text('複製一段連線說明貼給 Bot，它就知道怎麼接上 Tripline。'), findsOneWidget);
      expectNoTechWords();

      await tapText(tester, '複製網址');
      expect(clipboard, [kPublicMcpUrl]);
      expect(find.text('已複製網址'), findsOneWidget);

      await tapText(tester, '複製給你的 Bot 看');
      expect(
        clipboard.last,
        '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線。\n'
        '\n'
        '網址：$kPublicMcpUrl\n'
        '連線時會要求登入 Tripline，由我在跳出的頁面登入並同意權限。\n'
        '請告訴我在你的設定裡，這個網址要加在哪裡。',
      );
      expect(find.text('已複製給 Bot 的連線說明'), findsOneWidget);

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

    testWidgets('複製失敗時提示手動複製', (tester) async {
      await pumpFlow(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            throw PlatformException(code: 'denied');
          }
          return null;
        },
      );
      await tapKey(tester, 'bot-connect-method-oauth');

      await tapText(tester, '複製網址');
      expect(find.text('複製失敗，請選取文字手動複製。'), findsOneWidget);
      expect(find.text('已複製網址'), findsNothing);
    });
  });

  group('存取權杖', () {
    testWidgets('從存取範圍開始共四步，預設只勾查看行程、全部行程', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');

      expect(find.text('第 1 步，共 4 步'), findsOneWidget);
      expect(scopeOn(tester, 'trips:read'), isTrue);
      expect(scopeOn(tester, 'trips:write'), isFalse);
      expect(scopeOn(tester, 'trips:delete'), isFalse);
      expect(scopeOn(tester, 'favorites:read'), isFalse);
      expectNoTechWords();
      await next(tester);

      expect(find.text('第 2 步，共 4 步'), findsOneWidget);
      expectNoTechWords();
      await next(tester);

      expect(find.text('第 3 步，共 4 步'), findsOneWidget);
      expect(find.text('例如：旅行小幫手'), findsOneWidget);
      expect(primaryEnabled(tester, 'bot-connect-create'), isFalse);
      expectNoTechWords();
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '我的行程助理',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');

      verify(
        () => repository.createAccessToken(
          name: '我的行程助理',
          scopes: ['trips:read'],
          tripRange: any(
            named: 'tripRange',
            that: isA<TripRange>().having((r) => r.isAll, 'isAll', isTrue),
          ),
          expiresInDays: 30,
        ),
      ).called(1);
    });

    testWidgets('自訂到期日就地展開日期，建立是 ✓', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await next(tester);
      await next(tester);
      expect(
        find.byKey(const ValueKey('bot-connect-expiry-date')),
        findsNothing,
      );
      await tapKey(tester, 'bot-connect-expiry-custom');
      final date = find.byKey(const ValueKey('bot-connect-expiry-date'));
      expect(date, findsOneWidget);
      await tester.ensureVisible(date);
      await tester.pumpAndSettle();
      await tester.tap(date);
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      expect(find.byTooltip('建立'), findsOneWidget);
    });

    Future<void> createToken(WidgetTester tester, {String name = 'x'}) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await next(tester);
      await next(tester);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        name,
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');
    }

    testWidgets('最後一步先給網址、再給只顯示一次的存取權杖，兩顆主按鈕樣式相同', (tester) async {
      await createToken(tester);

      expect(find.text('存取權杖已建立'), findsOneWidget);
      expect(find.text('把網址和存取權杖交給 Bot'), findsOneWidget);
      expect(find.text('兩個都填進 Bot 的連線設定。'), findsOneWidget);
      expect(find.text('只會顯示這一次'), findsOneWidget);
      expect(find.text('存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。'), findsOneWidget);
      expect(
        find.text('複製一段連線說明貼給 Bot，它就知道怎麼接上 Tripline。說明裡不含存取權杖。'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('bot-connect-progress')), findsNothing);
      expectNoTechWords();
      expect(find.textContaining('Bearer'), findsNothing);

      final url = tester.getTopLeft(find.text(kPublicMcpUrl)).dy;
      final token = tester.getTopLeft(find.text('tripline_pat_SECRET1234')).dy;
      expect(url, lessThan(token));

      final copyUrl = find.byKey(const ValueKey('bot-connect-copy-url'));
      final copyToken = find.byKey(const ValueKey('bot-connect-copy-token'));
      expect(tester.widget<TpButton>(copyUrl).role, TpButtonRole.primary);
      expect(tester.widget<TpButton>(copyToken).role, TpButtonRole.primary);
      expect(tester.getSize(copyUrl), tester.getSize(copyToken));
      expect(tester.getTopLeft(copyUrl).dy, lessThan(token));
    });

    testWidgets('三顆複製鈕各自複製網址、存取權杖與不含權杖的連線說明', (tester) async {
      await createToken(tester);

      await tapText(tester, '複製網址');
      expect(clipboard.last, kPublicMcpUrl);
      expect(find.text('已複製網址'), findsOneWidget);

      await tapText(tester, '複製存取權杖');
      expect(clipboard.last, 'tripline_pat_SECRET1234');
      expect(find.text('已複製存取權杖'), findsOneWidget);

      await tapText(tester, '複製給你的 Bot 看');
      expect(
        clipboard.last,
        '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線（Streamable HTTP）。\n'
        '\n'
        '網址：$kPublicMcpUrl\n'
        '驗證方式：每個請求帶 HTTP header「Authorization: Bearer <在設定畫面填入你的存取權杖>」\n'
        '\n'
        '存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。我不會在對話裡給你存取權杖。\n'
        '請告訴我在你的設定裡，網址和存取權杖分別要填在哪個欄位；如果你不支援帶 header 的連線，也請直接告訴我。',
      );
      expect(clipboard.last, isNot(contains('SECRET1234')));
      expect(find.text('已複製給 Bot 的連線說明'), findsOneWidget);

      await tapKey(tester, 'bot-connect-done');
      expect(find.byType(TpAlertDialog), findsNothing);
      expect(find.text('bot-list'), findsOneWidget);
      expect(find.text('tripline_pat_SECRET1234'), findsNothing);
    });

    testWidgets('改成指定行程時至少挑一個才能下一步', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await next(tester);
      await tapKey(tester, 'bot-connect-range-selected');

      expect(primaryEnabled(tester, 'bot-connect-next'), isFalse);
      await tapKey(tester, 'bot-connect-trip-okinawa');
      expect(primaryEnabled(tester, 'bot-connect-next'), isTrue);
      await next(tester);

      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        '沖繩助理',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');

      verify(
        () => repository.createAccessToken(
          name: '沖繩助理',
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
    });

    testWidgets('存取範圍全部關掉時不能下一步', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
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
      await tester.tap(
        find.byKey(const ValueKey('bot-connect-scope-trips:delete')),
      );
      await tester.pumpAndSettle();
      await next(tester);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 4 步'), findsOneWidget);
      expect(scopeOn(tester, 'trips:delete'), isTrue);
    });

    testWidgets('系統返回鍵一次退一步，不直接離開流程', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await next(tester);
      expect(find.text('第 2 步，共 4 步'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 4 步'), findsOneWidget);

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
      expect(find.text('第 3 步，共 4 步'), findsOneWidget);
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

    testWidgets('只複製網址或連線說明、沒複製存取權杖就按完成會提醒', (tester) async {
      await pumpFlow(tester);
      await tapKey(tester, 'bot-connect-method-token');
      await next(tester);
      await next(tester);
      await tester.enterText(
        find.byKey(const ValueKey('bot-connect-name')),
        'x',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'bot-connect-create');
      await tapText(tester, '複製網址');
      await tapText(tester, '複製給你的 Bot 看');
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

      expect(find.text('第 1 步，共 4 步'), findsOneWidget);
      expect(find.textContaining('個人筆記同步'), findsOneWidget);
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
      await tapText(tester, '複製存取權杖');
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

      expect(find.byType(TpAlertDialog), findsNothing);
      expect(find.text('bot-list'), findsOneWidget);
    });

    testWidgets('已填資料離開先確認「放棄這次設定？」', (tester) async {
      await pumpFlow(tester, location: '/bot/connect?from=at_old');
      await tester.tap(
        find.byKey(const ValueKey('bot-connect-scope-trips:delete')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();

      expect(find.text('放棄這次設定？'), findsOneWidget);
      await tester.tap(find.text('繼續設定'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步，共 4 步'), findsOneWidget);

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
        await next(tester);
        await tapKey(tester, 'bot-connect-range-selected');
        await tapKey(tester, 'bot-connect-trip-okinawa');
        await next(tester);
        await tester.enterText(
          find.byKey(const ValueKey('bot-connect-name')),
          'x',
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'bot-connect-create');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bot-connect-copy-for-bot')),
          200,
          scrollable: find
              .descendant(
                of: find.byType(BotFinalStepView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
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

  testWidgets('行程範圍列出行程標題，沒有標題才退回代號', (tester) async {
    tripList = const [
      TripSummary(tripId: 'okinawa', name: 'okinawa', title: '沖繩五日自駕'),
      TripSummary(tripId: 'kyoto', name: 'kyoto', title: ' '),
    ];
    await pumpFlow(tester);
    await tapKey(tester, 'bot-connect-method-token');
    await next(tester);
    await tapKey(tester, 'bot-connect-range-selected');

    Finder inRow(String id, String text) => find.descendant(
      of: find.byKey(ValueKey('bot-connect-trip-$id')),
      matching: find.text(text),
    );
    expect(inRow('okinawa', '沖繩五日自駕'), findsOneWidget);
    expect(find.text('okinawa'), findsNothing);
    expect(inRow('kyoto', 'kyoto'), findsOneWidget);
  });

  testWidgets('名稱欄填滿卡片，文字與上下緣留 14pt', (tester) async {
    await pumpFlow(tester);
    await tapKey(tester, 'bot-connect-method-token');
    await next(tester);
    await next(tester);

    final field = find.byKey(const ValueKey('bot-connect-name'));
    final card = tester.getRect(
      find.ancestor(of: field, matching: find.byType(TpGroupedSurface)).first,
    );
    expect(tester.getRect(field).height, moreOrLessEquals(card.height));
    final text = tester.getRect(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(text.top - card.top, moreOrLessEquals(14, epsilon: 1));
    expect(card.bottom - text.bottom, moreOrLessEquals(14, epsilon: 1));
  });
}
