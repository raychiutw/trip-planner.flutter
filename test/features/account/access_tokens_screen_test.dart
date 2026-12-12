import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/account/access_tokens_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

String _isoFromNow(Duration offset) =>
    DateTime.now().toUtc().add(offset).toIso8601String();

void main() {
  late MockAccountRepository repository;

  setUpAll(() {
    registerFallbackValue(const TripRange.all());
  });

  final groupToken = AccessToken(
    id: 'at_group',
    name: 'MuseBot 旅遊群組',
    tokenHint: '3f9a',
    scopes: const ['trips:read'],
    tripRange: const TripRange.selected(['okinawa']),
    expiresAt: _isoFromNow(const Duration(days: 22, hours: 12)),
    lastUsedAt: _isoFromNow(const Duration(hours: -2)),
    createdAt: _isoFromNow(const Duration(days: -7)),
  );
  final personalToken = AccessToken(
    id: 'at_personal',
    name: '個人筆記同步',
    tokenHint: 'b21c',
    scopes: const ['trips:read', 'trips:write'],
    tripRange: const TripRange.all(),
    expiresAt: _isoFromNow(const Duration(days: 4, hours: 12)),
    createdAt: _isoFromNow(const Duration(days: -85)),
  );

  const trips = [
    TripSummary(tripId: 'okinawa', name: '沖繩五日自駕', role: 'owner'),
    TripSummary(tripId: 'kyoto', name: '京都賞楓', role: 'viewer'),
  ];

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          accountRepositoryProvider.overrideWithValue(repository),
          myTripsProvider.overrideWith((ref) => Stream.value(trips)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccessTokensScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = MockAccountRepository();
    when(
      () => repository.fetchAccessTokens(),
    ).thenAnswer((_) async => [groupToken, personalToken]);
    when(() => repository.revokeAccessToken(any())).thenAnswer((_) async {});
  });

  group('列表', () {
    testWidgets('列出名稱、存取範圍、行程範圍、剩餘天數與上次使用', (tester) async {
      await pumpScreen(tester);

      expect(find.text('存取權杖'), findsOneWidget);
      expect(find.text('MuseBot 旅遊群組'), findsOneWidget);
      expect(find.text('查看行程 · 沖繩五日自駕\n剩 22 天 · 上次使用 2 小時前'), findsOneWidget);
      expect(find.text('查看行程、修改行程 · 全部行程\n剩 4 天 · 尚未使用'), findsOneWidget);
      // 列表只有末四碼，沒有明文。
      expect(find.textContaining('tripline_pat_'), findsNothing);
    });

    testWidgets('空狀態與載入失敗重試', (tester) async {
      when(
        () => repository.fetchAccessTokens(),
      ).thenAnswer((_) => Future<List<AccessToken>>.error(Exception('x')));
      await pumpScreen(tester);

      expect(find.text('無法載入存取權杖'), findsOneWidget);
      when(
        () => repository.fetchAccessTokens(),
      ).thenAnswer((_) async => const []);
      await tester.tap(find.widgetWithText(TextButton, '重試'));
      await tester.pumpAndSettle();

      expect(find.text('還沒有存取權杖'), findsOneWidget);
    });
  });

  group('詳情與撤銷', () {
    testWidgets('詳情顯示末四碼、存取範圍與行程範圍', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('MuseBot 旅遊群組'));
      await tester.pumpAndSettle();

      expect(find.text('tripline_pat_••••3f9a'), findsOneWidget);
      expect(find.text('2 小時前'), findsOneWidget);
      expect(find.text('查看行程'), findsOneWidget);
      expect(find.text('沖繩五日自駕'), findsOneWidget);
      expect(find.text('撤銷存取權杖'), findsOneWidget);
    });

    testWidgets('撤銷需確認，成功後回列表且不再列出', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('MuseBot 旅遊群組'));
      await tester.pumpAndSettle();

      when(
        () => repository.fetchAccessTokens(),
      ).thenAnswer((_) async => [personalToken]);
      await tester.tap(find.text('撤銷存取權杖'));
      await tester.pumpAndSettle();
      expect(find.text('撤銷「MuseBot 旅遊群組」？'), findsOneWidget);
      expect(find.textContaining('無法復原'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
      await tester.pumpAndSettle();

      verify(() => repository.revokeAccessToken('at_group')).called(1);
      expect(find.text('已撤銷「MuseBot 旅遊群組」'), findsOneWidget);
      expect(find.text('存取權杖'), findsOneWidget);
      expect(find.text('MuseBot 旅遊群組'), findsNothing);
    });

    testWidgets('撤銷失敗留在詳情頁並可重試', (tester) async {
      when(
        () => repository.revokeAccessToken(any()),
      ).thenThrow(Exception('offline'));
      await pumpScreen(tester);
      await tester.tap(find.text('MuseBot 旅遊群組'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤銷存取權杖'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
      await tester.pumpAndSettle();

      expect(find.text('撤銷存取權杖失敗，請稍後再試'), findsOneWidget);
      expect(find.text('tripline_pat_••••3f9a'), findsOneWidget);
    });
  });
}
