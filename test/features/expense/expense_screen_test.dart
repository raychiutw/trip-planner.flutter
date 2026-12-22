import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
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
import 'package:tripline/ui/tp_app_bar.dart' show TpSheetHeader;
import 'package:tripline/ui/tp_settings_group.dart';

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

TextButton _submitButton(WidgetTester tester) => tester.widget<TextButton>(
  find.descendant(
    of: find.byKey(const ValueKey('expense-form-submit')),
    matching: find.byType(TextButton),
  ),
);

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
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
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

  testWidgets('成員看到我付了與還沒有支出的說明', (tester) async {
    await pumpExpense(tester);

    expect(
      find.byKey(const ValueKey('tp-brand-hero-stat-我付了')),
      findsOneWidget,
    );
    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('記下第一筆支出後，這裡會顯示你目前應收或應付的金額。'), findsOneWidget);
    expect(addButton, findsOneWidget);
  });

  testWidgets('不能寫的人看到唯讀說明，沒有我付了也沒有「＋」', (tester) async {
    await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('你可以查看這趟的花費與建議轉帳，但不能記帳。'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-brand-hero-stat-我付了')), findsNothing);
    expect(addButton, findsNothing);
  });

  testWidgets('寫入權限看帳本不看行程角色：owner 但帳本說不能寫就沒有「＋」', (tester) async {
    ledgers['okinawa'] = () => Stream.value(ledgerOf(canWrite: false));
    await pumpExpense(tester);

    expect(addButton, findsNothing);
    expect(find.byKey(const ValueKey('tp-brand-hero-stat-我付了')), findsNothing);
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

    expect(
      find.byKey(const ValueKey('tp-brand-hero-stat-我付了')),
      findsOneWidget,
    );
  });

  testWidgets('幣別還沒確認時，提示先確認並導向行程的幣別設定', (tester) async {
    ledgers['okinawa'] = () => Stream.value(ledgerOf(settingsVersion: 0));
    await pumpExpense(tester);

    expect(find.text('先確認這趟的旅行幣別'), findsOneWidget);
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

    testWidgets('還沒有支出時 hero 說還沒有要結算的帳', (tester) async {
      await pumpExpense(tester);

      expect(inHero('還沒有要結算的帳'), findsOneWidget);
      expect(find.bySemanticsLabel('我付了 ¥0'), findsOneWidget);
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
      expect(inHero('2 人 · 1 筆'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tp-brand-hero-stat-我付了')),
        findsNothing,
      );
    });

    testWidgets('右上「＋」是實心柔褐圓鈕、排在「更多」之後，是畫面唯一的實心柔褐', (tester) async {
      ledgers['okinawa'] = () =>
          Stream.value(ledgerOf(expenses: [_ramen, _taxi]));
      await pumpExpense(tester);

      final tint = AppTheme.light().colorScheme.tintFill;
      final solids = visibleSolidFills(tester, tint);
      expect(solids, hasLength(1));
      expect(
        find.descendant(
          of: addButton,
          matching: find.byElementPredicate((e) => e == solids.single),
        ),
        findsOneWidget,
      );
      expect(
        tester.getCenter(addButton).dx,
        greaterThan(
          tester.getCenter(find.byKey(const ValueKey('expense-more'))).dx,
        ),
      );
      expect(find.bySemanticsLabel('新增支出'), findsOneWidget);
    });
  });

  group('記支出', () {
    Future<void> openForm(WidgetTester tester) async {
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      expect(find.text('新增支出'), findsOneWidget);
    }

    testWidgets('輸入金額與名稱後加入：送出依 id 新增的操作，再重新讀取帳本', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1200',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '章魚燒',
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('expense-split-row')),
          matching: find.text('2 人均分'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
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
      expect(find.text('新增支出'), findsNothing);
      verify(() => repo.watchLedger('okinawa')).called(2);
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
        find.descendant(of: date, matching: find.text('2099年3月12日')),
        findsOneWidget,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('expense-row-more-e-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('複製一筆'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: date, matching: find.text('2099年3月12日')),
        findsOneWidget,
      );
    });

    testWidgets('沒填金額不能加入', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      expect(submitted, isEmpty);
      expect(find.text('新增支出'), findsOneWidget);
    });

    testWidgets('改過再取消會先確認捨棄', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '300',
      );
      await tester.pump();

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(find.text('捨棄未儲存的變更？'), findsOneWidget);
    });

    testWidgets('分攤選「金額」加總不符時紅字顯示還差多少，不能加入', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1000',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '章魚燒',
      );
      await tester.tap(find.byKey(const ValueKey('expense-split-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('金額').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('expense-split-value-m-a')),
        '600',
      );
      await tester.pump();

      final hint = tester.widget<Text>(find.text('還差 ¥400 未分配'));
      expect(
        hint.style?.color,
        Theme.of(tester.element(find.text('還差 ¥400 未分配'))).colorScheme.error,
      );
      expect(find.text('分攤'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('expense-split-back')));
      await tester.pumpAndSettle();
      expect(_submitButton(tester).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);
    });

    testWidgets('開啟時金額自動聚焦並顯示「輸入金額」，不顯示 0', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      final amount = find.byKey(const ValueKey('expense-amount-field'));
      final editable = tester.state<EditableTextState>(
        find.descendant(of: amount, matching: find.byType(EditableText)),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(find.text('輸入金額'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('金額與名稱缺一就停用加入；按了加入才在名稱下方出現紅字', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final error = find.byKey(const ValueKey('expense-title-error'));

      expect(_submitButton(tester).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '午餐',
      );
      await tester.pump();
      expect(_submitButton(tester).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1200',
      );
      await tester.pump();
      expect(_submitButton(tester).onPressed, isNull);
      expect(error, findsNothing);

      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pump();
      expect(error, findsOneWidget);
      expect(find.text('請輸入名稱'), findsOneWidget);
      expect(submitted, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '午餐',
      );
      await tester.pump();
      expect(error, findsNothing);
      expect(_submitButton(tester).onPressed, isNotNull);
    });

    testWidgets('金額欄空白時，游標在「輸入金額」placeholder 之後，不畫在它中間', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final editable = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(const ValueKey('expense-amount-field')),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      final render = editable.renderEditable;
      final caret = render.localToGlobal(
        render
            .getLocalRectForCaret(editable.textEditingValue.selection.base)
            .topLeft,
      );
      final hint = tester.getRect(find.text('輸入金額'));
      expect(
        caret.dx >= hint.right - 0.5 || caret.dx <= hint.left + 0.5,
        isTrue,
        reason: '游標 x=${caret.dx} 落在 placeholder ${hint.left}–${hint.right} 之內',
      );
    });

    testWidgets('金額即時加千分位，游標位置正確，送出的值不含逗號', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      final field = find.byKey(const ValueKey('expense-amount-field'));
      EditableTextState state() => tester.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );

      await tester.enterText(field, '2400');
      await tester.pump();
      expect(state().textEditingValue.text, '2,400');

      await tester.enterText(field, '1234567.5');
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

      await tester.enterText(field, '2400');
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '拉麵',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted.single.body['amount'], 2400);
    });

    testWidgets('名稱空白時語意帶「必填」，紅字出現時用 liveRegion 播報，加入停用語意保持', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpExpense(tester);
      await openForm(tester);
      final title = find.byKey(const ValueKey('expense-title-field'));
      bool mentionsRequired(SemanticsNode n) =>
          n.label.contains('必填') || n.hint.contains('必填');
      expect(mentionsRequired(tester.getSemantics(title)), isTrue);

      await tester.enterText(title, '');
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1200',
      );
      await tester.pump();
      final submit = find.byKey(const ValueKey('expense-form-submit'));
      expect(
        tester
            .getSemantics(
              find.descendant(of: submit, matching: find.byType(TextButton)),
            )
            .flagsCollection
            .isEnabled,
        Tristate.isFalse,
      );

      await tester.tap(submit);
      await tester.pump();
      final error = tester.getSemantics(
        find.byKey(const ValueKey('expense-title-error')),
      );
      expect(error.flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });

    testWidgets('日期月曆在月曆內把行程期間的日子標粗體，選了就關閉並回傳日期', (tester) async {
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
      await tester.tap(find.byKey(const ValueKey('expense-date-button')));
      await tester.pumpAndSettle();

      FontWeight? weightOf(String iso) => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey('expense-cal-day-$iso')),
              matching: find.byType(Text),
            ),
          )
          .style
          ?.fontWeight;
      expect(find.text('2099年3月'), findsOneWidget);
      expect(weightOf('2099-03-13'), FontWeight.w700);
      expect(weightOf('2099-03-12'), FontWeight.w700);
      expect(weightOf('2099-03-15'), FontWeight.w700);
      expect(weightOf('2099-03-16'), isNot(FontWeight.w700));
      expect(weightOf('2099-03-11'), isNot(FontWeight.w700));

      // 切月份、再切回來。
      await tester.tap(find.byKey(const ValueKey('expense-cal-next')));
      await tester.pumpAndSettle();
      expect(find.text('2099年4月'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-cal-prev')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('expense-cal-day-2099-03-14')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('expense-cal-day-2099-03-14')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('expense-date-button')),
          matching: find.text('2099年3月14日'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('幣別、付款人、分類用 pull-down 選單，選完列上的值更新', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);

      // 測試平台是 Android：金額欄聚焦時的游標把手剛好蓋在膠囊上，先收掉焦點。
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final currency = find.byKey(const ValueKey('expense-currency-button'));
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.text('新台幣 TWD').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: currency, matching: find.text('新台幣 TWD')),
        findsOneWidget,
      );

      final payer = find.byKey(const ValueKey('expense-payer-button'));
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

    testWidgets('320pt 與 2 倍字級時分攤頁的返回與標題不重疊，長按返回顯示放大提示', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1000',
      );
      await tester.tap(find.byKey(const ValueKey('expense-split-row')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 568) * 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      final back = find.byKey(const ValueKey('expense-split-back'));
      final title = find.descendant(
        of: find.byType(TpSheetHeader),
        matching: find.text('分攤'),
      );
      expect(
        tester.getRect(back).right,
        lessThanOrEqualTo(tester.getRect(title).left),
      );
      expect(tester.getRect(title).right, lessThanOrEqualTo(320));
      expect(
        tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
        isFalse,
      );

      final gesture = await tester.startGesture(tester.getCenter(back));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('large-content-viewer')),
          matching: find.text('新增支出'),
        ),
        findsOneWidget,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(back, findsNothing);
    });

    testWidgets('分攤推進頁：點名字排除成員、返回後摘要更新，設定保留', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '1000',
      );
      final row = find.byKey(const ValueKey('expense-split-row'));
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expense-split-back')), findsOneWidget);

      await tester.tap(find.text('小美'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-split-back')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('expense-split-back')), findsNothing);
      expect(
        find.descendant(of: row, matching: find.text('1 人均分')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('expense-amount-field')),
            )
            .controller!
            .text,
        '1,000',
      );
    });

    testWidgets('分攤改份數：stepper 加減份數，返回後列上顯示依份數', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '900',
      );
      await tester.tap(find.byKey(const ValueKey('expense-split-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('份數'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-shares-plus-m-a')));
      await tester.pumpAndSettle();
      expect(find.text('¥600'), findsOneWidget);
      expect(find.text('¥300'), findsOneWidget);
    });

    testWidgets('備註聚焦且鍵盤升起時，備註欄在鍵盤上方可見，鍵盤上方有「完成」', (tester) async {
      await pumpExpense(tester);
      await openForm(tester);
      // 先點備註（焦點進來），鍵盤才升起，和實機順序一致。
      await tester.tap(find.byKey(const ValueKey('expense-note-field')));
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final note = tester.getRect(
        find.byKey(const ValueKey('expense-note-field')),
      );
      expect(note.bottom, lessThanOrEqualTo(844 - 300));
      expect(note.top, greaterThanOrEqualTo(0));
      final done = find.byKey(const ValueKey('expense-keyboard-done'));
      expect(done, findsOneWidget);
      expect(tester.getRect(done).bottom, lessThanOrEqualTo(844 - 300 + 0.5));
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(
        tester
            .state<EditableTextState>(
              find.descendant(
                of: find.byKey(const ValueKey('expense-note-field')),
                matching: find.byType(EditableText),
              ),
            )
            .widget
            .focusNode
            .hasFocus,
        isFalse,
      );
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
      expect(find.text('小美 付了'), findsOneWidget);

      await tester.tap(find.text('刪除支出'));
      await tester.pumpAndSettle();
      expect(find.text('刪除後，結算會重新計算。'), findsOneWidget);
      expect(submitted, isEmpty);

      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.delete);
      expect(op.id, 'e-1');
      expect(op.expectedVersion, 1);
      expect(find.text('支出明細'), findsNothing);
    });

    testWidgets('編輯支出 sheet 頂列確認是打勾圖示：讀作「完成」、無「完成」字樣、停用時語意停用（#1877）', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpExpense(tester);
      await tester.tap(find.text('一蘭拉麵'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('編輯'));
      await tester.pumpAndSettle();

      final submit = find.byKey(const ValueKey('expense-form-submit'));
      expect(find.bySemanticsLabel('完成'), findsOneWidget);
      expect(find.text('完成'), findsNothing, reason: '頂列確認不再顯示文字');
      expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
      expect(tester.getSize(submit).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(submit).height, greaterThanOrEqualTo(44));
      // 清空品名：不可送出，語意要是停用。
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '',
      );
      await tester.pump();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('完成'))
            .flagsCollection
            .isEnabled,
        Tristate.isFalse,
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        '一蘭拉麵（宵夜）',
      );
      await tester.pump();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('完成'))
            .flagsCollection
            .isEnabled,
        Tristate.isTrue,
      );
      handle.dispose();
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

      await tester.tap(find.text('新增'));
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

      final delete = tester.widget<TpSettingsRow>(
        find.byKey(const ValueKey('expense-member-delete')),
      );
      expect(delete.onTap, isNull);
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
      await tester.tap(find.text('新增'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('expense-member-account-button')),
        findsNothing,
      );
    });

    testWidgets('不能寫的人看不到新增', (tester) async {
      await pumpExpense(tester, initialLocation: '/expense/tokyo/members');

      expect(find.text('小美'), findsOneWidget);
      expect(find.text('新增'), findsNothing);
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
      expect(find.text('阿明（你） → 小美'), findsOneWidget);
      expect(find.text('小美 → 阿明（你）'), findsOneWidget);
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
      expect(find.text('沒有跟你有關的轉帳。'), findsOneWidget);
    });

    testWidgets('從建議轉帳記還款：全部帶入，加入後送出依 id 新增的還款', (tester) async {
      ledgers['okinawa'] = () => Stream.value(ledgerOf(expenses: [_ramen]));
      await pumpExpense(tester);

      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();
      expect(find.text('新增還款'), findsOneWidget);
      expect(find.text('已依結算建議帶入，可以改金額或幣別。'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('repayment-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.collection, LedgerCollection.repayments);
      expect(op.action, LedgerAction.put);
      expect(op.body['fromId'], 'm-a');
      expect(op.body['toId'], 'm-b');
      expect(op.body['amount'], 2400);
      expect(op.body['currency'], 'JPY');
      expect(find.text('新增還款'), findsNothing);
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

      expect(
        find.byKey(const ValueKey('repayment-cross-currency')),
        findsOneWidget,
      );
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
      expect(find.text('新增還款'), findsOneWidget);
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
        find.descendant(of: jpy, matching: find.text('已付 ¥4,800 · 應付 ¥2,400')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: jpy, matching: find.text('+¥2,400')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: jpy, matching: find.text('阿明（你） → 小美')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      await tester.pumpAndSettle();
      expect(find.text('新增還款'), findsOneWidget);
    });

    testWidgets('還清的幣別標已結清；全部還清時顯示已結清與還款紀錄', (tester) async {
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

      expect(find.byKey(const ValueKey('settle-all-settled')), findsOneWidget);
      expect(find.text('還款紀錄'), findsOneWidget);
      expect(find.text('3/13（六） · 拉麵錢'), findsOneWidget);
    });

    testWidgets('合併：缺匯率時說明缺哪個幣別，可寫的人填匯率後儲存到分帳設定', (tester) async {
      Map<String, Object?>? patch;
      when(() => repo.updateSettings(any(), any())).thenAnswer((inv) async {
        patch = inv.positionalArguments[1] as Map<String, Object?>;
        return ledgerOf().settings;
      });
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(expenses: [_ramen, _taxi], settlementCurrency: 'TWD'),
      );
      await pumpExpense(tester, initialLocation: settleAt);

      expect(find.text('還缺 日圓 JPY 的匯率，補上後才能合併結算。'), findsOneWidget);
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
        find.descendant(of: card, matching: find.text('阿明（你） → 小美')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('NT\$180')),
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
      expect(find.text('還缺 日圓 JPY 的匯率，補上後才能合併結算。'), findsOneWidget);
      await tester.tap(find.text('分開'));
      await tester.pumpAndSettle();

      expect(find.text('阿明 → 小美'), findsWidgets);
      expect(find.text('記還款'), findsNothing);
      expect(find.byKey(const ValueKey('settle-rates-save')), findsNothing);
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
      final currency = find.byKey(const ValueKey('expense-currency-button'));
      expect(
        find.descendant(of: currency, matching: find.text('JPY')),
        findsOneWidget,
      );

      pending.complete(const [
        CurrencyOption(code: 'JPY', name: '日圓', decimals: 0),
      ]);
      await tester.pumpAndSettle();
      expect(loading, findsNothing);
      expect(
        find.descendant(of: currency, matching: find.text('日圓 JPY')),
        findsOneWidget,
      );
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
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0.2',
      );
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();

      expect(bannerRetry, findsOneWidget);
      await tester.tap(bannerRetry);
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(banner, findsNothing);
    });

    testWidgets('結算存匯率遇到版本衝突不給重試', (tester) async {
      when(() => repo.updateSettings(any(), any())).thenThrow(
        const ApiError(status: 409, code: 'STALE_ENTRY', message: 'stale'),
      );
      ledgers['okinawa'] = () => Stream.value(
        ledgerOf(expenses: [_ramen, _taxi], settlementCurrency: 'TWD'),
      );
      await pumpExpense(tester, initialLocation: '/expense/okinawa/settlement');
      await tester.enterText(
        find.byKey(const ValueKey('settle-rate-JPY')),
        '0.2',
      );
      await tester.tap(find.byKey(const ValueKey('settle-rates-save')));
      await tester.pumpAndSettle();

      expect(banner, findsOneWidget);
      expect(bannerRetry, findsNothing);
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
