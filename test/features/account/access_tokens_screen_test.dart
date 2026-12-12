import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/account/access_tokens_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';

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

  Future<void> openCreateForm(WidgetTester tester) async {
    await tester.tap(find.byTooltip('建立存取權杖'));
    await tester.pumpAndSettle();
    expect(find.text('建立存取權杖'), findsOneWidget);
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      // 表單本身的捲動區（TextField 內部也有 Scrollable，不能取 last）。
      scrollable: find
          .descendant(
            of: find.byKey(const Key('access-token-create-form')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  Switch scopeSwitch(WidgetTester tester, String scope) =>
      tester.widget<Switch>(find.byKey(Key('access-token-scope-$scope')));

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

  group('建立', () {
    testWidgets('預設只勾查看行程、全部行程、30 天；建立後明文只顯示在建立完成頁', (tester) async {
      when(
        () => repository.createAccessToken(
          name: any(named: 'name'),
          scopes: any(named: 'scopes'),
          tripRange: any(named: 'tripRange'),
          expiresInDays: any(named: 'expiresInDays'),
        ),
      ).thenAnswer(
        (_) async => CreatedAccessToken(
          token: 'tripline_pat_SECRETVALUE123',
          accessToken: AccessToken(
            id: 'at_new',
            name: '個人行程備份',
            tokenHint: 'E123',
            scopes: const ['trips:read'],
            tripRange: const TripRange.all(),
            expiresAt: _isoFromNow(const Duration(days: 30)),
            createdAt: _isoFromNow(Duration.zero),
          ),
        ),
      );
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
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
      await pumpScreen(tester);
      await openCreateForm(tester);

      expect(scopeSwitch(tester, 'trips:read').value, isTrue);
      for (final scope in kAccessScopes.skip(1)) {
        expect(scopeSwitch(tester, scope).value, isFalse, reason: scope);
      }
      // 沒有名稱不能建立。
      final submit = find.byKey(const Key('access-token-create-submit'));
      expect(tester.widget<TpToolbarTextButton>(submit).onPressed, isNull);

      await tester.enterText(
        find.byKey(const Key('access-token-name')),
        '個人行程備份',
      );
      await tester.pump();
      await scrollTo(tester, find.text('30 天（建議）'));
      expect(find.text('最長 90 天。到期後自動失效，需要時再建立一組。'), findsOneWidget);

      await tester.tap(submit);
      await tester.pumpAndSettle();

      verify(
        () => repository.createAccessToken(
          name: '個人行程備份',
          scopes: const ['trips:read'],
          tripRange: any(named: 'tripRange', that: _isAllTrips),
          expiresInDays: 30,
        ),
      ).called(1);
      expect(find.text('存取權杖已建立'), findsOneWidget);
      expect(find.text('tripline_pat_SECRETVALUE123'), findsOneWidget);
      expect(find.textContaining('唯一一次顯示完整的存取權杖'), findsOneWidget);

      // 還沒複製就按完成：先確認。
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(find.text('還沒複製存取權杖'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '返回複製'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('複製存取權杖'));
      await tester.pumpAndSettle();
      expect(copied, 'tripline_pat_SECRETVALUE123');
      expect(find.text('已複製存取權杖'), findsOneWidget);
      // 等頂部通知橫幅收起，否則會蓋住「完成」。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      // 回到列表，明文不再出現，清單重新讀取。
      expect(find.text('存取權杖'), findsOneWidget);
      expect(find.textContaining('tripline_pat_'), findsNothing);
      verify(() => repository.fetchAccessTokens()).called(2);
    });

    testWidgets('選群組裡的 bot 顯示警告，勾寫入範圍時加重提醒', (tester) async {
      await pumpScreen(tester);
      await openCreateForm(tester);

      expect(find.text('注意：群組裡的每個人都能用你的身分'), findsNothing);
      await tester.tap(find.text('群組裡的 bot（多人共用）'));
      await tester.pumpAndSettle();

      expect(find.text('注意：群組裡的每個人都能用你的身分'), findsOneWidget);
      expect(find.textContaining('讀取你選的行程'), findsOneWidget);

      await tester.tap(find.byKey(const Key('access-token-scope-trips:write')));
      await tester.pumpAndSettle();
      expect(find.textContaining('讀取並修改你選的行程'), findsOneWidget);
    });

    testWidgets('指定行程與其他到期天數送進 api', (tester) async {
      when(
        () => repository.createAccessToken(
          name: any(named: 'name'),
          scopes: any(named: 'scopes'),
          tripRange: any(named: 'tripRange'),
          expiresInDays: any(named: 'expiresInDays'),
        ),
      ).thenAnswer(
        (_) async => CreatedAccessToken(
          token: 'tripline_pat_X',
          accessToken: groupToken,
        ),
      );
      await pumpScreen(tester);
      await openCreateForm(tester);
      await tester.enterText(
        find.byKey(const Key('access-token-name')),
        'MuseBot',
      );
      await tester.tap(
        find.byKey(const Key('access-token-scope-favorites:read')),
      );
      await tester.pump();

      await scrollTo(tester, find.text('指定行程'));
      await tester.tap(find.text('指定行程'));
      await tester.pumpAndSettle();
      expect(find.text('你的角色：擁有者'), findsOneWidget);
      await tester.tap(find.text('沖繩五日自駕'));
      await tester.pump();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('7 天'));
      await tester.tap(find.text('7 天'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('access-token-create-submit')));
      await tester.pumpAndSettle();

      final captured = verify(
        () => repository.createAccessToken(
          name: 'MuseBot',
          scopes: const ['trips:read', 'favorites:read'],
          tripRange: captureAny(named: 'tripRange'),
          expiresInDays: 7,
        ),
      ).captured;
      final range = captured.single as TripRange;
      expect(range.isAll, isFalse);
      expect(range.tripIds, ['okinawa']);
    });

    testWidgets('已達上限顯示可理解的訊息並留在表單', (tester) async {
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
      await pumpScreen(tester);
      await openCreateForm(tester);
      await tester.enterText(find.byKey(const Key('access-token-name')), 'X');
      await tester.pump();
      await tester.tap(find.byKey(const Key('access-token-create-submit')));
      await tester.pumpAndSettle();

      expect(find.text('最多只能有 10 組存取權杖，請先撤銷不用的再建立。'), findsOneWidget);
      expect(find.text('建立存取權杖'), findsOneWidget);
    });

    testWidgets('關掉所有存取範圍時不能建立', (tester) async {
      await pumpScreen(tester);
      await openCreateForm(tester);
      await tester.enterText(find.byKey(const Key('access-token-name')), 'X');
      await tester.tap(find.byKey(const Key('access-token-scope-trips:read')));
      await tester.pump();

      final submit = find.byKey(const Key('access-token-create-submit'));
      expect(tester.widget<TpToolbarTextButton>(submit).onPressed, isNull);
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

final _isAllTrips = predicate<TripRange>((range) => range.isAll, '全部行程');
