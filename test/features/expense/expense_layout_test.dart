import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/features/expense/expense_form_sheet.dart';
import 'package:tripline/features/expense/expense_members_screen.dart';
import 'package:tripline/features/expense/expense_screen.dart';
import 'package:tripline/features/expense/expense_settlement_screen.dart';
import 'package:tripline/features/expense/repayment_form_sheet.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_settings_group.dart';

import '../../helpers/fake_oauth.dart';

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

final _ledger = _ledgerWith(amount: 4800);

ExpenseLedger _ledgerWith({required int amount}) => ExpenseLedger.fromJson({
  'tripId': 'okinawa',
  'settings': {
    'tripId': 'okinawa',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY'],
    'settlementCurrency': 'TWD',
    'rates': {'JPY': '0.2'},
    'version': 1,
  },
  'members': [
    {'id': 'm-a', 'name': '阿明', 'userId': 'u-a', 'version': 0},
    {'id': 'm-b', 'name': '小美', 'userId': 'u-b', 'version': 0},
  ],
  'expenses': [
    {
      'id': 'e-1',
      'currency': 'JPY',
      'amount': amount,
      'payerId': 'm-b',
      'splitMethod': 'equal',
      'splits': [
        {'memberId': 'm-a'},
        {'memberId': 'm-b'},
      ],
      'title': '一蘭拉麵',
      'date': '2027-03-12',
      'version': 1,
    },
  ],
  'repayments': const <Map<String, dynamic>>[],
  'myMemberId': 'm-a',
  'canWrite': true,
});

const _normal = (Size(390, 844), 1.0);
const _largest = (Size(320, 568), 3.2);

Future<void> _pump(
  WidgetTester tester,
  (Size, double) variant,
  Widget Function(BuildContext) home, {
  ExpenseLedger? ledger,
}) async {
  final (size, scale) = variant;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = _MockExpenseRepo();
  when(
    () => repo.watchLedger(any()),
  ).thenAnswer((_) => Stream.value(ledger ?? _ledger));
  when(repo.fetchCurrencies).thenAnswer(
    (_) async => const [
      CurrencyOption(code: 'JPY', name: '日圓', decimals: 0),
      CurrencyOption(code: 'TWD', name: '新台幣', decimals: 0),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
        expenseRepositoryProvider.overrideWithValue(repo),
        myTripsProvider.overrideWith(
          (ref) => Stream.value(const [
            TripSummary(tripId: 'okinawa', name: '沖繩', title: '沖繩五日'),
          ]),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(builder: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openExpenseForm(
  WidgetTester tester,
  (Size, double) variant,
) async {
  await _pump(
    tester,
    variant,
    (context) => TextButton(
      key: const ValueKey('open'),
      onPressed: () => showExpenseFormSheet(context, ledger: _ledger),
      child: const Text('開啟'),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

final _amount = find.byKey(const ValueKey('expense-amount-field'));
final _currency = find.byKey(const ValueKey('expense-currency-button'));
Finder _cardOf(Finder child) =>
    find.ancestor(of: child, matching: find.byType(TpGroupedSurface)).first;

Future<void> _openSettlement(
  WidgetTester tester,
  (Size, double) variant, {
  required bool combined,
}) async {
  await _pump(
    tester,
    variant,
    (_) => const ExpenseSettlementScreen(tripId: 'okinawa'),
  );
  final mode = find.text(combined ? '合併' : '分開');
  await _scrollTo(tester, mode);
  await tester.tap(mode);
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

List<Rect> _dividers(WidgetTester tester, Finder within) => [
  for (final element
      in find.descendant(of: within, matching: find.byType(Divider)).evaluate())
    tester.getRect(find.byWidget(element.widget)),
];

void main() {
  group('記支出', () {
    testWidgets('320pt 與最大字級時金額、幣別與每個欄位都留在畫面內', (tester) async {
      await _openExpenseForm(tester, _largest);
      expect(tester.takeException(), isNull);
      for (final finder in [_amount, _currency]) {
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(15.9), reason: '$finder');
        expect(rect.right, lessThanOrEqualTo(304.1), reason: '$finder');
      }
      expect(
        tester.getRect(_currency).overlaps(tester.getRect(_amount)),
        isFalse,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('expense-note-field')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('320pt 與最大字級時分攤對不上的說明完整顯示並標紅', (tester) async {
      await _openExpenseForm(tester, _normal);
      await tester.enterText(_amount, '1000');
      final exact = find.text('金額');
      await tester.ensureVisible(exact);
      await tester.pumpAndSettle();
      await tester.tap(exact);
      await tester.pumpAndSettle();
      tester.view.physicalSize = _largest.$1;
      tester.platformDispatcher.textScaleFactorTestValue = _largest.$2;
      await tester.pumpAndSettle();
      final note = find.text('還差 ¥1,000 未分配');
      await _scrollTo(tester, note);
      expect(tester.getRect(note).right, lessThanOrEqualTo(304.1));
      final paragraph = tester.renderObject<RenderParagraph>(note);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.text.style?.color, AppTheme.light().colorScheme.error);
      expect(tester.takeException(), isNull);
    });

    testWidgets('一般字級時幣別在金額左邊、同一列置中，輸入時欄位不失焦', (tester) async {
      await _openExpenseForm(tester, _normal);
      final currency = tester.getRect(_currency);
      var amount = tester.getRect(_amount);
      expect(currency.right, lessThan(amount.left));
      expect(currency.center.dy, closeTo(amount.center.dy, 1));
      expect((currency.left + amount.right) / 2, closeTo(195, 1));

      final editable = find.descendant(
        of: _amount,
        matching: find.byType(EditableText),
      );
      final state = tester.state(editable);
      tester.testTextInput.enterText('123456789012');
      await tester.pumpAndSettle();
      expect(tester.state(editable), same(state));
      amount = tester.getRect(_amount);
      expect(amount.right, lessThanOrEqualTo(374.1));
      expect(tester.takeException(), isNull);
    });
  });

  for (final (name, variant) in [
    ('一般字級', _normal),
    ('320pt 與最大字級', _largest),
  ]) {
    testWidgets('$name：編輯分帳成員的「名稱」標籤完整留在卡片內', (tester) async {
      await _pump(
        tester,
        variant,
        (_) => const ExpenseMembersScreen(tripId: 'okinawa'),
      );
      await tester.tap(find.text('小美'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('expense-member-name-field'));
      final label = find.descendant(
        of: _cardOf(field),
        matching: find.text('名稱'),
      );
      expect(
        tester.getRect(label).top,
        greaterThan(tester.getRect(_cardOf(field)).top),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, variant) in [
    ('一般字級', _normal),
    ('320pt 與最大字級', _largest),
  ]) {
    testWidgets('$name：「幣別與匯率」的匯率欄完整留在卡片內', (tester) async {
      await _openSettlement(tester, variant, combined: true);
      final open = find.byKey(const ValueKey('settle-open-currencies'));
      await _scrollTo(tester, open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('settle-rate-JPY'));
      await _scrollTo(tester, field);
      final card = tester.getRect(_cardOf(field));
      for (final finder in [find.text('1 日圓 ='), field]) {
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(card.left + 15.9));
        expect(rect.right, lessThanOrEqualTo(card.right));
        expect(rect.top, greaterThan(card.top));
        expect(rect.bottom, lessThanOrEqualTo(card.bottom));
      }
      expect(tester.takeException(), isNull);
    });

    for (final (mode, combined, card) in [
      ('分開', false, 'settle-card-JPY'),
      ('合併', true, 'settle-card-combined'),
    ]) {
      testWidgets('$name：結算「$mode」的每人清單與建議轉帳各自一張卡片', (tester) async {
        await _openSettlement(tester, variant, combined: combined);
        final group = find.byKey(ValueKey(card));
        await _scrollTo(tester, group);
        expect(
          find.descendant(of: group, matching: find.byType(TpSettingsRow)),
          findsNWidgets(2),
        );
        expect(_dividers(tester, group), hasLength(1));
        final transfers = find.byKey(const ValueKey('settle-transfers'));
        final repay = find.descendant(
          of: transfers,
          matching: find.text('記還款'),
        );
        await _scrollTo(tester, repay);
        expect(repay, findsOneWidget);
        expect(_dividers(tester, transfers), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('$name：記還款的「金額」「備註」留在卡片內', (tester) async {
      await _pump(
        tester,
        variant,
        (context) => TextButton(
          key: const ValueKey('open'),
          onPressed: () => showRepaymentFormSheet(context, ledger: _ledger),
          child: const Text('開啟'),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open')));
      await tester.pumpAndSettle();
      for (final (key, text) in [
        ('repayment-amount-field', '1200'),
        ('repayment-note-field', '拉麵錢'),
      ]) {
        final field = find.byKey(ValueKey(key));
        await _scrollTo(tester, field);
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
        await _scrollTo(tester, field);
        final card = tester.getRect(_cardOf(field));
        final rect = tester.getRect(field);
        expect(rect.top, greaterThanOrEqualTo(card.top), reason: key);
        expect(rect.bottom, lessThanOrEqualTo(card.bottom), reason: key);
        expect(rect.left, greaterThanOrEqualTo(card.left), reason: key);
        expect(rect.right, lessThanOrEqualTo(card.right), reason: key);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('最大字級時「對應帳號」的標題與目前值都靠左對齊', (tester) async {
    await _pump(
      tester,
      _largest,
      (_) => const ExpenseMembersScreen(tripId: 'okinawa'),
    );
    await tester.tap(find.text('小美'));
    await tester.pumpAndSettle();
    final account = find.byKey(const ValueKey('expense-member-account-button'));
    await _scrollTo(tester, account);
    final left = tester.getRect(_cardOf(account)).left + 16;
    expect(tester.getRect(find.text('對應帳號')).left, closeTo(left, 0.1));
    expect(
      tester
          .getRect(find.descendant(of: account, matching: find.byType(Text)))
          .left,
      closeTo(left, 0.1),
    );
  });

  group('分帳主頁', () {
    Future<void> openHome(WidgetTester tester, (Size, double) variant) => _pump(
      tester,
      variant,
      (_) => const ExpenseScreen(initialTripId: 'okinawa'),
    );

    Finder inRow(String text) => find.descendant(
      of: find.byKey(const ValueKey('expense-row-e-1')),
      matching: find.text(text),
    );
    final more = find.byKey(const ValueKey('expense-row-more-e-1'));

    void expectReadable(WidgetTester tester, Finder card, List<Finder> parts) {
      final bounds = tester.getRect(card);
      final rects = [for (final part in parts) tester.getRect(part)];
      for (final (i, rect) in rects.indexed) {
        expect(rect.left, greaterThanOrEqualTo(bounds.left));
        expect(rect.right, lessThanOrEqualTo(bounds.right));
        expect(rect.top, greaterThanOrEqualTo(bounds.top));
        expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
        for (final other in rects.skip(i + 1)) {
          expect(rect.overlaps(other), isFalse, reason: '$rect 與 $other 重疊');
        }
      }
    }

    testWidgets('320pt 與最大字級時帳目列的文字各用整列寬度', (tester) async {
      await openHome(tester, _largest);
      expect(tester.takeException(), isNull);
      final texts = [
        inRow('一蘭拉麵'),
        inRow('小美付 · 2 人均分'),
        inRow('¥4,800'),
        inRow('你的份 ¥2,400'),
      ];
      final card = _cardOf(more);
      expectReadable(tester, card, [...texts, more]);
      for (final text in texts) {
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.constraints.maxWidth, closeTo(256, 0.1));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(tester.getRect(text).left, closeTo(32, 0.1));
      }
      expect(tester.getSize(more).shortestSide, greaterThanOrEqualTo(44));
    });

    testWidgets('320pt 與最大字級時「記還款」排在轉帳說明下方', (tester) async {
      await openHome(tester, _largest);
      final repay = find.byKey(
        const ValueKey('expense-transfer-repay-JPY-m-a-m-b'),
      );
      final title = find.text('付給小美');
      final amount = find.descendant(
        of: _cardOf(repay),
        matching: find.text('¥2,400'),
      );
      expectReadable(tester, _cardOf(repay), [title, amount, repay]);
      for (final text in [title, amount]) {
        expect(
          tester.renderObject<RenderParagraph>(text).constraints.maxWidth,
          closeTo(256, 0.1),
        );
      }
      expect(
        tester.getRect(repay).top,
        greaterThanOrEqualTo(tester.getRect(amount).bottom),
      );
      expect(
        tester.getRect(_cardOf(repay)).bottom - tester.getRect(repay).bottom,
        closeTo(12, 0.1),
      );
      await Scrollable.ensureVisible(tester.element(repay), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(repay);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('app-form-header')),
          matching: find.text('記還款'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('320pt 與最大字級時結算 hero 的統計格上下排', (tester) async {
      await openHome(tester, _largest);
      final paid = tester.getRect(
        find.byKey(const ValueKey('tp-brand-hero-stat-我付了')),
      );
      final share = tester.getRect(
        find.byKey(const ValueKey('tp-brand-hero-stat-我的份')),
      );
      for (final rect in [paid, share]) {
        expect(rect.left, closeTo(36, 0.1));
        expect(rect.right, closeTo(284, 0.1));
      }
      expect(share.top - paid.bottom, closeTo(8, 0.1));
    });

    testWidgets('320pt 與最大字級時金額都維持一行，縮小不低於一般字級', (tester) async {
      await openHome(tester, _largest);
      final hero = find.byKey(const ValueKey('expense-hero'));
      final card = _cardOf(
        find.byKey(const ValueKey('expense-transfer-repay-JPY-m-a-m-b')),
      );
      for (final (within, text, amount, normal) in [
        (hero, '你應付 ¥2,400', '¥2,400', 28.0),
        (hero, '¥2,400', '¥2,400', 20.0),
        (card, '¥2,400', '¥2,400', 15.0),
        (find.byType(ExpenseScreen), '¥4,800', '¥4,800', 17.0),
        (find.byType(ExpenseScreen), '你的份 ¥2,400', '¥2,400', 13.0),
      ]) {
        final finder = find.descendant(of: within, matching: find.text(text));
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        final start = text.indexOf(amount);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + amount.length),
        );
        expect(
          {for (final box in boxes) box.top},
          hasLength(1),
          reason: '$text 斷行',
        );
        expect(paragraph.text.style?.fontSize, normal, reason: text);
        final size = paragraph.textScaler.scale(normal);
        expect(size, greaterThanOrEqualTo(normal), reason: text);
        expect(size, lessThanOrEqualTo(normal * 3.2 + 0.01), reason: text);
      }
    });

    testWidgets('320pt 與最大字級時百萬金額的「你的份」也維持一行', (tester) async {
      await _pump(
        tester,
        _largest,
        (_) => const ExpenseScreen(initialTripId: 'okinawa'),
        ledger: _ledgerWith(amount: 48000000),
      );
      for (final text in ['¥48,000,000', '你的份 ¥24,000,000']) {
        final paragraph = tester.renderObject<RenderParagraph>(inRow(text));
        final start = text.indexOf('¥');
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: text.length),
        );
        expect(
          {for (final box in boxes) box.top},
          hasLength(1),
          reason: '$text 斷行',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('一般字級時帳目列、轉帳與統計格各在固定位置', (tester) async {
      await openHome(tester, _normal);
      void at(Finder finder, Rect expected) => expect(
        tester.getRect(finder),
        rectMoreOrLessEquals(expected, epsilon: 0.1),
        reason: '$finder',
      );
      at(find.text('我付了'), const Rect.fromLTRB(48, 238, 81, 251));
      at(find.text('我的份'), const Rect.fromLTRB(211, 238, 244, 251));
      at(find.text('付給小美'), const Rect.fromLTRB(136, 360, 204, 382));
      at(find.text('記還款'), const Rect.fromLTRB(299, 373, 344, 393));
      at(inRow('一蘭拉麵'), const Rect.fromLTRB(80, 476, 148, 498));
      at(inRow('小美付 · 2 人均分'), const Rect.fromLTRB(80, 498, 184, 534));
      at(inRow('¥4,800'), const Rect.fromLTRB(220, 485, 322, 507));
      at(inRow('你的份 ¥2,400'), const Rect.fromLTRB(192, 507, 322, 525));
    });
  });
}
