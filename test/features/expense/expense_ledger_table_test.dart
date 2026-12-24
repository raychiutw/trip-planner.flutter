import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/app/right_pane.dart';
import 'package:tripline/features/expense/expense_screen.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../helpers/fake_oauth.dart';

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

Map<String, dynamic> _expense(
  String id, {
  String currency = 'TWD',
  int amount = 4800,
  String payerId = 'm-a',
  List<String> among = const ['m-a', 'm-b'],
  String? title = '海鮮丼',
  String? date = '2027-07-02',
  String? category = 'food',
}) => {
  'id': id,
  'currency': currency,
  'amount': amount,
  'payerId': payerId,
  'splitMethod': 'equal',
  'splits': [
    for (final m in among) {'memberId': m},
  ],
  'title': title,
  'date': date,
  'category': category,
  'version': 1,
};

ExpenseLedger _ledger(
  List<Map<String, dynamic>> expenses, {
  bool canWrite = true,
  String? me = 'm-a',
}) => ExpenseLedger.fromJson({
  'tripId': 'okinawa',
  'settings': {
    'tripId': 'okinawa',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY'],
    'version': 1,
  },
  'members': [
    {'id': 'm-a', 'name': 'Ray', 'userId': 'u-a', 'version': 0},
    {'id': 'm-b', 'name': '小美', 'userId': 'u-b', 'version': 0},
    {'id': 'm-c', 'name': '大雄', 'userId': 'u-c', 'version': 0},
  ],
  'expenses': expenses,
  'repayments': const <Map<String, dynamic>>[],
  'myMemberId': me,
  'canWrite': canWrite,
});

final _two = [
  _expense('e-1', among: const ['m-a', 'm-b', 'm-c']),
  _expense(
    'e-2',
    title: '租車',
    amount: 9600,
    payerId: 'm-b',
    date: '2027-07-03',
    category: 'transport',
  ),
];

void main() {
  late CacheStore store;
  late List<LedgerOp> submitted;

  setUpAll(() async {
    registerFallbackValue(
      const LedgerOp.delete(LedgerCollection.expenses, 'x', 0),
    );
    for (final family in ['Roboto', 'FlutterTest']) {
      final loader = FontLoader(family);
      for (final weight in ['Regular', 'Bold']) {
        final file = File(
          'test/fixtures/fonts/noto-sans-tc/NotoSansTC-$weight.ttf',
        );
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });

  setUp(() {
    store = InMemoryCacheStore();
    submitted = [];
  });

  Future<void> pump(
    WidgetTester tester,
    ExpenseLedger ledger, {
    double width = 834,
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = _MockExpenseRepo();
    when(() => repo.watchLedger(any())).thenAnswer((_) => Stream.value(ledger));
    when(() => repo.submit(any(), any())).thenAnswer((call) async {
      submitted.add(call.positionalArguments[1] as LedgerOp);
    });
    when(repo.fetchCurrencies).thenAnswer(
      (_) async => const [
        CurrencyOption(code: 'JPY', name: '日圓', decimals: 0),
        CurrencyOption(code: 'TWD', name: '新台幣', decimals: 0),
      ],
    );
    final outer = AppRightPaneController();
    addTearDown(outer.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          unstubbedApiClientOverride,
          cacheStoreProvider.overrideWithValue(store),
          expenseRepositoryProvider.overrideWithValue(repo),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const [
              TripSummary(tripId: 'okinawa', name: '沖繩', title: '沖繩五日'),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: AppRightPaneScope(
            controller: outer,
            layout: AppPaneLayout.forWidth(width),
            child: const ExpenseScreen(initialTripId: 'okinawa'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final table = find.byKey(const ValueKey('expense-table-header'));
  Finder row(String id) => find.byKey(ValueKey('expense-row-$id'));
  Finder cell(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  Finder header(String text) => find.descendant(
    of: find.byKey(const ValueKey('expense-table-header')),
    matching: find.text(text),
  );
  final pane = find.byKey(const ValueKey('app-right-pane'));

  testWidgets('六欄依序是日期、名稱、付款人、分攤、金額、你的份，數字靠右等寬', (tester) async {
    await pump(tester, _ledger(_two));

    expect(find.text('帳本'), findsOneWidget);
    final lefts = [
      for (final label in ['日期', '名稱', '付款人', '分攤'])
        tester.getRect(header(label)).left,
    ];
    expect(lefts, [...lefts]..sort());
    expect(
      tester.getRect(header('金額')).left,
      greaterThan(tester.getRect(header('分攤')).right),
    );
    for (final (label, texts) in [
      ('日期', ['7/2（五）', '7/3（六）']),
      ('名稱', ['海鮮丼', '租車']),
      ('付款人', ['Ray（你）', '小美']),
      ('分攤', ['3 人均分', '2 人均分']),
    ]) {
      final left = tester.getRect(header(label)).left;
      expect(tester.getRect(cell('e-1', texts[0])).left, closeTo(left, 0.1));
      expect(tester.getRect(cell('e-2', texts[1])).left, closeTo(left, 0.1));
    }
    for (final (label, texts) in [
      ('金額', [r'NT$4,800', r'NT$9,600']),
      ('你的份', [r'NT$1,600', r'NT$4,800']),
    ]) {
      final right = tester.getRect(header(label)).right;
      for (final (id, text) in [('e-1', texts[0]), ('e-2', texts[1])]) {
        expect(tester.getRect(cell(id, text)).right, closeTo(right, 0.1));
        expect(
          tester
              .renderObject<RenderParagraph>(cell(id, text))
              .text
              .style
              ?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
      }
    }
    expect(cell('e-1', '餐飲'), findsOneWidget);
    expect(
      tester.getRect(row('e-2')).top,
      lessThan(tester.getRect(row('e-1')).top),
    );
  });

  testWidgets('點一列在右欄開明細並標成選取；變窄先收起日期與分攤，不左右捲動', (tester) async {
    await pump(tester, _ledger(_two));
    await tester.tap(row('e-1'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: pane,
        matching: find.byKey(const ValueKey('expense-detail-content')),
      ),
      findsOneWidget,
    );
    expect(table, findsOneWidget);
    expect(header('日期'), findsNothing);
    expect(header('分攤'), findsNothing);
    for (final label in ['名稱', '付款人', '金額', '你的份']) {
      expect(header(label), findsOneWidget);
    }
    expect(
      tester.getRect(table).right,
      lessThanOrEqualTo(tester.getRect(pane).left),
    );
    expect(tester.getSemantics(row('e-1')), isSemantics(isSelected: true));
    expect(tester.getSemantics(row('e-2')), isSemantics(isSelected: false));
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
    await tester.pumpAndSettle();
    expect(header('日期'), findsOneWidget);
    expect(tester.getSemantics(row('e-1')), isSemantics(isSelected: false));
  });

  testWidgets('iPad mini 直向開著右欄仍是表格', (tester) async {
    await pump(tester, _ledger(_two), width: 744);
    expect(table, findsOneWidget);
    await tester.tap(row('e-1'));
    await tester.pumpAndSettle();

    expect(pane, findsOneWidget);
    expect(table, findsOneWidget);
    expect(header('日期'), findsNothing);
  });

  testWidgets('手機維持依日期分組的清單', (tester) async {
    await pump(tester, _ledger(_two), width: 390);

    expect(table, findsNothing);
    expect(find.text('7/2（五）'), findsOneWidget);
    expect(find.text('你借出 NT\$3,200'), findsOneWidget);
  });

  testWidgets('讀屏每列念成一句完整內容，收起欄位也不少', (tester) async {
    final semantics = tester.ensureSemantics();
    await store.appendMutation(
      const QueuedMutation(
        id: 'q-1',
        method: 'PATCH',
        path: '/trips/okinawa/expenses/e-1',
        cacheKey: 'GET /trips/okinawa/ledger',
        type: 'expense.patch',
        args: {'id': 'e-1'},
        createdAt: '2027-07-02T00:00:00Z',
      ),
    );
    await pump(tester, _ledger(_two));
    const sentence = r'7/2（五），海鮮丼，餐飲，Ray（你）付 NT$4,800，3 人均分，你的份 NT$1,600，尚未同步';
    Matcher full({required bool selected}) => isSemantics(
      label: sentence,
      isButton: true,
      isSelected: selected,
      hasTapAction: true,
      hasLongPressAction: true,
    );
    expect(tester.getSemantics(row('e-1')), full(selected: false));
    expect(cell('e-1', '尚未同步'), findsOneWidget);

    await tester.tap(row('e-1'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(row('e-1')), full(selected: true));
    semantics.dispose();
  });

  testWidgets('有待處理衝突的那筆標示「同步衝突」', (tester) async {
    await store.appendConflict(
      const ConflictRecord(
        id: 'x-1',
        type: 'expense.patch',
        path: '/trips/okinawa/expenses/e-2',
        body: {'amount': 5200},
        args: {'id': 'e-2'},
        cacheKey: 'GET /trips/okinawa/ledger',
        ours: {'amount': 5200},
        theirs: {'amount': 9600},
        newVersion: 2,
        conflictFields: ['amount'],
        createdAt: '2027-07-02T00:00:00Z',
      ),
    );
    await pump(tester, _ledger(_two));

    expect(cell('e-2', '同步衝突'), findsOneWidget);
    expect(cell('e-1', '同步衝突'), findsNothing);
    expect(tester.getSemantics(row('e-2')).label, endsWith('，同步衝突'));
  });

  testWidgets('不同幣別各寫各的，沒有加總；沒有分到的寫「—」，沒有日期與名稱也說明', (tester) async {
    await pump(
      tester,
      _ledger([
        _expense('e-1', currency: 'JPY', amount: 3000),
        _expense(
          'e-2',
          title: null,
          date: null,
          category: null,
          among: const ['m-b', 'm-c'],
        ),
      ]),
    );

    expect(cell('e-1', '¥3,000'), findsOneWidget);
    expect(cell('e-1', '¥1,500'), findsOneWidget);
    expect(cell('e-2', r'NT$4,800'), findsOneWidget);
    expect(cell('e-2', '—'), findsOneWidget);
    expect(cell('e-2', '未命名支出'), findsOneWidget);
    expect(cell('e-2', '沒有日期'), findsOneWidget);
    expect(
      tester.getSemantics(row('e-2')).label,
      r'沒有日期，未命名支出，Ray（你）付 NT$4,800，2 人均分，你沒有分攤',
    );
    expect(
      find.descendant(of: table, matching: find.textContaining('7,800')),
      findsNothing,
    );
  });

  testWidgets('字級越大越早收欄；連四欄都放不下就改成清單，字不裁切', (tester) async {
    final long = _ledger([
      _expense('e-1', amount: 48000000, title: '首里城公園旁邊的海鮮丼專門店'),
      _expense('e-2', payerId: 'm-b'),
    ]);
    for (final width in [834.0, 1194.0]) {
      for (final scale in [1.0, 1.35, 2.0, 3.2]) {
        await pump(tester, long, width: width, scale: scale);
        for (final open in [false, true]) {
          if (open) {
            await tester.ensureVisible(row('e-1'));
            await tester.pumpAndSettle();
            await tester.tap(row('e-1'));
            await tester.pumpAndSettle();
          }
          final reason = '寬 $width 字級 $scale 右欄 $open';
          expect(tester.takeException(), isNull, reason: reason);
          final bounds = tester.getRect(
            find.byKey(const ValueKey('expense-content')),
          );
          for (final element
              in find
                  .descendant(of: row('e-1'), matching: find.byType(RichText))
                  .evaluate()) {
            final box = element.renderObject! as RenderParagraph;
            final rect = box.localToGlobal(Offset.zero) & box.size;
            expect(box.didExceedMaxLines, isFalse, reason: reason);
            expect(rect.left, greaterThanOrEqualTo(bounds.left - 0.1));
            expect(
              rect.right,
              lessThanOrEqualTo(bounds.right + 0.1),
              reason: '$reason ${box.text.toPlainText()}',
            );
          }
          final amount = tester.renderObject<RenderParagraph>(
            cell('e-1', r'NT$48,000,000'),
          );
          expect(
            {
              for (final box in amount.getBoxesForSelection(
                const TextSelection(baseOffset: 0, extentOffset: 13),
              ))
                box.top,
            },
            hasLength(1),
            reason: '$reason 金額斷行',
          );
          if (open) {
            await tester.tap(
              find.byKey(const ValueKey('app-large-sheet-close')),
            );
            await tester.pumpAndSettle();
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    await pump(tester, long, scale: 3.2);
    expect(table, findsNothing);
    expect(row('e-1'), findsOneWidget);
  });

  testWidgets('長按出選單，左滑刪除要先確認；不能寫的人都沒有', (tester) async {
    await pump(tester, _ledger(_two));
    await tester.longPress(row('e-1'));
    await tester.pumpAndSettle();
    for (final label in ['編輯', '複製一筆', '刪除']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    await tester.drag(row('e-1'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(submitted, isEmpty);
    await tester.tap(find.text('刪除支出'));
    await tester.pumpAndSettle();
    expect(submitted.single.id, 'e-1');

    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, _ledger(_two, canWrite: false));
    await tester.longPress(row('e-1'));
    await tester.pumpAndSettle();
    expect(find.text('複製一筆'), findsNothing);
  });
}
