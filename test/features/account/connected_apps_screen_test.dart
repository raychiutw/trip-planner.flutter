import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/features/account/connected_apps_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/oauth.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_settings_group.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAccountRepository mockAccountRepository;
  late MockAuthRepository mockAuthRepository;

  const connectedApp = ConnectedApp(
    clientId: 'tp_alpha',
    appName: 'Alpha App',
    appDescription: '行程同步工具',
    homepageUrl: 'https://alpha.example.com',
    status: 'active',
    scopes: ['openid', 'email'],
    grantedAt: 1783500000000,
  );

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          accountRepositoryProvider.overrideWithValue(mockAccountRepository),
          authRepositoryProvider.overrideWithValue(mockAuthRepository),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ConnectedAppsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    mockAccountRepository = MockAccountRepository();
    mockAuthRepository = MockAuthRepository();
    when(
      mockAuthRepository.fetchAiAuthorization,
    ).thenAnswer((_) async => false);
    when(mockAuthRepository.authorizeAi).thenAnswer((_) async => true);
    when(
      () => mockAccountRepository.fetchConnectedApps(),
    ).thenAnswer((_) async => const [connectedApp]);
    when(
      () => mockAccountRepository.revokeConnectedApp(any()),
    ).thenAnswer((_) async {});
  });

  Future<void> openDetail(WidgetTester tester, String clientId) async {
    await tester.tap(find.byKey(Key('connected-app-row-$clientId')));
    await tester.pumpAndSettle();
  }

  Future<void> confirmRevoke(WidgetTester tester, String appName) async {
    final revoke = find.text('撤銷 $appName 的存取');
    await tester.scrollUntilVisible(
      revoke,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(revoke);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
  }

  testWidgets('列表只放名稱與授權日期，點進詳情看使用者可理解的權限', (tester) async {
    await pumpScreen(tester);

    expect(find.text('已連結的應用程式'), findsOneWidget);
    expect(find.text('Alpha App'), findsOneWidget);
    expect(find.text('alpha.example.com · 授權於 2026/7/8'), findsOneWidget);
    expect(find.textContaining('1783500000000'), findsNothing);
    expect(find.text('您的電子郵件地址'), findsNothing);

    await openDetail(tester, 'tp_alpha');

    expect(find.text('識別您的身分（唯一 ID）'), findsOneWidget);
    expect(find.text('您的電子郵件地址'), findsOneWidget);
    expect(find.text('openid'), findsNothing);
    expect(find.text('2026/7/8'), findsOneWidget);
    // 預先註冊的 OAuth client 沒有行程範圍。
    expect(find.text('行程範圍'), findsNothing);
    expect(find.text('撤銷 Alpha App 的存取'), findsOneWidget);
  });

  testWidgets('MCP client 詳情顯示存取範圍與行程範圍，撤銷用網址 client_id', (tester) async {
    const mcpApp = ConnectedApp(
      clientId: 'https://claude.ai/oauth/mcp-client-metadata',
      appName: 'Claude',
      homepageUrl: 'https://claude.ai',
      status: 'active',
      scopes: ['trips:read', 'favorites:read'],
      grantedAt: 1783500000000,
      kind: 'mcp_oauth',
      tripRange: TripRange.selected(['okinawa']),
    );
    when(
      () => mockAccountRepository.fetchConnectedApps(),
    ).thenAnswer((_) async => const [mcpApp]);
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          accountRepositoryProvider.overrideWithValue(mockAccountRepository),
          authRepositoryProvider.overrideWithValue(mockAuthRepository),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const [
              TripSummary(tripId: 'okinawa', name: '沖繩五日自駕'),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ConnectedAppsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('claude.ai · 授權於 2026/7/8'), findsOneWidget);
    await openDetail(tester, mcpApp.clientId);

    expect(find.text('查看行程'), findsOneWidget);
    expect(find.text('查看收藏'), findsOneWidget);
    expect(find.text('行程範圍'), findsOneWidget);
    expect(find.text('沖繩五日自駕'), findsOneWidget);
    expect(find.textContaining('存取範圍與你在該行程的角色取交集'), findsOneWidget);

    await confirmRevoke(tester, 'Claude');
    await tester.pumpAndSettle();

    verify(
      () => mockAccountRepository.revokeConnectedApp(mcpApp.clientId),
    ).called(1);
    expect(find.text('已撤銷 Claude'), findsOneWidget);
  });

  testWidgets('顯示 AI owner 授權卡，成功後刷新清單', (tester) async {
    await pumpScreen(tester);

    expect(find.byKey(const ValueKey('ai-authorize-card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-authorize-btn')));
    await tester.pumpAndSettle();

    verify(mockAuthRepository.authorizeAi).called(1);
    verify(() => mockAccountRepository.fetchConnectedApps()).called(2);
    expect(find.byKey(const ValueKey('ai-authorize-on')), findsOneWidget);
  });

  testWidgets('AI 授權未完成時保留操作並顯示錯誤', (tester) async {
    when(mockAuthRepository.authorizeAi).thenAnswer((_) async => false);
    await pumpScreen(tester);

    await tester.tap(find.byKey(const ValueKey('ai-authorize-btn')));
    await tester.pumpAndSettle();

    expect(find.text('授權未完成，請再試一次。'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-authorize-btn')), findsOneWidget);
  });

  testWidgets('撤銷 app 需確認，確認後呼叫 repository 並回到列表', (tester) async {
    await pumpScreen(tester);
    await openDetail(tester, 'tp_alpha');

    await tester.tap(find.text('撤銷 Alpha App 的存取'));
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.text('撤銷 Alpha App？'), findsOneWidget);
    expect(find.textContaining('無法復原'), findsOneWidget);

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
    await tester.pumpAndSettle();

    verify(
      () => mockAccountRepository.revokeConnectedApp('tp_alpha'),
    ).called(1);
    expect(find.text('已撤銷 Alpha App'), findsOneWidget);
    expect(find.text('已連結的應用程式'), findsOneWidget);
    expect(find.byKey(const Key('connected-app-row-tp_alpha')), findsNothing);
  });

  testWidgets('撤銷成功後 manual refresh 不會讓舊快取項目復活', (tester) async {
    await pumpScreen(tester);
    await openDetail(tester, 'tp_alpha');
    await confirmRevoke(tester, 'Alpha App');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connected-app-row-tp_alpha')), findsNothing);

    final refreshIndicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await refreshIndicator.onRefresh();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connected-app-row-tp_alpha')), findsNothing);
    verify(
      () => mockAccountRepository.fetchConnectedApps(),
    ).called(greaterThanOrEqualTo(3));
  });

  testWidgets('撤銷失敗不顯示後端 detail 原文，改顯示繁中訊息', (tester) async {
    when(() => mockAccountRepository.revokeConnectedApp(any())).thenThrow(
      const ApiError(
        status: 500,
        code: 'INTERNAL',
        message: 'internal',
        detail: 'D1_ERROR: no such table grants',
      ),
    );
    await pumpScreen(tester);
    await openDetail(tester, 'tp_alpha');
    await confirmRevoke(tester, 'Alpha App');
    await tester.pumpAndSettle();

    expect(find.textContaining('D1_ERROR'), findsNothing);
    expect(find.text('伺服器暫時無法處理，請稍後再試'), findsOneWidget);
  });

  testWidgets('同一應用程式重新授權後，重新整理顯示新的授權', (tester) async {
    await pumpScreen(tester);
    await openDetail(tester, 'tp_alpha');
    await confirmRevoke(tester, 'Alpha App');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connected-app-row-tp_alpha')), findsNothing);

    when(() => mockAccountRepository.fetchConnectedApps()).thenAnswer(
      (_) async => const [
        ConnectedApp(
          clientId: 'tp_alpha',
          appName: 'Alpha App',
          appDescription: '行程同步工具',
          homepageUrl: 'https://alpha.example.com',
          status: 'active',
          scopes: ['openid', 'email'],
          grantedAt: 1783500001000,
        ),
      ],
    );

    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connected-app-row-tp_alpha')), findsOneWidget);
  });

  testWidgets('撤銷 pending 期間鎖定操作，失敗時留在詳情並可重試', (tester) async {
    final revokeCompleter = Completer<void>();
    when(
      () => mockAccountRepository.revokeConnectedApp('tp_alpha'),
    ).thenAnswer((_) => revokeCompleter.future);
    await pumpScreen(tester);
    await openDetail(tester, 'tp_alpha');

    final revokeFinder = find.byKey(const Key('connected-app-revoke-tp_alpha'));
    expect(tester.getSize(revokeFinder).height, greaterThanOrEqualTo(44));

    await confirmRevoke(tester, 'Alpha App');
    await tester.pump();

    expect(tester.widget<TpSettingsRow>(revokeFinder).onTap, isNull);
    expect(
      find.descendant(
        of: revokeFinder,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    verify(
      () => mockAccountRepository.revokeConnectedApp('tp_alpha'),
    ).called(1);

    revokeCompleter.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(find.text('撤銷應用程式失敗，請稍後再試'), findsOneWidget);
    expect(tester.widget<TpSettingsRow>(revokeFinder).onTap, isNotNull);
    expect(find.widgetWithText(TextButton, '重試'), findsOneWidget);
  });

  testWidgets('載入失敗仍保留返回與重試，空狀態可辨識', (tester) async {
    when(
      () => mockAccountRepository.fetchConnectedApps(),
    ).thenAnswer((_) => Future<List<ConnectedApp>>.error(Exception('offline')));
    await pumpScreen(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsOneWidget);
    expect(find.text('無法載入已連結的應用程式'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '重試'), findsOneWidget);

    when(
      () => mockAccountRepository.fetchConnectedApps(),
    ).thenAnswer((_) async => const <ConnectedApp>[]);
    await tester.tap(find.widgetWithText(TextButton, '重試'));
    await tester.pumpAndSettle();

    expect(find.text('目前沒有已連結的應用程式'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsOneWidget);
  });
}
