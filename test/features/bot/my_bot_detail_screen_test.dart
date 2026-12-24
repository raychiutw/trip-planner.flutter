import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/bot/my_bot_detail_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/my_bot.dart';
import 'package:tripline/models/oauth.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

class _MockAccountRepository extends Mock implements AccountRepository {}

const _museBot = AccessToken(
  id: 'at_group',
  name: 'MuseBot 旅遊群組',
  tokenHint: '3f9a',
  scopes: ['trips:read', 'trips:manage'],
  tripRange: TripRange.selected(['okinawa', 'kyoto']),
  expiresAt: '2099-01-10T00:00:00.000Z',
  lastUsedAt: '2026-10-01T08:00:00.000Z',
  createdAt: '2026-09-20T00:00:00.000Z',
);

final _claude = ConnectedApp(
  clientId: 'https://claude.ai/mcp.json',
  appName: 'Claude',
  status: 'active',
  scopes: const ['trips:read', 'favorites:read'],
  grantedAt: DateTime(2026, 7, 8, 12).millisecondsSinceEpoch,
  kind: 'mcp_oauth',
  tripRange: const TripRange.all(),
);

const _trips = [
  TripSummary(tripId: 'okinawa', name: 'okinawa', title: '沖繩五日自駕'),
  TripSummary(tripId: 'kyoto', name: '京都賞楓'),
];

void main() {
  late _MockAccountRepository repository;

  setUp(() => repository = _MockAccountRepository());

  Future<void> pumpDetail(
    WidgetTester tester,
    MyBot bot, {
    Stream<List<TripSummary>> Function()? trips,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => MyBotDetailScreen(bot: bot),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/bot/connect',
          builder: (_, state) => Text('connect ${state.uri}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          accountRepositoryProvider.overrideWithValue(repository),
          myTripsProvider.overrideWith(
            (ref) => trips?.call() ?? Stream.value(_trips),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapRevoke(WidgetTester tester) async {
    final revoke = find.byKey(const ValueKey('my-bot-revoke'));
    await tester.scrollUntilVisible(
      revoke,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(revoke);
    await tester.tap(revoke);
    await tester.pumpAndSettle();
  }

  testWidgets('權杖詳情：類型、末四碼、時間、完整權限與行程清單，有重新建立與撤銷', (tester) async {
    await pumpDetail(tester, MyBot.fromAccessToken(_museBot));

    expect(find.text('MuseBot 旅遊群組'), findsOneWidget);
    expect(find.text('存取權杖'), findsWidgets);
    expect(find.text('••••3f9a'), findsOneWidget);
    expect(find.text('2026/9/20'), findsOneWidget);
    expect(find.text('2099/1/10'), findsOneWidget);
    expect(find.text('2026/10/1'), findsOneWidget);
    expect(find.text('查看行程'), findsOneWidget);
    expect(find.text('管理成員、邀請與分享連結'), findsOneWidget);
    expect(find.text('沖繩五日自駕'), findsOneWidget);
    expect(find.text('京都賞楓'), findsOneWidget);
    expect(find.text('即將到期'), findsNothing);
    expect(find.byKey(const ValueKey('my-bot-recreate')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('my-bot-revoke')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  });

  testWidgets('行程名稱載入失敗時說明並可重試', (tester) async {
    var calls = 0;
    await pumpDetail(
      tester,
      MyBot.fromAccessToken(_museBot),
      trips: () {
        calls++;
        return calls == 1
            ? Stream.error(Exception('offline'))
            : Stream.value(_trips);
      },
    );

    expect(find.text('無法載入行程名稱'), findsOneWidget);
    expect(find.text('沖繩五日自駕'), findsNothing);
    final retry = find.text('重試');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(find.text('無法載入行程名稱'), findsNothing);
    expect(find.text('沖繩五日自駕'), findsOneWidget);
  });

  testWidgets('登入授權詳情：授權時間、權限、全部行程，只有撤銷', (tester) async {
    await pumpDetail(tester, MyBot.fromLoginAuthorization(_claude));

    expect(find.text('帳號登入'), findsOneWidget);
    expect(find.text('2026/7/8'), findsOneWidget);
    expect(find.text('查看行程'), findsOneWidget);
    expect(find.text('查看收藏'), findsOneWidget);
    expect(find.text('全部行程'), findsOneWidget);
    expect(find.byKey(const ValueKey('my-bot-recreate')), findsNothing);
    expect(find.byKey(const ValueKey('my-bot-revoke')), findsOneWidget);
  });

  testWidgets('剩 7 天內標即將到期並提示重新建立', (tester) async {
    final soon = AccessToken(
      id: 'at_soon',
      name: '個人筆記同步',
      tokenHint: 'b21c',
      scopes: const ['trips:read'],
      tripRange: const TripRange.all(),
      expiresAt: DateTime.now()
          .toUtc()
          .add(const Duration(days: 3))
          .toIso8601String(),
      createdAt: '2026-09-20T00:00:00.000Z',
    );
    await pumpDetail(tester, MyBot.fromAccessToken(soon));

    expect(find.text('即將到期'), findsOneWidget);
    expect(find.text('這組存取權杖快到期了。用「重新建立」做一組新的，再把新的設定換進工具。'), findsOneWidget);
  });

  testWidgets('撤銷先確認，文案依規格；確認後撤銷並回上一頁', (tester) async {
    when(
      () => repository.revokeAccessToken('at_group'),
    ).thenAnswer((_) async {});
    await pumpDetail(tester, MyBot.fromAccessToken(_museBot));

    await tapRevoke(tester);

    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.text('撤銷「MuseBot 旅遊群組」？'), findsOneWidget);
    expect(
      find.text('「MuseBot 旅遊群組」會立即失去存取權，已經貼在工具裡的設定會失效，無法復原。'),
      findsOneWidget,
    );
    verifyNever(() => repository.revokeAccessToken(any()));

    await tester.tap(find.text('撤銷').last);
    await tester.pumpAndSettle();

    verify(() => repository.revokeAccessToken('at_group')).called(1);
    expect(find.byType(MyBotDetailScreen), findsNothing);
    expect(find.text('已撤銷「MuseBot 旅遊群組」'), findsOneWidget);
  });

  testWidgets('取消確認不撤銷', (tester) async {
    await pumpDetail(tester, MyBot.fromAccessToken(_museBot));

    await tapRevoke(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    verifyNever(() => repository.revokeAccessToken(any()));
    expect(find.byType(MyBotDetailScreen), findsOneWidget);
  });

  testWidgets('登入授權撤銷用 client_id', (tester) async {
    when(
      () => repository.revokeConnectedApp(_claude.clientId),
    ).thenAnswer((_) async {});
    await pumpDetail(tester, MyBot.fromLoginAuthorization(_claude));

    await tapRevoke(tester);
    expect(find.text('「Claude」會立即失去存取權，已經貼在工具裡的設定會失效，無法復原。'), findsOneWidget);
    await tester.tap(find.text('撤銷').last);
    await tester.pumpAndSettle();

    verify(() => repository.revokeConnectedApp(_claude.clientId)).called(1);
    expect(find.byType(MyBotDetailScreen), findsNothing);
  });

  testWidgets('撤銷失敗留在詳情頁並可重試', (tester) async {
    var calls = 0;
    when(() => repository.revokeAccessToken('at_group')).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('offline');
    });
    await pumpDetail(tester, MyBot.fromAccessToken(_museBot));

    await tapRevoke(tester);
    await tester.tap(find.text('撤銷').last);
    await tester.pumpAndSettle();

    expect(find.byType(MyBotDetailScreen), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.text('撤銷失敗，請稍後再試'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤銷').last);
    await tester.pumpAndSettle();

    expect(find.byType(MyBotDetailScreen), findsNothing);
  });

  testWidgets('重新建立帶舊存取權杖開啟連線流程', (tester) async {
    await pumpDetail(tester, MyBot.fromAccessToken(_museBot));

    final recreate = find.byKey(const ValueKey('my-bot-recreate'));
    await tester.ensureVisible(recreate);
    await tester.pumpAndSettle();
    await tester.ensureVisible(recreate);
    await tester.tap(recreate);
    await tester.pumpAndSettle();

    expect(find.text('connect /bot/connect?from=at_group'), findsOneWidget);
  });
}
