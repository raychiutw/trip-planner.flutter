import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_form_sheet.dart';
import 'package:tripline/features/expense/expense_members_screen.dart';
import 'package:tripline/features/expense/expense_settlement_screen.dart';
import 'package:tripline/features/expense/expense_widgets.dart'
    show ExpensePopRow;
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_settings_group.dart';

import '../../helpers/fake_oauth.dart';

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

final _ledger = ExpenseLedger.fromJson({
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
      'amount': 4800,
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
  Widget Function(BuildContext) home,
) async {
  final (size, scale) = variant;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = _MockExpenseRepo();
  when(() => repo.watchLedger(any())).thenAnswer((_) => Stream.value(_ledger));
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
final _done = find.byKey(const ValueKey('expense-keyboard-done'));

Future<void> _raiseKeyboard(WidgetTester tester) async {
  await tester.showKeyboard(_amount);
  tester.view.viewInsets = const FakeViewPadding(bottom: 216);
  await tester.pumpAndSettle();
}

Finder _cardOf(Finder child) =>
    find.ancestor(of: child, matching: find.byType(TpGroupedSurface)).first;

void main() {
  group('記支出', () {
    testWidgets('320pt 與最大字級時金額提示換行、幣別按鈕留在畫面內', (tester) async {
      await _openExpenseForm(tester, _largest);
      expect(tester.takeException(), isNull);
      for (final finder in [find.text('輸入金額'), _amount, _currency]) {
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(15.9), reason: '$finder');
        expect(rect.right, lessThanOrEqualTo(304.1), reason: '$finder');
      }
      final hint = tester.renderObject<RenderParagraph>(find.text('輸入金額'));
      expect(hint.textScaler.scale(10), 32);
      expect(hint.didExceedMaxLines, isFalse);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('expense-note-field')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('320pt 與最大字級時分攤對不上的摘要完整顯示並標紅', (tester) async {
      await _openExpenseForm(tester, _normal);
      await tester.enterText(_amount, '1000');
      final row = find.byKey(const ValueKey('expense-split-row'));
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('金額'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-split-back')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = _largest.$1;
      tester.platformDispatcher.textScaleFactorTestValue = _largest.$2;
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final summary = find.descendant(
        of: row,
        matching: find.text('指定金額・合計不符'),
      );
      expect(tester.getRect(summary).right, lessThanOrEqualTo(304.1));
      final paragraph = tester.renderObject<RenderParagraph>(summary);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.text.style?.color, AppTheme.light().colorScheme.error);
      expect(tester.takeException(), isNull);
    });

    testWidgets('最大字級時鍵盤上方的「完成」完整顯示，長按顯示放大提示並收鍵盤', (tester) async {
      await _openExpenseForm(tester, _largest);
      await _raiseKeyboard(tester);
      final label = find.descendant(of: _done, matching: find.text('完成'));
      final bar = tester.getRect(_done);
      final text = tester.getRect(label);
      expect(
        tester.renderObject<RenderParagraph>(label).textScaler.scale(10),
        closeTo(13.5, 0.001),
      );
      expect(text.height, greaterThanOrEqualTo(20));
      expect(text.top, greaterThanOrEqualTo(bar.top));
      expect(text.bottom, lessThanOrEqualTo(bar.bottom));
      expect(bar.height, greaterThanOrEqualTo(44));
      expect(bar.bottom, lessThanOrEqualTo(568 - 216 + 0.5));

      final gesture = await tester.startGesture(tester.getCenter(_done));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('large-content-viewer')),
          matching: find.text('完成'),
        ),
        findsOneWidget,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_amount).focusNode!.hasFocus, isFalse);
    });

    testWidgets('一般字級時金額、幣別與鍵盤列位置不變，輸入時欄位不失焦', (tester) async {
      await _openExpenseForm(tester, _normal);
      await tester.showKeyboard(_amount);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      void at(Finder finder, Rect expected) => expect(
        tester.getRect(finder),
        rectMoreOrLessEquals(expected, epsilon: 0.1),
        reason: '$finder',
      );
      at(find.text('輸入金額'), const Rect.fromLTRB(105, 98.5, 241, 141.5));
      at(_amount, const Rect.fromLTRB(241, 90, 285, 150));
      at(_currency, const Rect.fromLTRB(130, 156, 260, 200));
      at(_done, const Rect.fromLTRB(320, 500, 390, 544));

      final editable = find.descendant(
        of: _amount,
        matching: find.byType(EditableText),
      );
      final state = tester.state(editable);
      tester.testTextInput.enterText('1234');
      await tester.pumpAndSettle();
      expect(tester.state(editable), same(state));
      expect(find.text('輸入金額'), findsNothing);
      at(_amount, const Rect.fromLTRB(63.5, 90, 326.5, 150));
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
      final label = find.descendant(of: field, matching: find.text('名稱'));
      expect(
        tester.getRect(label).top,
        greaterThan(tester.getRect(_cardOf(field)).top),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name：「儲存匯率」在匯率卡片內留內距', (tester) async {
      await _pump(
        tester,
        variant,
        (_) => const ExpenseSettlementScreen(tripId: 'okinawa'),
      );
      await tester.tap(find.text('合併'));
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('settle-rates-save'));
      await tester.scrollUntilVisible(
        save,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final button = tester.getRect(save);
      final card = tester.getRect(_cardOf(save));
      expect(card.right - button.right, closeTo(16, 0.1));
      expect(card.bottom - button.bottom, closeTo(12, 0.1));
      expect(button.left - card.left, greaterThanOrEqualTo(15.9));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('320pt 與最大字級時匯率欄的標籤不疊到結算幣別', (tester) async {
    await _pump(
      tester,
      _largest,
      (_) => const ExpenseSettlementScreen(tripId: 'okinawa'),
    );
    await tester.tap(find.text('合併'));
    await tester.pumpAndSettle();
    final label = find.text('1 日圓 =');
    await tester.scrollUntilVisible(
      label,
      50,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(label).top,
      greaterThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey('settle-target-button')))
            .bottom,
      ),
    );
  });

  testWidgets('一般字級時匯率欄緊接結算幣別，位置不變', (tester) async {
    await _pump(
      tester,
      _normal,
      (_) => const ExpenseSettlementScreen(tripId: 'okinawa'),
    );
    await tester.tap(find.text('合併'));
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byKey(const ValueKey('settle-rate-JPY')));
    final row = tester.getRect(
      find.ancestor(
        of: find.byKey(const ValueKey('settle-target-button')),
        matching: find.byType(ExpensePopRow),
      ),
    );
    expect(field.top - row.bottom, closeTo(1, 0.1));
  });
}
