import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/adaptive.dart' show AppKeyboardDismissRegion;
import 'package:tripline/app/server_data_refresh.dart';
import 'package:tripline/features/expense/expense_detail_screen.dart';
import 'package:tripline/features/expense/expense_members_screen.dart';
import 'package:tripline/features/expense/expense_screen.dart';
import 'package:tripline/features/expense/expense_settlement_screen.dart';
import 'package:tripline/features/trips/current_trip_provider.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_segmented_control.dart';
import 'package:tripline/ui/tp_form.dart';

import '../../helpers/fake_oauth.dart';
import '../../helpers/solid_accent.dart';

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

const _okinawa = TripSummary(
  tripId: 'okinawa',
  name: 'okinawa',
  title: '沖繩旅行',
  role: 'owner',
);
const _tokyo = TripSummary(
  tripId: 'tokyo',
  name: 'tokyo',
  title: '東京週末',
  role: 'viewer',
);

const _ramen = {
  'id': 'e-1',
  'currency': 'JPY',
  'amount': 4800,
  'payerId': 'm-b',
  'splitMethod': 'equal',
  'splits': [
    {'memberId': 'm-a'},
    {'memberId': 'm-b'},
  ],
  'title': '一蘭拉麵',
  'date': '2027-03-12',
  'category': 'food',
  'note': null,
  'version': 1,
};

const _taxi = {
  'id': 'e-2',
  'currency': 'TWD',
  'amount': 600,
  'payerId': 'm-a',
  'splitMethod': 'equal',
  'splits': [
    {'memberId': 'm-a'},
    {'memberId': 'm-b'},
  ],
  'title': '計程車',
  'date': '2027-03-13',
  'version': 1,
};

ExpenseLedger ledgerOf({
  String tripId = 'okinawa',
  List<Map<String, dynamic>> expenses = const [],
  List<Map<String, dynamic>> repayments = const [],
  bool canWrite = true,
  String? myMemberId = 'm-a',
  int settingsVersion = 1,
  String? settlementCurrency,
  Map<String, String> rates = const {},
  List<Map<String, dynamic>> extraMembers = const [],
}) => ExpenseLedger.fromJson({
  'tripId': tripId,
  'settings': {
    'tripId': tripId,
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY'],
    'settlementCurrency': settlementCurrency,
    'rates': rates,
    'version': settingsVersion,
  },
  'members': [
    {'id': 'm-a', 'name': '阿明', 'userId': 'u-a', 'version': 0},
    {'id': 'm-b', 'name': '小美', 'userId': 'u-b', 'version': 0},
    ...extraMembers,
  ],
  'expenses': expenses,
  'repayments': repayments,
  'myMemberId': myMemberId,
  'canWrite': canWrite,
});

void main() {
  late ProviderContainer container;
  late GoRouter router;
  late _MockExpenseRepo repo;
  late Map<String, Stream<ExpenseLedger> Function()> ledgers;
  late List<LedgerOp> submitted;

  setUpAll(() {
    registerFallbackValue(
      const LedgerOp.delete(LedgerCollection.expenses, 'x', 0),
    );
  });

  setUp(() {
    repo = _MockExpenseRepo();
    submitted = [];
    ledgers = {
      'okinawa': () => Stream.value(ledgerOf()),
      'tokyo': () => Stream.value(
        ledgerOf(tripId: 'tokyo', canWrite: false, myMemberId: null),
      ),
    };
    when(
      () => repo.watchLedger(any()),
    ).thenAnswer((inv) => ledgers[inv.positionalArguments.first as String]!());
    when(repo.fetchCurrencies).thenAnswer(
      (_) async => const [
        CurrencyOption(code: 'JPY', name: '日圓', decimals: 0),
        CurrencyOption(code: 'TWD', name: '新台幣', decimals: 0),
      ],
    );
    when(() => repo.submit(any(), any())).thenAnswer((inv) async {
      submitted.add(inv.positionalArguments[1] as LedgerOp);
    });
  });

  Future<void> pumpExpense(
    WidgetTester tester, {
    List<TripSummary> trips = const [_okinawa, _tokyo],
    String initialLocation = '/expense?tripId=okinawa',
    CacheStore? cache,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        cacheStoreProvider.overrideWithValue(cache ?? InMemoryCacheStore()),
        // 每次讀取都給新的 stream：回到前景時 invalidate 會重新訂閱。
        myTripsProvider.overrideWith((ref) => Stream.value(trips)),
        expenseRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/expense',
          builder: (context, state) =>
              ExpenseScreen(initialTripId: state.uri.queryParameters['tripId']),
          routes: [
            GoRoute(
              path: ':tripId/settlement',
              builder: (context, state) => ExpenseSettlementScreen(
                tripId: state.pathParameters['tripId']!,
              ),
            ),
            GoRoute(
              path: ':tripId/members',
              builder: (context, state) =>
                  ExpenseMembersScreen(tripId: state.pathParameters['tripId']!),
            ),
            GoRoute(
              path: ':tripId/expenses/:expenseId',
              builder: (context, state) => ExpenseDetailScreen(
                tripId: state.pathParameters['tripId']!,
                expenseId: state.pathParameters['expenseId']!,
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/new-trip',
          builder: (context, state) => const Text('new-trip'),
        ),
        GoRoute(
          path: '/edit-trip/:tripId',
          builder: (context, state) =>
              Text('edit-trip:${state.pathParameters['tripId']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          builder: (context, child) => RefreshServerDataOnResume(
            child: AppKeyboardDismissRegion(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String location() =>
      router.routerDelegate.currentConfiguration.uri.toString();

  final addButton = find.byKey(const ValueKey('expense-add'));
  Finder sheetTitle(String title) => find.descendant(
    of: find.byKey(const ValueKey('app-form-header')),
    matching: find.text(title),
  );
  final expenseSheet = sheetTitle('記支出');
  final repaymentSheet = sheetTitle('記還款');

  testWidgets('標題是目前行程，從標題換行程後網址與目前行程一起換', (tester) async {
    await pumpExpense(tester);

    final title = find.byKey(const ValueKey('trip-title-button'));
    expect(
      find.descendant(of: title, matching: find.text('沖繩旅行')),
      findsOneWidget,
    );

    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-picker-item-tokyo')));
    await tester.pumpAndSettle();

    expect(container.read(currentTripIdProvider).value, 'tokyo');
    expect(location(), '/expense?tripId=tokyo');
    expect(
      find.descendant(of: title, matching: find.text('東京週末')),
      findsOneWidget,
    );
  });

  testWidgets('還沒有支出：不顯示 hero，說明之後會看到什麼，按「記支出」打開表單', (tester) async {
    await pumpExpense(tester);

    expect(find.byKey(const ValueKey('expense-hero')), findsNothing);
    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('記下第一筆支出後，這裡會顯示你應收或應付的金額。'), findsOneWidget);
    expect(addButton, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '記支出'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expense-amount-field')), findsOneWidget);
  });

  testWidgets('檢視成員：上方說明只能看，沒有「＋」與記支出', (tester) async {
    await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

    expect(find.text('你是檢視成員，只能看'), findsOneWidget);
    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('有人記下支出後，這裡會列出每一筆。'), findsOneWidget);
    expect(find.text('記支出'), findsNothing);
    expect(addButton, findsNothing);
  });

  testWidgets('寫入權限看帳本不看行程角色：owner 但帳本說不能寫就沒有「＋」', (tester) async {
    ledgers['okinawa'] = () => Stream.value(ledgerOf(canWrite: false));
    await pumpExpense(tester);

    expect(addButton, findsNothing);
    expect(find.text('你是檢視成員，只能看'), findsOneWidget);
  });

  testWidgets('帳本還沒讀到時不給寫', (tester) async {
    final pending = StreamController<ExpenseLedger>();
    addTearDown(pending.close);
    ledgers['okinawa'] = () => pending.stream;
    await pumpExpense(tester);

    expect(addButton, findsNothing);
  });

  testWidgets('沒有行程時引導建立行程', (tester) async {
    await pumpExpense(tester, trips: const [], initialLocation: '/expense');

    expect(find.text('新增第一個行程後，就能在這裡記下旅伴先墊的錢，最後算出誰該付誰多少。'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '新增行程'));
    await tester.pumpAndSettle();
    expect(find.text('new-trip'), findsOneWidget);
  });

  testWidgets('從沒在線上打開過分帳的行程，離線時顯示需要先連線一次', (tester) async {
    ledgers['okinawa'] = () => Stream.error(
      DioException(
        requestOptions: RequestOptions(path: '/trips/okinawa/ledger'),
        type: DioExceptionType.connectionError,
      ),
    );
    await pumpExpense(tester);

    expect(find.text('需要先連線一次'), findsOneWidget);
    expect(addButton, findsNothing);
  });

  testWidgets('不是這趟的分帳成員時說明，不顯示重試', (tester) async {
    ledgers['okinawa'] = () => Stream.error(
      const ApiError(status: 403, code: 'PERM_DENIED', message: 'denied'),
    );
    await pumpExpense(tester);

    expect(find.text('看不到這趟的帳本'), findsOneWidget);
    expect(addButton, findsNothing);
  });

  testWidgets('其他讀取錯誤可以重試', (tester) async {
    var calls = 0;
    ledgers['okinawa'] = () {
      calls++;
      return calls == 1
          ? Stream.error(
              const ApiError(status: 500, code: 'SYS', message: 'boom'),
            )
          : Stream.value(ledgerOf());
    };
    await pumpExpense(tester);
    expect(find.text('帳本載入失敗'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.text('還沒有支出'), findsOneWidget);
  });

  testWidgets('幣別還沒確認時，提示先確認並導向行程的幣別設定', (tester) async {
    ledgers['okinawa'] = () => Stream.value(ledgerOf(settingsVersion: 0));
    await pumpExpense(tester);

    expect(find.text('先確認旅行幣別'), findsOneWidget);
    expect(find.text('還沒有支出'), findsNothing);
    await tester.tap(find.text('確認幣別'));
    await tester.pumpAndSettle();
    expect(find.text('edit-trip:okinawa'), findsOneWidget);
  });

  testWidgets('帳本列：名稱、付款人與分攤、金額與你的份', (tester) async {
    ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
    await pumpExpense(tester);

    expect(find.text('一蘭拉麵'), findsOneWidget);
    expect(find.text('小美付 · 2 人均分'), findsOneWidget);
    expect(find.text('¥4,800'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('expense-row-e-1')),
        matching: find.text('你的份 ¥2,400'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('沒有名稱的支出顯示「未命名支出」，還沒送出的那筆標「尚未同步」', (tester) async {
    ledgers['okinawa'] = () => Stream.value(
      ledgerOf(
        expenses: [
          {..._ramen, 'title': null},
          _taxi,
        ],
      ),
    );
    final cache = InMemoryCacheStore();
    await cache.appendMutation(
      const QueuedMutation(
        id: 'q-1',
        method: 'PUT',
        path: '/trips/okinawa/expenses/e-1',
        type: 'expense.put',
        cacheKey: 'GET /trips/okinawa/ledger',
        args: {'id': 'e-1'},
        createdAt: 't',
      ),
    );
    await pumpExpense(tester, cache: cache);

    Finder inRow(String id, String text) => find.descendant(
      of: find.byKey(ValueKey('expense-row-$id')),
      matching: find.text(text),
    );
    expect(inRow('e-1', '未命名支出'), findsOneWidget);
    expect(inRow('e-1', '尚未同步'), findsOneWidget);
    expect(inRow('e-2', '尚未同步'), findsNothing);

    await tester.tap(find.text('未命名支出'));
    await tester.pumpAndSettle();
    expect(find.text('餐飲 · 3/12（五） · 尚未同步'), findsOneWidget);
  });

  testWidgets('不能寫的人看到總花費，帳本列沒有選單', (tester) async {
    ledgers['tokyo'] = () => Stream.value(
      ledgerOf(
        tripId: 'tokyo',
        canWrite: false,
        myMemberId: null,
        expenses: [_ramen],
      ),
    );
    await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

    expect(find.text('總支出 ¥4,800'), findsOneWidget);
    expect(find.text('¥4,800'), findsOneWidget);
    expect(find.byKey(const ValueKey('expense-row-more-e-1')), findsNothing);
  });

  group('結算 hero（#1889）', () {
    final hero = find.byKey(const ValueKey('expense-hero'));
    Finder inHero(String text) =>
        find.descendant(of: hero, matching: find.text(text));

    testWidgets('成員：hero 在捲動內容最上方，標題是應收應付，下方我付了與我的份', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      await pumpExpense(tester);

      expect(
        find.descendant(of: find.byType(CustomScrollView), matching: hero),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tp-root-glass-header')),
          matching: hero,
        ),
        findsNothing,
      );
      expect(inHero('結算'), findsOneWidget);
      expect(inHero('你應付 ¥2,400、應收 NT\$300'), findsOneWidget);
      expect(
        inHero('2 人 · 2 筆 · 總支出 ¥4,800 + NT\$600 · 各幣別分開計算'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('我付了 NT\$600'), findsOneWidget);
      expect(find.bySemanticsLabel('我的份 ¥2,400 + NT\$300'), findsOneWidget);
      final heroTop = tester.getTopLeft(hero).dy;
      final firstRowTop = tester
          .getTopLeft(find.byKey(const ValueKey('expense-row-e-2')))
          .dy;
      expect(heroTop, lessThan(firstRowTop));
    });

    testWidgets('viewer：hero 標題是總支出，沒有我付了與我的份', (tester) async {
      ledgers['tokyo'] = () => Stream.value(
        ledgerOf(
          tripId: 'tokyo',
          canWrite: false,
          myMemberId: null,
          expenses: [_ramen],
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

      expect(inHero('總支出 ¥4,800'), findsOneWidget);
      expect(inHero('2 人 · 1 筆 · 你可以查看，但不能記帳'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tp-brand-hero-stat-我付了')),
        findsNothing,
      );
    });

    testWidgets('首頁沒有實心柔褐：「＋」是玻璃上的圖示，讀作「記支出」', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      await pumpExpense(tester);

      expect(
        visibleSolidFills(tester, AppTheme.light().colorScheme.tintFill),
        isEmpty,
      );
      expect(find.bySemanticsLabel('記支出'), findsOneWidget);
    });

    testWidgets('不能記帳時標題列只留「…」，不套群組', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(canWrite: false));
      await pumpExpense(tester);

      expect(find.byKey(const ValueKey('expense-more')), findsOneWidget);
      expect(find.byType(TpToolbarActionGroup), findsNothing);
    });
  });

  group('記支出', () {
    final submit = find.byKey(const ValueKey('expense-form-submit'));
    final amount = find.byKey(const ValueKey('expense-amount-field'));
    final titleField = find.byKey(const ValueKey('expense-title-field'));
    final note = find.byKey(const ValueKey('expense-split-note'));

    Future<void> openForm(WidgetTester tester) async {
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      expect(expenseSheet, findsOneWidget);
    }

    Finder inSplitRow(String memberId, String text) => find.descendant(
      of: find.byKey(ValueKey('expense-split-$memberId')),
      matching: find.text(text),
    );

    Future<void> chooseMethod(WidgetTester tester, String label) async {
      final segment = find.descendant(
        of: find.byType(TpSegmentedControl<SplitMethod>),
        matching: find.text(label),
      );
      await tester.ensureVisible(segment);
      await tester.pumpAndSettle();
      await tester.tap(segment);
      await tester.pumpAndSettle();
    }

    testWidgets('輸入金額與名稱後加入：送出依 id 新增的操作，再重新讀取帳本', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      await tester.enterText(amount, '1200');
      await tester.enterText(titleField, '章魚燒');
      await tester.pump();

      await tester.tap(submit);
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.put);
      expect(op.collection, LedgerCollection.expenses);
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(op.id),
        isTrue,
      );
      expect(op.body['amount'], 1200);
      expect(op.body['currency'], 'JPY');
      expect(op.body['payerId'], 'm-a');
      expect(op.body['title'], '章魚燒');
      expect(op.body['splits'], [
        {'memberId': 'm-a'},
        {'memberId': 'm-b'},
      ]);
      expect(expenseSheet, findsNothing);
      verify(() => repo.watchLedger('okinawa')).called(2);
    });

    testWidgets('名稱是選填：只填金額就能加入', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      expect(find.text('名稱，例如 午餐'), findsOneWidget);

      await tester.enterText(amount, '1200');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(submitted.single.body['amount'], 1200);
      expect(submitted.single.body['title'], isNull);
    });

    testWidgets('左 ✕ 讀作「取消」、右 ✓ 讀作「加入」；沒填金額時 ✓ 停用', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpExpense(tester);
      await openForm(tester);

      expect(find.byTooltip('取消'), findsOneWidget);
      final action = tester.getSemantics(find.bySemanticsLabel('加入'));
      expect(action.flagsCollection.isEnabled, Tristate.isFalse);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);

      await tester.enterText(amount, '300');
      await tester.pump();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('加入'))
            .flagsCollection
            .isEnabled,
        Tristate.isTrue,
      );
      semantics.dispose();
    });

    testWidgets('今天不在行程期間時，日期預設是行程第一天；複製一筆也一樣', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(
        tester,
        trips: const [
          TripSummary(
            tripId: 'okinawa',
            name: 'okinawa',
            title: '沖繩旅行',
            role: 'owner',
            startDate: '2099-03-12',
            endDate: '2099-03-15',
          ),
        ],
      );
      await openForm(tester);
      final date = find.byKey(const ValueKey('expense-date-button'));
      expect(
        find.descendant(of: date, matching: find.text('2099 年 3 月 12 日（四）')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('expense-row-more-e-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('複製一筆'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: date, matching: find.text('2099 年 3 月 12 日（四）')),
        findsOneWidget,
      );
    });

    testWidgets('日期在欄位下方展開月曆，選到的日期帶回列上', (tester) async {
      await pumpExpense(
        tester,
        trips: const [
          TripSummary(
            tripId: 'okinawa',
            name: 'okinawa',
            title: '沖繩旅行',
            role: 'owner',
            startDate: '2099-03-12',
            endDate: '2099-03-15',
          ),
        ],
      );
      await openForm(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final date = find.byKey(const ValueKey('expense-date-button'));
      await tester.tap(date);
      await tester.pumpAndSettle();

      final calendar = find.byType(CalendarDatePicker);
      expect(
        tester.getRect(calendar).top,
        greaterThanOrEqualTo(tester.getRect(date).bottom),
      );
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(
        find.descendant(of: calendar, matching: find.text('14')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: date, matching: find.text('2099 年 3 月 14 日（六）')),
        findsOneWidget,
      );
    });

    testWidgets('改過再按 ✕ 先問捨棄；選「捨棄變更」才關閉', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '300');
      await tester.pump();

      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('捨棄變更'), findsOneWidget);
      expect(expenseSheet, findsOneWidget);

      await tester.tap(find.text('捨棄變更'));
      await tester.pumpAndSettle();
      expect(expenseSheet, findsNothing);
      expect(submitted, isEmpty);
    });

    testWidgets('只排除一位成員也算改過', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.ensureVisible(inSplitRow('m-b', '小美'));
      await tester.pumpAndSettle();
      await tester.tap(inSplitRow('m-b', '小美'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('捨棄變更'), findsOneWidget);
    });

    testWidgets('分攤在同一頁：均分列出每人金額，取消勾選的人不參與', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      expect(note, findsNothing);

      await tester.enterText(amount, '1000');
      await tester.pumpAndSettle();
      expect(inSplitRow('m-a', '¥500'), findsOneWidget);
      expect(tester.widget<Text>(note).data, '2 人均分，每人 ¥500');

      await tester.ensureVisible(inSplitRow('m-b', '小美'));
      await tester.pumpAndSettle();
      await tester.tap(inSplitRow('m-b', '小美'));
      await tester.pumpAndSettle();
      expect(inSplitRow('m-b', '不參與'), findsOneWidget);
      expect(inSplitRow('m-a', '¥1,000'), findsOneWidget);
      expect(tester.widget<Text>(note).data, '1 人均分，每人 ¥1,000');

      await tester.tap(inSplitRow('m-a', '阿明（你）'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(note).data, '至少選一位。');
      expect(
        tester.widget<Text>(note).style?.color,
        Theme.of(tester.element(note)).colorScheme.error,
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);
    });

    testWidgets('均分除不盡時寫「每人約」', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '1001');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(note).data, '2 人均分，每人約 ¥500');
    });

    testWidgets('分攤選「金額」加總不符時紅字顯示還差多少，不能加入', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '1000');
      await chooseMethod(tester, '金額');
      final mine = find.byKey(const ValueKey('expense-split-value-m-a'));
      await tester.ensureVisible(mine);
      await tester.enterText(mine, '600');
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(note).data, '還差 ¥400 未分配');
      expect(
        tester.widget<Text>(note).style?.color,
        Theme.of(tester.element(note)).colorScheme.error,
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('expense-split-value-m-b')),
        '400',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(note).data, '合計 ¥1,000');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted.single.body['splits'], [
        {'memberId': 'm-a', 'value': 600},
        {'memberId': 'm-b', 'value': 400},
      ]);
    });

    testWidgets('分攤選「比例」：名字下方是金額，超過 100% 時標紅', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '1000');
      await chooseMethod(tester, '比例');
      await tester.enterText(
        find.byKey(const ValueKey('expense-split-value-m-a')),
        '70',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-split-value-m-b')),
        '40',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(note).data, '超出 10%');

      await tester.enterText(
        find.byKey(const ValueKey('expense-split-value-m-b')),
        '30',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(note).data, '合計 100%');
      expect(inSplitRow('m-a', '¥700'), findsOneWidget);
    });

    testWidgets('分攤選「份數」：加減份數，名字下方是金額', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '900');
      await chooseMethod(tester, '份數');
      final plus = find.byKey(const ValueKey('expense-shares-plus-m-a'));
      await tester.ensureVisible(plus);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(inSplitRow('m-a', '2 份'), findsOneWidget);
      expect(inSplitRow('m-a', '¥600'), findsOneWidget);
      expect(inSplitRow('m-b', '¥300'), findsOneWidget);
      expect(tester.widget<Text>(note).data, '共 3 份');
    });

    testWidgets('開啟時金額在最上方、自動聚焦，空白提示是 0', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      final editable = tester.state<EditableTextState>(
        find.descendant(of: amount, matching: find.byType(EditableText)),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(
        find.descendant(of: amount, matching: find.text('0')),
        findsOneWidget,
      );
      expect(
        tester.getRect(amount).bottom,
        lessThan(tester.getRect(titleField).top),
      );
    });

    testWidgets('金額欄空白時游標不畫在提示字中間', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final editable = tester.state<EditableTextState>(
        find.descendant(of: amount, matching: find.byType(EditableText)),
      );
      final render = editable.renderEditable;
      final caret = render.localToGlobal(
        render
            .getLocalRectForCaret(editable.textEditingValue.selection.base)
            .topLeft,
      );
      final hint = tester.getRect(
        find.descendant(of: amount, matching: find.text('0')),
      );
      expect(
        caret.dx >= hint.right - 0.5 || caret.dx <= hint.left + 0.5,
        isTrue,
        reason: '游標 x=${caret.dx} 落在 placeholder ${hint.left}–${hint.right} 之內',
      );
    });

    testWidgets('不合這個幣別的金額在下方說明原因，空白時不說', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final error = find.byKey(const ValueKey('expense-amount-error'));
      expect(error, findsNothing);

      await tester.enterText(amount, '12.5');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(error).data, '日圓不能有小數');
      await tester.enterText(amount, '0');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(error).data, '請輸入大於 0 的金額');
      await tester.enterText(amount, '12');
      await tester.pumpAndSettle();
      expect(error, findsNothing);
    });

    testWidgets('金額即時加千分位，游標位置正確，送出的值不含逗號', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      EditableTextState state() => tester.state<EditableTextState>(
        find.descendant(of: amount, matching: find.byType(EditableText)),
      );

      await tester.enterText(amount, '2400');
      await tester.pump();
      expect(state().textEditingValue.text, '2,400');

      await tester.enterText(amount, '1234567.5');
      await tester.pump();
      expect(state().textEditingValue.text, '1,234,567.5');

      // 在「2,400」的「2,」後面插入 1：游標要停在新插入的 1 後面。
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '2,1400',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      await tester.pump();
      expect(state().textEditingValue.text, '21,400');
      expect(state().textEditingValue.selection.baseOffset, 2);

      // 補到進位：1,2345 游標在尾端 → 12,345，游標仍在尾端。
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '1,2345',
          selection: TextSelection.collapsed(offset: 6),
        ),
      );
      await tester.pump();
      expect(state().textEditingValue.text, '12,345');
      expect(state().textEditingValue.selection.baseOffset, 6);

      // 剛打小數點：保留小數點。
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '12,345.',
          selection: TextSelection.collapsed(offset: 7),
        ),
      );
      await tester.pump();
      expect(state().textEditingValue.text, '12,345.');

      await tester.enterText(amount, '2400');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submitted.single.body['amount'], 2400);
    });

    testWidgets('幣別、付款人、分類用選單，選完列上的值更新', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      // 測試平台是 Android：金額欄聚焦時的游標把手剛好蓋在膠囊上，先收掉焦點。
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final currency = find.byKey(const ValueKey('expense-currency-button'));
      expect(
        find.descendant(of: currency, matching: find.text('¥')),
        findsOneWidget,
      );
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.text('新台幣 TWD').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: currency, matching: find.text(r'NT$')),
        findsOneWidget,
      );

      final payer = find.byKey(const ValueKey('expense-payer-button'));
      expect(
        find.descendant(of: payer, matching: find.text('阿明（你）')),
        findsOneWidget,
      );
      await tester.tap(payer);
      await tester.pumpAndSettle();
      await tester.tap(find.text('小美').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: payer, matching: find.text('小美')),
        findsOneWidget,
      );

      final category = find.byKey(const ValueKey('expense-category-button'));
      expect(
        find.descendant(of: category, matching: find.text('未分類')),
        findsOneWidget,
      );
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('餐飲').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: category, matching: find.text('餐飲')),
        findsOneWidget,
      );
    });

    testWidgets('備註聚焦且鍵盤升起時，備註欄在鍵盤上方可見', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final field = find.byKey(const ValueKey('expense-note-field'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      // 先點備註（焦點進來），鍵盤才升起，和實機順序一致。
      await tester.tap(field);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final rect = tester.getRect(field);
      expect(rect.bottom, lessThanOrEqualTo(844 - 300));
      expect(rect.top, greaterThanOrEqualTo(0));
    });

    testWidgets('存失敗時留在表單並說明，輸入還在，重試會再送一次', (tester) async {
      var calls = 0;
      when(() => repo.submit(any(), any())).thenAnswer((inv) async {
        if (calls++ == 0) {
          throw const ApiError(status: 500, code: 'SYS', message: 'x');
        }
        submitted.add(inv.positionalArguments[1] as LedgerOp);
      });
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(amount, '1200');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(find.text('沒有存到，輸入的內容還在。請稍後再試。'), findsOneWidget);
      expect(tester.widget<TextField>(amount).controller!.text, '1,200');

      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(submitted.single.body['amount'], 1200);
      expect(expenseSheet, findsNothing);
    });
  });

  group('支出明細', () {
    setUp(() {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
    });

    testWidgets('點帳本列打開明細；刪除支出要先確認，再送出帶版本的刪除', (tester) async {
      await pumpExpense(tester);
      await tester.tap(find.text('一蘭拉麵'));
      await tester.pumpAndSettle();

      expect(find.text('支出明細'), findsOneWidget);
      expect(find.text('編輯'), findsOneWidget);
      expect(find.text('餐飲 · 3/12（五）'), findsOneWidget);
      expect(find.text('小美付了'), findsOneWidget);
      expect(find.text('阿明（你）'), findsOneWidget);

      await tester.tap(find.text('刪除支出'));
      await tester.pumpAndSettle();
      expect(find.text('刪除「一蘭拉麵」？'), findsOneWidget);
      expect(find.text('這筆支出會從帳本永久刪除，結算也會跟著更新。'), findsOneWidget);
      expect(submitted, isEmpty);

      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.delete);
      expect(op.id, 'e-1');
      expect(op.expectedVersion, 1);
      expect(op.seen?['amount'], _ramen['amount']);
      expect(find.text('支出明細'), findsNothing);
    });

    testWidgets('編輯支出頂列確認是打勾圖示：讀作「儲存」、無文字、停用時語意停用（#1877）', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpExpense(tester);
      await tester.tap(find.text('一蘭拉麵'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('編輯'));
      await tester.pumpAndSettle();

      final submit = find.byKey(const ValueKey('expense-form-submit'));
      expect(find.bySemanticsLabel('儲存'), findsOneWidget);
      expect(find.text('儲存'), findsNothing, reason: '頂列確認不顯示文字');
      expect(
        find.descendant(
          of: submit,
          matching: find.byIcon(CupertinoIcons.checkmark_alt),
        ),
        findsOneWidget,
      );
      expect(tester.getSize(submit).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(submit).height, greaterThanOrEqualTo(44));
      final amount = find.byKey(const ValueKey('expense-amount-field'));
      Tristate enabled() => tester
          .getSemantics(find.bySemanticsLabel('儲存'))
          .flagsCollection
          .isEnabled;
      await tester.enterText(amount, '');
      await tester.pump();
      expect(enabled(), Tristate.isFalse);
      await tester.enterText(amount, '5000');
      await tester.pump();
      expect(enabled(), Tristate.isTrue);
      handle.dispose();
    });

    testWidgets('明細的「複製一筆」以這筆為底新增', (tester) async {
      await pumpExpense(
        tester,
        initialLocation: '/expense/okinawa/expenses/e-1',
      );
      final copy = find.byKey(const ValueKey('expense-detail-copy'));
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(expenseSheet, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.put);
      expect(op.id, isNot('e-1'));
      expect(op.body['title'], '一蘭拉麵');
      expect(op.body['amount'], 4800);
    });

    testWidgets('編輯只送出改到的欄位與目前版本', (tester) async {
      await pumpExpense(tester);
      await tester.tap(find.text('一蘭拉麵'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('編輯'));
      await tester.pumpAndSettle();

      expect(find.text('編輯支出'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '一蘭拉麵（宵夜）',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.patch);
      expect(op.expectedVersion, 1);
      expect(op.body, {'title': '一蘭拉麵（宵夜）'});
      expect(op.seen?['splits'], _ramen['splits']);
    });

    testWidgets('明細顯示誰記的與最後誰改的', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [
            {
              ..._ramen,
              'createdBy': 'u-a',
              'updatedBy': 'u-b',
              'createdAt': '2027-03-12 03:00:00',
              'updatedAt': '2027-03-13 04:30:00',
            },
          ],
        ),
      );
      await pumpExpense(
        tester,
        initialLocation: '/expense/okinawa/expenses/e-1',
      );

      expect(find.textContaining('阿明記錄 · '), findsOneWidget);
      expect(find.textContaining('小美最後修改 · '), findsOneWidget);
    });

    testWidgets('Bot 記的顯示 Bot 名稱；沒改過不顯示最後修改', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [
            {
              ..._ramen,
              'createdBy': 'u-a',
              'updatedBy': 'u-a',
              'createdByBot': {'name': 'Claude'},
              'createdAt': '2027-03-12 03:00:00',
              'updatedAt': '2027-03-12 03:00:00',
            },
          ],
        ),
      );
      await pumpExpense(
        tester,
        initialLocation: '/expense/okinawa/expenses/e-1',
      );

      expect(find.textContaining('Claude（Bot）記錄 · '), findsOneWidget);
      expect(find.textContaining('最後修改'), findsNothing);
    });

    testWidgets('對應不到成員的帳號顯示旅伴', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [
            {
              ..._ramen,
              'createdBy': 'u-gone',
              'createdAt': '2027-03-12 03:00:00',
              'updatedAt': '2027-03-12 03:00:00',
            },
          ],
        ),
      );
      await pumpExpense(
        tester,
        initialLocation: '/expense/okinawa/expenses/e-1',
      );

      expect(find.textContaining('旅伴記錄 · '), findsOneWidget);
    });

    testWidgets('帳本列左滑刪除', (tester) async {
      await pumpExpense(tester);
      await tester.drag(find.text('一蘭拉麵'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();

      expect(submitted.single.action, LedgerAction.delete);
    });
  });

  group('分帳成員', () {
    testWidgets('從「⋯」打開分帳成員，新增只有名字的成員', (tester) async {
      await pumpExpense(tester);
      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分帳成員'));
      await tester.pumpAndSettle();

      expect(find.text('分帳成員'), findsOneWidget);
      expect(find.text('阿明（你）'), findsOneWidget);
      expect(find.text('小美'), findsOneWidget);

      await tester.tap(find.byTooltip('新增分帳成員'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('expense-member-name-field')),
        '阿嬤',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('expense-member-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.collection, LedgerCollection.members);
      expect(op.action, LedgerAction.put);
      expect(op.body['name'], '阿嬤');
    });

    testWidgets('成員表單是 ✕ 與 ✓；改過按 ✕ 先問捨棄', (tester) async {
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      expect(find.text('1 份'), findsNWidgets(2));
      await tester.tap(find.text('小美'));
      await tester.pumpAndSettle();
      expect(find.text('編輯分帳成員'), findsOneWidget);
      expect(find.byTooltip('儲存'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('expense-member-name-field')),
        '小美美',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('捨棄變更'));
      await tester.pumpAndSettle();
      expect(find.text('編輯分帳成員'), findsNothing);
      expect(submitted, isEmpty);
    });

    testWidgets('只有名字的成員可以對應到自動帶入的帳號', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          extraMembers: const [
            {'id': 'm-c', 'name': '阿嬤', 'version': 1},
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      await tester.tap(find.text('阿嬤'));
      await tester.pumpAndSettle();

      final account = find.byKey(
        const ValueKey('expense-member-account-button'),
      );
      expect(
        find.descendant(of: account, matching: find.text('不對應')),
        findsOneWidget,
      );
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text('阿明'), findsWidgets);
      await tester.tap(find.text('小美').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-member-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.patch);
      expect(op.id, 'm-c');
      expect(op.expectedVersion, 1);
      expect(op.body, {'userId': 'u-b'});
      expect(op.seen?['id'], 'm-c');
    });

    testWidgets('已對應的成員可以取消對應；已被存著的成員對應走的帳號不能再選', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          extraMembers: const [
            {'id': 'm-c', 'name': '阿姨', 'userId': 'u-c', 'version': 2},
            {'id': 'm-d', 'name': '表哥', 'userId': 'u-d', 'version': 1},
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      await tester.tap(find.text('阿姨'));
      await tester.pumpAndSettle();

      final account = find.byKey(
        const ValueKey('expense-member-account-button'),
      );
      expect(
        find.descendant(of: account, matching: find.text('阿姨')),
        findsOneWidget,
      );
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text('表哥'), findsOneWidget);
      await tester.tap(find.text('不對應'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-member-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.id, 'm-c');
      expect(op.body, {'userId': null});
    });

    testWidgets('只出現在還款裡的成員也不能刪除，並說明可以改用取消新支出預設包含', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          extraMembers: const [
            {'id': 'm-c', 'name': '阿嬤', 'version': 1},
          ],
          repayments: const [
            {
              'id': 'r-1',
              'currency': 'JPY',
              'amount': 500,
              'fromId': 'm-a',
              'toId': 'm-c',
              'date': '2027-03-13',
              'version': 1,
            },
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      await tester.tap(find.text('阿嬤'));
      await tester.pumpAndSettle();

      final delete = tester.widget<TpFormRow>(
        find.byKey(const ValueKey('expense-member-delete')),
      );
      expect(delete.enabled, isFalse);
      expect(
        find.text('已出現在支出或還款裡的成員不能刪除。不想再分到新支出，可以改用「取消新支出預設包含」。'),
        findsOneWidget,
      );
    });

    testWidgets('刪除成員被拒絕時說明可以改用取消新支出預設包含', (tester) async {
      when(() => repo.submit(any(), any())).thenThrow(
        const ApiError(
          status: 409,
          code: 'EXPENSE_MEMBER_IN_USE',
          message: 'in use',
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      await tester.tap(find.text('小美'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-member-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除').last);
      await tester.pumpAndSettle();

      expect(
        find.text('這位成員已出現在支出或還款裡，不能刪除。不想再分到新支出，可以改用「取消新支出預設包含」。'),
        findsOneWidget,
      );
    });

    testWidgets('新增成員時沒有對應帳號', (tester) async {
      await pumpExpense(tester, initialLocation: '/expense/okinawa/members');
      await tester.tap(find.byTooltip('新增分帳成員'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('expense-member-account-button')),
        findsNothing,
      );
    });

    testWidgets('不能寫的人看不到新增', (tester) async {
      await pumpExpense(tester, initialLocation: '/expense/tokyo/members');

      expect(find.text('小美'), findsOneWidget);
      expect(find.byTooltip('新增分帳成員'), findsNothing);
    });
  });

  group('我的收支', () {
    Finder inPosition(String text) => find.descendant(
      of: find.byKey(const ValueKey('expense-hero')),
      matching: find.textContaining(text),
    );

    testWidgets('各幣別分開列出應收與應付，接著是跟你有關的轉帳', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      await pumpExpense(tester);

      expect(inPosition('應付 ¥2,400'), findsOneWidget);
      expect(inPosition('應收 NT\$300'), findsOneWidget);
      expect(inPosition('各幣別分開計算'), findsOneWidget);
      expect(find.text('跟你有關的轉帳'), findsOneWidget);
      expect(find.text('付給小美'), findsOneWidget);
      expect(find.text('小美付給你'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
        findsOneWidget,
      );
    });

    testWidgets('有結算幣別且匯率齊全時，附上合併的約略值', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen, _taxi],
          settlementCurrency: 'TWD',
          rates: const {'JPY': '0.2'},
        ),
      );
      await pumpExpense(tester);

      expect(inPosition('各幣別分開計算 · 合併約應付 NT\$180'), findsOneWidget);
    });

    testWidgets('都還清了顯示已結清，沒有轉帳', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen],
          repayments: const [
            {
              'id': 'r-1',
              'currency': 'JPY',
              'amount': 2400,
              'fromId': 'm-a',
              'toId': 'm-b',
              'date': '2027-03-13',
              'version': 1,
            },
          ],
        ),
      );
      await pumpExpense(tester);

      expect(inPosition('已結清'), findsOneWidget);
      expect(find.text('目前沒有需要的轉帳'), findsOneWidget);
    });

    testWidgets('從建議轉帳記還款：全部帶入，加入後送出依 id 新增的還款', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);

      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();
      expect(repaymentSheet, findsOneWidget);
      expect(find.text('已依結算建議帶入，可以修改。'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('repayment-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.collection, LedgerCollection.repayments);
      expect(op.action, LedgerAction.put);
      expect(op.body['fromId'], 'm-a');
      expect(op.body['toId'], 'm-b');
      expect(op.body['amount'], 2400);
      expect(op.body['currency'], 'JPY');
      expect(repaymentSheet, findsNothing);
    });

    testWidgets('改用別的幣別還時提示不會沖抵原幣別的債', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('repayment-currency-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新台幣 TWD').last);
      await tester.pumpAndSettle();

      expect(find.text('用新台幣還，不會沖抵日圓的債；合併結算時才會互抵。'), findsOneWidget);
    });

    testWidgets('付錢和收錢選到同一位時在人的下方說明，不能加入', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('repayment-to-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('阿明（你）').last);
      await tester.pumpAndSettle();

      expect(find.text('付錢和收錢的人不能是同一位'), findsOneWidget);
      expect(find.text('已依結算建議帶入，可以修改。'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('repayment-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);
    });

    testWidgets('還款的日期在欄位下方展開，改過再按 ✕ 先問捨棄', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();
      final date = find.byKey(const ValueKey('repayment-date-button'));
      await tester.tap(date);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(CalendarDatePicker)).top,
        greaterThanOrEqualTo(tester.getRect(date).bottom),
      );

      await tester.enterText(
        find.byKey(const ValueKey('repayment-amount-field')),
        '100.5',
      );
      await tester.pumpAndSettle();
      expect(find.text('日圓不能有小數'), findsOneWidget);
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('捨棄變更'));
      await tester.pumpAndSettle();
      expect(repaymentSheet, findsNothing);
    });

    testWidgets('viewer 看這趟總花費與全部建議轉帳，沒有記還款', (tester) async {
      ledgers['tokyo'] = () => Stream.value(
        ledgerOf(
          tripId: 'tokyo',
          canWrite: false,
          myMemberId: null,
          expenses: [_ramen],
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

      expect(find.text('總支出 ¥4,800'), findsOneWidget);
      expect(find.text('建議轉帳'), findsOneWidget);
      expect(find.text('阿明 → 小美'), findsOneWidget);
      expect(find.text('記還款'), findsNothing);
    });

    testWidgets('「⋯」：成員有記一筆還款與結算，viewer 只有結算', (tester) async {
      await pumpExpense(tester);
      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();
      expect(find.text('記一筆還款'), findsOneWidget);
      expect(find.byKey(const ValueKey('expense-menu-settle')), findsOneWidget);

      await tester.tap(find.text('記一筆還款'));
      await tester.pumpAndSettle();
      expect(repaymentSheet, findsOneWidget);
      expect(find.text('各幣別分開結算，還款只會沖抵同一幣別的債。'), findsOneWidget);
    });

    testWidgets('viewer 的「⋯」沒有記一筆還款', (tester) async {
      await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');
      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('expense-menu-settle')), findsOneWidget);
      expect(find.text('記一筆還款'), findsNothing);
    });
  });

  group('結算', () {
    const settleAt = '/expense/okinawa/settlement';

    testWidgets('從「⋯」打開結算', (tester) async {
      await pumpExpense(tester);
      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-menu-settle')));
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseSettlementScreen), findsOneWidget);
    });

    testWidgets('分開：每個幣別一張卡片，列出每人已付、應付與淨額，下方是建議轉帳', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      await pumpExpense(tester, initialLocation: settleAt);

      final jpy = find.byKey(const ValueKey('settle-card-JPY'));
      expect(jpy, findsOneWidget);
      expect(find.byKey(const ValueKey('settle-card-TWD')), findsOneWidget);
      expect(
        find.descendant(of: jpy, matching: find.text('已付 4,800 · 應付 2,400')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: jpy, matching: find.text('應收 2,400')),
        findsOneWidget,
      );
      expect(find.text('各幣別分開計算，不同幣別不會互抵。'), findsOneWidget);
      expect(find.text('2 筆支出 · 0 筆還款'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('settle-transfers')),
          matching: find.text('阿明（你） → 小美'),
        ),
        findsOneWidget,
      );

      final repay = find.byKey(
        const ValueKey('expense-transfer-repay-JPY-m-a-m-b'),
      );
      await tester.ensureVisible(repay);
      await tester.pumpAndSettle();
      await tester.tap(repay);
      await tester.pumpAndSettle();
      expect(repaymentSheet, findsOneWidget);
    });

    testWidgets('只有一種幣別：標題「每個人」，沒參與的人也列出，附註單位', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen],
          extraMembers: const [
            {'id': 'm-c', 'name': '大雄', 'version': 1},
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: settleAt);

      expect(find.text('每個人'), findsOneWidget);
      expect(find.text('大雄'), findsOneWidget);
      expect(find.text('沒有參與支出'), findsOneWidget);
      expect(find.text('單位是日圓。各幣別分開計算，不同幣別不會互抵。'), findsOneWidget);
    });

    testWidgets('點還款紀錄修正：帶入原本內容，只送出改到的欄位與目前版本', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen],
          repayments: const [
            {
              'id': 'r-1',
              'currency': 'JPY',
              'amount': 1000,
              'fromId': 'm-a',
              'toId': 'm-b',
              'date': '2027-03-13',
              'version': 3,
            },
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: settleAt);
      final row = find.byKey(const ValueKey('settle-repayment-r-1'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('修正還款'), findsOneWidget);
      expect(find.text('修正後，結算會重新計算。'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('repayment-amount-field')),
        '1200',
      );
      await tester.pump();
      expect(find.text('1,200'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('repayment-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.collection, LedgerCollection.repayments);
      expect(op.action, LedgerAction.patch);
      expect(op.id, 'r-1');
      expect(op.expectedVersion, 3);
      expect(op.body, {'amount': 1200});
      expect(op.seen?['fromId'], 'm-a');
    });

    testWidgets('全部還清時顯示已結清與還款紀錄，不列每個人', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen],
          repayments: const [
            {
              'id': 'r-1',
              'currency': 'JPY',
              'amount': 2400,
              'fromId': 'm-a',
              'toId': 'm-b',
              'date': '2027-03-13',
              'note': '拉麵錢',
              'version': 1,
            },
          ],
        ),
      );
      await pumpExpense(tester, initialLocation: settleAt);

      expect(find.text('已結清'), findsOneWidget);
      expect(find.text('分開'), findsNothing);
      expect(find.text('每個人'), findsNothing);
      expect(find.text('之後補記支出，結算會再出現。'), findsOneWidget);
      expect(find.text('還款紀錄'), findsOneWidget);
      expect(find.text('3/13（六） · 拉麵錢'), findsOneWidget);
    });

    testWidgets('合併：缺匯率時說明缺哪個幣別，可寫的人按「填匯率」儲存到分帳設定', (tester) async {
      Map<String, Object?>? patch;
      when(() => repo.updateSettings(any(), any())).thenAnswer((inv) async {
        patch = inv.positionalArguments[1] as Map<String, Object?>;
        return ledgerOf().settings;
      });
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(expenses: [_ramen, _taxi], settlementCurrency: 'TWD'),
      );
      await pumpExpense(tester, initialLocation: settleAt);

      expect(find.text('還缺日圓的匯率，補上後才能合併結算。'), findsOneWidget);
      await tester.tap(find.text('填匯率'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0.2',
      );
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();

      expect(patch, {
        'expectedVersion': 1,
        'settlementCurrency': 'TWD',
        'rates': {'JPY': '0.2'},
      });
      expect(find.text('幣別與匯率'), findsOneWidget, reason: '存好後關閉視窗');
    });

    testWidgets('匯率格式不對時說明並停用儲存', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester, initialLocation: settleAt);
      final open = find.byKey(const ValueKey('settle-open-currencies'));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0',
      );
      await tester.pumpAndSettle();
      expect(find.text('匯率要是大於 0 的數字，最多 8 位小數'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();
      verifyNever(() => repo.updateSettings(any(), any()));
    });

    testWidgets('旅行幣別還沒確認時，「幣別與匯率」導向行程的幣別設定', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen], settingsVersion: 0));
      await pumpExpense(tester, initialLocation: settleAt);
      await tester.tap(find.text('合併'));
      await tester.pumpAndSettle();
      expect(find.text('先確認旅行幣別，才能合併結算。'), findsOneWidget);
      await tester.tap(find.text('確認幣別'));
      await tester.pumpAndSettle();
      expect(find.text('edit-trip:okinawa'), findsOneWidget);
    });

    testWidgets('合併：匯率齊全時合併成結算幣別一份，附建議轉帳', (tester) async {
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(
          expenses: [_ramen, _taxi],
          settlementCurrency: 'TWD',
          rates: const {'JPY': '0.2'},
        ),
      );
      await pumpExpense(tester, initialLocation: settleAt);

      final card = find.byKey(const ValueKey('settle-card-combined'));
      expect(
        find.descendant(of: card, matching: find.text('應付 180')),
        findsOneWidget,
      );
      expect(find.text('合併成新台幣。'), findsOneWidget);
      final transfers = find.byKey(const ValueKey('settle-transfers'));
      expect(
        find.descendant(of: transfers, matching: find.text('阿明（你） → 小美')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: transfers, matching: find.text('NT\$180')),
        findsOneWidget,
      );
    });

    testWidgets('viewer 只看結算：沒有記還款也不能改匯率', (tester) async {
      ledgers['tokyo'] = () => Stream.value(
        ledgerOf(
          tripId: 'tokyo',
          canWrite: false,
          myMemberId: null,
          expenses: [_ramen],
          settlementCurrency: 'TWD',
        ),
      );
      await pumpExpense(tester, initialLocation: '/expense/tokyo/settlement');
      expect(find.text('還缺日圓的匯率，補上後才能合併結算。'), findsOneWidget);
      await tester.tap(find.text('分開'));
      await tester.pumpAndSettle();

      expect(find.text('阿明 → 小美'), findsWidgets);
      expect(find.text('記還款'), findsNothing);
      final open = find.byKey(const ValueKey('settle-open-currencies'));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byTooltip('關閉'), findsOneWidget);
      expect(find.byKey(const ValueKey('settle-rates-save')), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });
  });

  group('幣別清單讀不到', () {
    final loadError = find.byKey(const ValueKey('currency-options-error'));
    final loading = find.byKey(const ValueKey('currency-options-loading'));

    void failCurrenciesOnce() {
      var calls = 0;
      when(repo.fetchCurrencies).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return const [CurrencyOption(code: 'JPY', name: '日圓', decimals: 0)];
      });
    }

    Future<void> retry(WidgetTester tester) async {
      await tester.tap(
        find.descendant(of: loadError, matching: find.text('重試')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('記支出：載入中顯示骨架，幣別先以代碼顯示', (tester) async {
      final pending = Completer<List<CurrencyOption>>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete(const []);
      });
      when(repo.fetchCurrencies).thenAnswer((_) => pending.future);
      await pumpExpense(tester);
      await tester.tap(addButton);
      await tester.pumpAndSettle();

      expect(loading, findsOneWidget);
      expect(find.byTooltip('幣別，JPY'), findsOneWidget);

      pending.complete(const [
        CurrencyOption(code: 'JPY', name: '日圓', decimals: 0),
      ]);
      await tester.pumpAndSettle();
      expect(loading, findsNothing);
      expect(find.byTooltip('幣別，日圓 JPY'), findsOneWidget);
    });

    testWidgets('記支出：載入失敗顯示錯誤，重試後重新讀取', (tester) async {
      failCurrenciesOnce();
      await pumpExpense(tester);
      await tester.tap(addButton);
      await tester.pumpAndSettle();

      expect(loadError, findsOneWidget);
      await retry(tester);

      expect(loadError, findsNothing);
      verify(repo.fetchCurrencies).called(2);
    });

    testWidgets('記還款：載入失敗顯示錯誤，重試後重新讀取', (tester) async {
      failCurrenciesOnce();
      await pumpExpense(tester);
      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('記一筆還款'));
      await tester.pumpAndSettle();

      expect(loadError, findsOneWidget);
      await retry(tester);

      expect(loadError, findsNothing);
      verify(repo.fetchCurrencies).called(2);
    });

    testWidgets('結算：載入失敗顯示錯誤，重試後重新讀取', (tester) async {
      failCurrenciesOnce();
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester, initialLocation: '/expense/okinawa/settlement');

      expect(find.byKey(const ValueKey('settle-card-JPY')), findsOneWidget);
      expect(loadError, findsOneWidget);
      await retry(tester);

      expect(loadError, findsNothing);
      verify(repo.fetchCurrencies).called(2);
    });
  });

  group('寫入失敗可以重試', () {
    const serverDown = ApiError(
      status: 500,
      code: 'SYS_INTERNAL',
      message: 'internal',
    );
    final banner = find.byKey(const ValueKey('app-error-banner'));
    final bannerRetry = find.descendant(of: banner, matching: find.text('重試'));

    void failSubmitOnce(Object error) {
      var calls = 0;
      when(() => repo.submit(any(), any())).thenAnswer((inv) async {
        calls++;
        if (calls == 1) throw error;
        submitted.add(inv.positionalArguments[1] as LedgerOp);
      });
    }

    testWidgets('結算存匯率失敗：重試再存一次', (tester) async {
      var calls = 0;
      when(() => repo.updateSettings(any(), any())).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw serverDown;
        return ledgerOf().settings;
      });
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(expenses: [_ramen, _taxi], settlementCurrency: 'TWD'),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/settlement');
      await tester.tap(find.text('填匯率'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0.2',
      );
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();

      expect(find.text('沒有存到，輸入的內容還在。請連線後再試。'), findsOneWidget);
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.byKey(const ValueKey('settle-rate-JPY')), findsNothing);
    });

    testWidgets('結算存匯率遇到版本衝突不給重試', (tester) async {
      when(() => repo.updateSettings(any(), any())).thenThrow(
        const ApiError(status: 409, code: 'STALE_ENTRY', message: 'stale'),
      );
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(expenses: [_ramen, _taxi], settlementCurrency: 'TWD'),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/settlement');
      await tester.tap(find.text('填匯率'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0.2',
      );
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();

      expect(find.text('沒有存到，輸入的內容還在。分帳設定已被其他人修改，請重新整理後再試。'), findsOneWidget);
      expect(find.text('重試'), findsNothing);
    });

    testWidgets('權限不足等伺服器拒絕的錯誤不給重試', (tester) async {
      failSubmitOnce(
        const ApiError(status: 403, code: 'PERM_DENIED', message: 'denied'),
      );
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      await tester.drag(find.text('一蘭拉麵'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();

      expect(find.text('你沒有記帳的權限。'), findsOneWidget);
      expect(bannerRetry, findsNothing);
    });

    testWidgets('刪除支出失敗：重試直接再刪一次', (tester) async {
      failSubmitOnce(serverDown);
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      await tester.drag(find.text('一蘭拉麵'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();

      await tester.tap(bannerRetry);
      await tester.pumpAndSettle();

      expect(submitted.single.action, LedgerAction.delete);
      expect(submitted.single.id, 'e-1');
    });
  });

  group('別處（Bot、網頁、其他成員）改的資料', () {
    testWidgets('App 回到前景時重新讀取帳本，不用重開 App', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);
      expect(find.text('一蘭拉麵'), findsOneWidget);
      expect(find.text('計程車'), findsNothing);

      // Bot 透過 MCP 新增了一筆
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('計程車'), findsOneWidget);
    });
  });
}
