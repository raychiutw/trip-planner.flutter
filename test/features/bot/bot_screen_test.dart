import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/bot/bot_screen.dart';
import 'package:tripline/features/bot/connect/bot_connect_screen.dart';
import 'package:tripline/features/bot/my_bot_detail_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/oauth.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';

import '../../helpers/solid_accent.dart';

class _MockAccountRepository extends Mock implements AccountRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this._user);

  final UserInfo? _user;

  @override
  Future<UserInfo?> build() async => _user;
}

const _user = UserInfo(id: 'u1', email: 'ray@example.com', emailVerified: true);

const _museBot = AccessToken(
  id: 'at_group',
  name: 'MuseBot 旅遊群組',
  tokenHint: '3f9a',
  scopes: ['trips:read'],
  tripRange: TripRange.selected(['okinawa', 'kyoto']),
  expiresAt: '2099-01-10T00:00:00.000Z',
  lastUsedAt: '2026-10-01T08:00:00.000Z',
  createdAt: '2026-09-20T00:00:00.000Z',
);

final _claude = ConnectedApp(
  clientId: 'https://claude.ai/mcp.json',
  appName: 'Claude',
  status: 'active',
  scopes: const ['trips:read', 'trips:write', 'trips:delete'],
  grantedAt: DateTime(2026, 7, 8, 12).millisecondsSinceEpoch,
  kind: 'mcp_oauth',
  tripRange: const TripRange.all(),
);

AccessToken _expiringToken() => AccessToken(
  id: 'at_soon',
  name: '個人筆記同步',
  tokenHint: 'b21c',
  scopes: const ['trips:read', 'trips:write'],
  tripRange: const TripRange.all(),
  expiresAt: DateTime.now()
      .toUtc()
      .add(const Duration(days: 3))
      .toIso8601String(),
  createdAt: '2026-09-20T00:00:00.000Z',
);

void main() {
  late _MockAccountRepository repository;

  setUpAll(() => registerFallbackValue(const TripRange.all()));

  setUp(() {
    repository = _MockAccountRepository();
    when(
      () => repository.fetchAccessTokens(),
    ).thenAnswer((_) async => const [_museBot]);
    when(
      () => repository.fetchConnectedApps(),
    ).thenAnswer((_) async => [_claude]);
  });

  Future<GoRouter> pumpBot(
    WidgetTester tester, {
    UserInfo? user,
    Size size = const Size(390, 844),
    bool realConnect = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      initialLocation: '/bot',
      routes: [
        GoRoute(path: '/bot', builder: (_, _) => const BotScreen()),
        GoRoute(
          path: '/bot/connect',
          pageBuilder: (_, state) => MaterialPage<bool>(
            fullscreenDialog: true,
            child: realConnect
                ? BotConnectScreen(
                    fromTokenId: state.uri.queryParameters['from'],
                  )
                : Text('connect ${state.uri}'),
          ),
        ),
        GoRoute(
          path: '/welcome',
          builder: (_, state) => Text('welcome ${state.uri}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(user)),
          accountRepositoryProvider.overrideWithValue(repository),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const <TripSummary>[]),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  void expectNoTechWords() {
    for (final word in ['MCP', 'OAuth', 'header', 'mcp.json', '群組 bot']) {
      expect(
        find.textContaining(word, findRichText: true),
        findsNothing,
        reason: '畫面不該出現「$word」',
      );
    }
  }

  group('介紹 hero（#1889）', () {
    final hero = find.byKey(const ValueKey('bot-intro'));

    void expectOnlySolid(WidgetTester tester, Finder button) {
      final solids = visibleSolidFills(
        tester,
        AppTheme.light().colorScheme.tintFill,
      );
      expect(solids, hasLength(1));
      expect(
        find.descendant(
          of: button,
          matching: find.byElementPredicate((e) => e == solids.single),
        ),
        findsOneWidget,
      );
    }

    testWidgets('已登入：hero 在捲動內容最上方，唯一實心是 hero 裡的「接上新的 Bot」', (tester) async {
      await pumpBot(tester, user: _user);

      expect(
        find.descendant(of: find.byType(CustomScrollView), matching: hero),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('Bot 連線')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('讓你的 Bot 管理行程')),
        findsOneWidget,
      );
      final connect = find.descendant(
        of: hero,
        matching: find.byKey(const ValueKey('bot-connect-new')),
      );
      expect(connect, findsOneWidget);
      expect(
        tester.getBottomLeft(hero).dy,
        lessThan(tester.getTopLeft(find.text('我的 Bot')).dy),
      );
      expectOnlySolid(tester, connect);
    });

    testWidgets('未登入：hero 裡是唯一實心的「登入」', (tester) async {
      await pumpBot(tester);

      final login = find.descendant(
        of: hero,
        matching: find.byKey(const ValueKey('bot-login')),
      );
      expect(login, findsOneWidget);
      expectOnlySolid(tester, login);
    });
  });

  group('已登入', () {
    testWidgets('最上方是我的 Bot：存取權杖與登入授權同一張，各列有類型、權限摘要、行程範圍與時間', (tester) async {
      await pumpBot(tester, user: _user);

      expect(find.text('我的 Bot'), findsOneWidget);
      final token = find.byKey(
        const ValueKey('my-bot-row-access-token:at_group'),
      );
      expect(
        find.descendant(of: token, matching: find.text('MuseBot 旅遊群組')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: token, matching: find.text('存取權杖')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: token,
          matching: find.text('可查看 · 2 個行程\n最後使用 2026/10/1 · 2099/1/10 到期'),
        ),
        findsOneWidget,
      );

      final link = find.byKey(
        ValueKey('my-bot-row-oauth:${_claude.clientId}@${_claude.grantedAt}'),
      );
      expect(
        find.descendant(of: link, matching: find.text('帳號登入')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: link,
          matching: find.text('可查看、可修改、可刪除 · 全部行程\n授權於 2026/7/8'),
        ),
        findsOneWidget,
      );
      expect(find.text('即將到期'), findsNothing);

      expect(find.byKey(const ValueKey('bot-connect-new')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bot-create-access-token')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('bot-login')), findsNothing);
      expect(find.text('撤銷'), findsNothing);
    });

    testWidgets('尚未使用的權杖顯示「尚未使用」', (tester) async {
      when(() => repository.fetchAccessTokens()).thenAnswer(
        (_) async => const [
          AccessToken(
            id: 'at_new',
            name: '新權杖',
            tokenHint: 'aaaa',
            scopes: ['trips:read'],
            tripRange: TripRange.all(),
            expiresAt: '2099-01-10T00:00:00.000Z',
            createdAt: '2026-09-20T00:00:00.000Z',
          ),
        ],
      );
      await pumpBot(tester, user: _user);

      expect(find.text('可查看 · 全部行程\n尚未使用 · 2099/1/10 到期'), findsOneWidget);
    });

    testWidgets('清單下方沒有接入說明，也沒有技術字眼', (tester) async {
      await pumpBot(tester, user: _user);

      expect(find.byKey(const ValueKey('bot-guide-toggle')), findsNothing);
      expect(find.text('接入說明'), findsNothing);
      expectNoTechWords();
    });

    testWidgets('空清單引導使用者接上新的 Bot', (tester) async {
      when(
        () => repository.fetchAccessTokens(),
      ).thenAnswer((_) async => const []);
      when(
        () => repository.fetchConnectedApps(),
      ).thenAnswer((_) async => const []);
      await pumpBot(tester, user: _user);

      expect(find.text('還沒有接上任何 Bot'), findsOneWidget);
      expect(
        find.text('按「接上新的 Bot」，選用 Tripline 帳號登入或用存取權杖，照步驟設定好，它就會出現在這裡。'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('bot-connect-new')), findsOneWidget);
    });

    testWidgets('權杖剩 7 天內在清單標即將到期', (tester) async {
      when(
        () => repository.fetchAccessTokens(),
      ).thenAnswer((_) async => [_expiringToken()]);
      await pumpBot(tester, user: _user);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('my-bot-row-access-token:at_soon')),
          matching: find.text('即將到期'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('載入失敗可重試', (tester) async {
      var calls = 0;
      when(() => repository.fetchAccessTokens()).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return const [_museBot];
      });
      await pumpBot(tester, user: _user);

      expect(find.text('無法載入我的 Bot'), findsOneWidget);
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();

      expect(find.text('MuseBot 旅遊群組'), findsOneWidget);
    });

    testWidgets('接上新的 Bot 開啟連線流程', (tester) async {
      await pumpBot(tester, user: _user);

      await tester.tap(find.byKey(const ValueKey('bot-connect-new')));
      await tester.pumpAndSettle();

      expect(find.text('connect /bot/connect'), findsOneWidget);
    });

    testWidgets('點列進詳情頁', (tester) async {
      await pumpBot(tester, user: _user);

      await tester.tap(find.text('MuseBot 旅遊群組'));
      await tester.pumpAndSettle();

      expect(find.byType(MyBotDetailScreen), findsOneWidget);
    });

    testWidgets('撤銷後回清單，該筆消失（重新整理拿到舊快取也不復活）', (tester) async {
      when(
        () => repository.revokeAccessToken('at_group'),
      ).thenAnswer((_) async {});
      await pumpBot(tester, user: _user);

      await tester.tap(find.text('MuseBot 旅遊群組'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('my-bot-revoke')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤銷').last);
      await tester.pumpAndSettle();

      verify(() => repository.revokeAccessToken('at_group')).called(1);
      expect(find.byType(MyBotDetailScreen), findsNothing);
      expect(find.text('我的 Bot'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('my-bot-row-access-token:at_group')),
        findsNothing,
      );
      expect(find.text('Claude'), findsOneWidget);
    });

    group('重新建立完成後', () {
      late AccessToken expiring;

      setUp(() {
        expiring = _expiringToken();
        when(
          () => repository.fetchAccessTokens(),
        ).thenAnswer((_) async => [expiring]);
        when(
          () => repository.revokeAccessToken(any()),
        ).thenAnswer((_) async {});
        when(
          () => repository.createAccessToken(
            name: any(named: 'name'),
            scopes: any(named: 'scopes'),
            tripRange: any(named: 'tripRange'),
            expiresInDays: any(named: 'expiresInDays'),
          ),
        ).thenAnswer(
          (_) async => CreatedAccessToken(
            token: 'tripline_pat_NEW',
            accessToken: AccessToken(
              id: 'at_new',
              name: expiring.name,
              tokenHint: 'NEW0',
              scopes: expiring.scopes,
              tripRange: expiring.tripRange,
              expiresAt: '2099-01-10T00:00:00.000Z',
              createdAt: '2026-12-12T00:00:00.000Z',
            ),
          ),
        );
      });

      Future<void> recreateUntilDone(WidgetTester tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await pumpBot(tester, user: _user, realConnect: true);
        await tester.tap(find.text('個人筆記同步'));
        await tester.pumpAndSettle();
        final recreate = find.byKey(const ValueKey('my-bot-recreate'));
        await tester.ensureVisible(recreate);
        await tester.pumpAndSettle();
        await tester.ensureVisible(recreate);
        await tester.tap(recreate);
        await tester.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byKey(const ValueKey('bot-connect-next')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('bot-connect-create')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('bot-connect-copy-token')));
        await tester.pumpAndSettle();
        when(() => repository.fetchAccessTokens()).thenAnswer(
          (_) async => [
            expiring,
            AccessToken(
              id: 'at_new',
              name: '新的同步',
              tokenHint: 'NEW0',
              scopes: const ['trips:read'],
              tripRange: const TripRange.all(),
              expiresAt: '2099-01-10T00:00:00.000Z',
              createdAt: '2026-12-12T00:00:00.000Z',
            ),
          ],
        );
        await tester.tap(find.byKey(const ValueKey('bot-connect-done')));
        await tester.pumpAndSettle();
      }

      testWidgets('撤銷舊的：回到我的 Bot 清單，舊的不再出現、新的已載入', (tester) async {
        await recreateUntilDone(tester);
        await tester.tap(find.text('撤銷'));
        await tester.pumpAndSettle();

        verify(() => repository.revokeAccessToken('at_soon')).called(1);
        expect(find.byType(MyBotDetailScreen), findsNothing);
        expect(find.byType(BotConnectScreen), findsNothing);
        expect(find.text('我的 Bot'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('my-bot-row-access-token:at_soon')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('my-bot-row-access-token:at_new')),
          findsOneWidget,
        );
      });

      testWidgets('先保留：回到我的 Bot 清單，新舊並列', (tester) async {
        await recreateUntilDone(tester);
        await tester.tap(find.text('先保留'));
        await tester.pumpAndSettle();

        verifyNever(() => repository.revokeAccessToken(any()));
        expect(find.byType(MyBotDetailScreen), findsNothing);
        expect(find.byType(BotConnectScreen), findsNothing);
        expect(
          find.byKey(const ValueKey('my-bot-row-access-token:at_soon')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('my-bot-row-access-token:at_new')),
          findsOneWidget,
        );
      });
    });

    testWidgets('寬螢幕內容限寬置中', (tester) async {
      await pumpBot(tester, user: _user, size: const Size(1024, 768));

      final width = tester
          .getSize(find.byKey(const ValueKey('bot-content')))
          .width;
      expect(width, lessThanOrEqualTo(720));
      expect(
        tester.getCenter(find.byKey(const ValueKey('bot-content'))).dx,
        closeTo(512, 1),
      );
    });
  });

  testWidgets('未登入：只有說明卡與登入鈕，沒有接入說明，登入後回到 Bot 頁', (tester) async {
    final router = await pumpBot(tester);

    expect(find.text('讓你的 Bot 管理行程'), findsOneWidget);
    expect(
      find.text(
        'Tripline 不內建 AI。用 Tripline 帳號登入或存取權杖把你的 Bot（例如 Claude、MuseBot）接上 Tripline，'
        '它就能以你的身分查看與編輯行程、做健檢、整理筆記，改動立即生效。',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('bot-guide-url')), findsNothing);
    expectNoTechWords();
    expect(find.text('我的 Bot'), findsNothing);
    expect(find.byKey(const ValueKey('bot-connect-new')), findsNothing);
    expect(find.byKey(const ValueKey('bot-guide-toggle')), findsNothing);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    verifyNever(() => repository.fetchAccessTokens());

    await tester.tap(find.byKey(const ValueKey('bot-login')));
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/welcome?redirect_after=%2Fbot',
    );
  });
}
