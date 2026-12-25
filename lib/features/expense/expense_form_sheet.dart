/// 記支出的視窗：金額大字在最上方、左邊是幣別選單；名稱、分類、付款人與日期一組，
/// 分攤在同一頁，最後是備註。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../app/my_trips.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_compact_date_field.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_more_menu.dart';
import '../../ui/tp_segmented_control.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';
import 'ledger_form.dart';
import 'thousands_formatter.dart';

/// [expense] 有值是編輯；[copyFrom] 有值是以那筆為底新增一筆；[correction] 是被拒絕的
/// 支出（id 與送出內容），套在 [expense]（沒有就是新增）上修正，成功後呼叫 [onSubmitted]。
Future<void> showExpenseFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  LedgerExpense? expense,
  LedgerExpense? copyFrom,
  LedgerCorrection? correction,
  Future<void> Function()? onSubmitted,
}) => showAppTaskSheet<void>(
  context,
  builder: (_) => _ExpenseForm(
    ledger: ledger,
    expense: expense,
    copyFrom: copyFrom,
    correction: correction,
    onSubmitted: onSubmitted,
  ),
);

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({
    required this.ledger,
    this.expense,
    this.copyFrom,
    this.correction,
    this.onSubmitted,
  });

  final ExpenseLedger ledger;
  final LedgerExpense? expense;
  final LedgerExpense? copyFrom;
  final LedgerCorrection? correction;
  final Future<void> Function()? onSubmitted;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm>
    with LedgerFormState {
  late ExpenseDraft _draft;
  late final ExpenseDraft _initial;
  late final String _opened;
  late final TextEditingController _amount;
  late final TextEditingController _title;
  late final TextEditingController _note;
  final Map<String, TextEditingController> _values = {};
  final _amountFocus = FocusNode();

  ExpenseLedger get ledger => widget.ledger;

  @override
  void initState() {
    super.initState();
    final source = widget.expense ?? widget.copyFrom;
    final currencies = ref.read(expenseCurrenciesProvider);
    if (source == null) {
      _draft = newExpenseDraft(
        ledger,
        id: newClientId(),
        today: _defaultDate(),
      );
    } else {
      final from = draftFromExpense(source, ledger, currencies);
      _draft = widget.expense != null
          ? from
          : ExpenseDraft(
              id: newClientId(),
              amount: from.amount,
              currency: from.currency,
              payerId: from.payerId,
              splitMethod: from.splitMethod,
              rows: from.rows,
              title: from.title,
              date: _defaultDate(),
              category: from.category,
              note: from.note,
            );
    }
    _initial = _draft;
    final correction = widget.correction;
    if (correction != null) {
      _draft = draftFromExpense(
        correctedExpense(correction.id, correction.body, widget.expense),
        ledger,
        currencies,
      );
    }
    _opened = _signature(_draft);
    _amount = TextEditingController(
      text: ThousandsSeparatorFormatter.format(_draft.amount),
    );
    _title = TextEditingController(text: _draft.title);
    _note = TextEditingController(text: _draft.note);
    _syncValueControllers();
    // 新增時直接聚焦金額、跳出數字鍵盤（編輯既有支出不自動聚焦）。
    if (widget.expense == null && widget.correction == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _amountFocus.requestFocus();
      });
    }
  }

  String _defaultDate() {
    final trip = switch (ref.read(myTripsProvider)) {
      AsyncData(:final value) =>
        value.where((t) => t.tripId == ledger.tripId).firstOrNull,
      _ => null,
    };
    return defaultExpenseDate(
      DateTime.now(),
      startDate: trip?.startDate,
      endDate: trip?.endDate,
    );
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    _amount.dispose();
    _title.dispose();
    _note.dispose();
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _signature(ExpenseDraft d) => jsonEncode([
    d.amount,
    d.currency,
    d.payerId,
    d.splitMethod.wire,
    d.title,
    d.date,
    d.category?.wire,
    d.note,
    for (final r in d.rows) [r.included, r.exact, r.percent, r.shares],
  ]);

  @override
  bool get changed => _signature(_draft) != _opened;

  String _valueOf(DraftRow row) => switch (_draft.splitMethod) {
    SplitMethod.exact => row.exact,
    SplitMethod.percent => row.percent,
    SplitMethod.equal || SplitMethod.shares => row.shares,
  };

  void _syncValueControllers() {
    for (final row in _draft.rows) {
      final text = _valueOf(row);
      final c = _values.putIfAbsent(row.memberId, TextEditingController.new);
      if (c.text != text) c.text = text;
    }
  }

  void _update(ExpenseDraft next) => setState(() => _draft = next);

  Future<void> _submit() async {
    final evaluated = evaluateDraft(
      _draft,
      ledger,
      ref.read(expenseCurrenciesProvider),
    ).expense;
    if (evaluated == null) return;
    final body = expenseBody(_draft, evaluated);
    final existing = widget.expense;
    final changes = existing == null
        ? body
        : changedFields(expenseBody(_initial, existing.core), body);
    if (!await confirmClashes(widget.correction, changes)) return;
    await save(() => _send(changes));
  }

  Future<void> _send(Map<String, Object?> changes) async {
    final existing = widget.expense;
    if (changes.isNotEmpty) {
      await submitLedgerOp(
        ref,
        ledger.tripId,
        existing == null
            ? LedgerOp.put(LedgerCollection.expenses, _draft.id, changes)
            : LedgerOp.patch(
                LedgerCollection.expenses,
                existing.id,
                existing.version,
                changes,
              ),
      );
    }
    await widget.onSubmitted?.call();
  }

  void _setMethod(SplitMethod method) {
    _update(_draft.copyWith(splitMethod: method));
    _syncValueControllers();
  }

  void _setRow(String memberId, DraftRow Function(DraftRow) change) {
    _update(
      _draft.copyWith(
        rows: [
          for (final r in _draft.rows) r.memberId == memberId ? change(r) : r,
        ],
      ),
    );
  }

  void _setRowValue(String memberId, String text) => _setRow(
    memberId,
    (r) => switch (_draft.splitMethod) {
      SplitMethod.exact => r.copyWith(exact: text),
      SplitMethod.percent => r.copyWith(percent: text),
      SplitMethod.equal || SplitMethod.shares => r.copyWith(shares: text),
    },
  );

  @override
  Widget build(BuildContext context) {
    final currencyOptions = ref.watch(expenseCurrencyOptionsProvider);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateDraft(_draft, ledger, currencies);
    final editing = widget.expense != null || widget.correction != null;
    final (note, noteIsError) = _splitNote(_draft, evaluation, currencies);
    return AppFormPage(
      title: widget.correction != null
          ? '修正支出'
          : editing
          ? '編輯支出'
          : '記支出',
      action: AppFormAction(
        key: const ValueKey('expense-form-submit'),
        label: editing ? '儲存' : '加入',
        busyLabel: '儲存中',
        onPressed: evaluation.expense == null
            ? null
            : () => unawaited(_submit()),
      ),
      hasChanges: hasChanges,
      busy: busy,
      error: formError,
      onRetry: retry(() => unawaited(_submit())),
      children: [
        _AmountHeader(
          controller: _amount,
          focusNode: _amountFocus,
          currency: _draft.currency,
          currencies: {
            for (final code in {_draft.currency, ...allowedCurrencies(ledger)})
              code: currencyLabel(code, currencyOptions),
          },
          error: _amountError(evaluation.error, _draft, currencyOptions),
          onAmount: (text) => _update(
            _draft.copyWith(amount: ThousandsSeparatorFormatter.stripped(text)),
          ),
          onCurrency: (code) => _update(_draft.copyWith(currency: code)),
        ),
        const ExpenseCurrencyOptionsStatus(),
        TpFormSection(
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('expense-title-field'),
              controller: _title,
              label: '名稱',
              hint: '名稱，例如 午餐',
              maxLength: 100,
              textInputAction: TextInputAction.done,
              onChanged: (text) => _update(_draft.copyWith(title: text)),
            ),
            ExpensePopRow(
              title: '分類',
              child: ExpensePopUpButton<ExpenseCategory?>(
                key: const ValueKey('expense-category-button'),
                tooltip: '分類',
                value: _draft.category,
                options: {
                  null: '未分類',
                  for (final c in ExpenseCategory.values) c: c.label,
                },
                dividerBefore: {ExpenseCategory.values.first},
                onChanged: (v) => _update(_draft.withCategory(v)),
              ),
            ),
            ExpensePopRow(
              title: '付款人',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('expense-payer-button'),
                tooltip: '付款人',
                value: _draft.payerId,
                options: {
                  for (final row in _draft.rows)
                    row.memberId: memberNameWithMe(ledger, row.memberId),
                },
                onChanged: (id) => _update(_draft.copyWith(payerId: id)),
              ),
            ),
            TpCompactDateField(
              label: '日期',
              buttonKey: const ValueKey('expense-date-button'),
              value: ledgerDate(_draft.date),
              firstDate: ledgerFirstDate,
              lastDate: ledgerLastDate,
              errorText: evaluation.error == 'DATE_MISSING' ? '請選日期' : null,
              onChanged: (date) =>
                  _update(_draft.copyWith(date: todayIso(date))),
            ),
          ],
        ),
        TpFormSection(
          title: '分攤',
          noteKey: const ValueKey('expense-split-note'),
          footer: noteIsError ? null : note,
          error: noteIsError ? note : null,
          children: [
            for (final (index, row) in _draft.rows.indexed)
              Column(
                children: [
                  if (index == 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TpSpacing.s3,
                        TpSpacing.s2,
                        TpSpacing.s3,
                        TpSpacing.s1,
                      ),
                      child: TpSegmentedControl<SplitMethod>(
                        value: _draft.splitMethod,
                        options: _splitMethodLabels,
                        onChanged: _setMethod,
                      ),
                    ),
                  _SplitRow(
                    key: ValueKey('expense-split-${row.memberId}'),
                    name: memberName(ledger, row.memberId),
                    label: memberNameWithMe(ledger, row.memberId),
                    row: row,
                    method: _draft.splitMethod,
                    controller: _values[row.memberId]!,
                    amount: switch (evaluation.preview[row.memberId]) {
                      final amount? => formatMoney(
                        amount,
                        _draft.currency,
                        currencies,
                      ),
                      null => null,
                    },
                    onIncluded: (v) =>
                        _setRow(row.memberId, (r) => r.copyWith(included: v)),
                    onValue: (v) => _setRowValue(row.memberId, v),
                  ),
                ],
              ),
          ],
        ),
        TpFormSection(
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('expense-note-field'),
              controller: _note,
              label: '備註',
              hint: '備註（選填）',
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              onChanged: (text) => _update(_draft.copyWith(note: text)),
            ),
          ],
        ),
      ],
    );
  }
}

String? _amountError(
  String? error,
  ExpenseDraft draft,
  List<CurrencyOption> options,
) => switch (error) {
  null ||
  'DATE_MISSING' ||
  'SPLIT_SUM_MISMATCH' ||
  'SPLIT_EMPTY' ||
  'SPLIT_VALUE_FORMAT' ||
  'SPLIT_VALUE_INVALID' => null,
  'AMOUNT_FORMAT' => amountFormatError(draft.amount, draft.currency, options),
  'AMOUNT_INVALID' => '金額超出範圍',
  'CURRENCY_NOT_ALLOWED' => '這個幣別不在這趟行程的幣別裡',
  'PAYER_UNKNOWN' => '請選付款人',
  _ => '這筆支出的分攤不正確',
};

/// 頂端的幣別選單與大字金額，錯誤在正下方。
class _AmountHeader extends StatelessWidget {
  const _AmountHeader({
    required this.controller,
    required this.focusNode,
    required this.currency,
    required this.currencies,
    required this.error,
    required this.onAmount,
    required this.onCurrency,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String currency;
  final Map<String, String> currencies;
  final String? error;
  final ValueChanged<String> onAmount;
  final ValueChanged<String> onCurrency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    final amount = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: TpSpacing.tapMin),
      child: IntrinsicWidth(
        child: MergeSemantics(
          child: Semantics(
            label: '金額',
            child: TextField(
              key: const ValueKey('expense-amount-field'),
              controller: controller,
              focusNode: focusNode,
              maxLines: 1,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [ThousandsSeparatorFormatter()],
              style: theme.textTheme.displayMedium?.copyWith(
                fontSize: large ? 34 : 48,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: ledgerPlainDecoration(context, '0'),
              onChanged: onAmount,
            ),
          ),
        ),
      ),
    );
    final pill = _CurrencyPill(
      key: const ValueKey('expense-currency-button'),
      value: currency,
      options: currencies,
      onChanged: onCurrency,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, TpSpacing.s2, 0, TpSpacing.s5),
      child: Column(
        children: [
          if (large) ...[
            pill,
            amount,
          ] else
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                pill,
                const SizedBox(width: TpSpacing.s3),
                Flexible(child: amount),
              ],
            ),
          if (error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: const ValueKey('expense-amount-error'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 金額左邊的幣別膠囊：顯示符號，點開是選單（旅行幣別排前面）。
class _CurrencyPill extends StatelessWidget {
  const _CurrencyPill({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return TpMoreMenuButton<String>(
      tooltip: '幣別，${options[value] ?? value}',
      onSelected: onChanged,
      items: [
        for (final MapEntry(:key, value: label) in options.entries)
          TpActionItem(value: key, label: label, selected: key == value),
      ],
      triggerBuilder: (context, onPressed) => InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(TpRadius.pill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s3,
                vertical: TpSpacing.s2,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TpRadius.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    currencySymbol(value),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: TpSpacing.s1),
                  Icon(CupertinoIcons.chevron_down, size: 14, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 分攤的一列：左邊勾選要不要參與，右邊依分攤方式是金額、輸入欄或份數。
class _SplitRow extends StatelessWidget {
  const _SplitRow({
    super.key,
    required this.name,
    required this.label,
    required this.row,
    required this.method,
    required this.controller,
    required this.amount,
    required this.onIncluded,
    required this.onValue,
  });

  final String name;
  final String label;
  final DraftRow row;
  final SplitMethod method;
  final TextEditingController controller;
  final String? amount;
  final ValueChanged<bool> onIncluded;
  final ValueChanged<String> onValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shares = int.tryParse(row.shares) ?? 1;
    final Widget? control = !row.included
        ? null
        : switch (method) {
            SplitMethod.equal => null,
            SplitMethod.shares => ExpenseSharesStepper(
              value: shares,
              label: '$name的份數',
              onChanged: (n) => onValue('$n'),
              minusKey: ValueKey('expense-shares-minus-${row.memberId}'),
              plusKey: ValueKey('expense-shares-plus-${row.memberId}'),
            ),
            SplitMethod.exact || SplitMethod.percent => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 120,
                  child: LedgerNumberField(
                    fieldKey: ValueKey('expense-split-value-${row.memberId}'),
                    controller: controller,
                    label: '$name的${method == SplitMethod.exact ? '金額' : '比例'}',
                    onChanged: onValue,
                  ),
                ),
                if (method == SplitMethod.percent)
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(left: TpSpacing.s2),
                      child: Text(
                        '%',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: TpSpacing.s4),
              ],
            ),
          };
    final check = TpFormCheckRow(
      label: label,
      subtitle:
          row.included &&
              (method == SplitMethod.percent || method == SplitMethod.shares)
          ? amount
          : null,
      value: !row.included
          ? '不參與'
          : method == SplitMethod.equal
          ? amount
          : null,
      checked: row.included,
      onChanged: onIncluded,
    );
    if (control == null) return check;
    if (isLargeTextScale(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          check,
          Align(alignment: AlignmentDirectional.centerEnd, child: control),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: check),
        control,
      ],
    );
  }
}

String _percentText(int basis) {
  final whole = basis ~/ 100;
  final frac = '${basis % 100}'
      .padLeft(2, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$whole%' : '$whole.$frac%';
}

/// 分攤下方的說明；第二個值為 true 時是錯誤，現在不能加入。
(String?, bool) _splitNote(
  ExpenseDraft draft,
  DraftEvaluation evaluation,
  List<Currency> currencies,
) {
  final included = [
    for (final r in draft.rows)
      if (r.included) r,
  ];
  if (included.isEmpty) return ('至少選一位。', true);
  if (draft.amount.trim().isEmpty) return (null, false);
  if (evaluation.error == 'SPLIT_VALUE_FORMAT' ||
      evaluation.error == 'SPLIT_VALUE_INVALID') {
    return ('分攤的數字格式不對。', true);
  }
  String money(int n) => formatMoney(n, draft.currency, currencies);
  switch (draft.splitMethod) {
    case SplitMethod.equal:
      final amounts = [
        for (final r in included) ?evaluation.preview[r.memberId],
      ];
      final people = '${included.length} 人均分';
      if (amounts.isEmpty) return (people, false);
      final even = amounts.toSet().length == 1;
      return (
        '$people，每人${even ? '' : '約'} ${money(amounts.reduce(math.min))}',
        false,
      );
    case SplitMethod.shares:
      final total = included.fold<int>(
        0,
        (t, r) => t + (int.tryParse(r.shares) ?? 0),
      );
      return ('共 $total 份', false);
    case SplitMethod.exact || SplitMethod.percent:
      final exact = draft.splitMethod == SplitMethod.exact;
      final format = exact ? money : _percentText;
      final remaining = evaluation.remaining ?? 0;
      if (remaining > 0) return ('還差 ${format(remaining)} 未分配', true);
      if (remaining < 0) return ('超出 ${format(-remaining)}', true);
      if (!exact) return ('合計 100%', false);
      final amount = evaluation.expense?.amount;
      return (amount == null ? '已全部分完' : '合計 ${money(amount.toInt())}', false);
  }
}

final _splitMethodLabels = {for (final m in SplitMethod.values) m: m.label};
