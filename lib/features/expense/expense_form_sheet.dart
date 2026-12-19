/// 記支出的單頁 sheet：新增是「取消／新增支出／加入」，編輯是「完成」；
/// 金額＋幣別、付款人、分攤方式與每人即時預覽、日期、分類、備註。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_segmented_control.dart';
import '../../ui/tp_selection_circle.dart';
import '../../ui/tp_settings_group.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

/// [expense] 有值是編輯；[copyFrom] 有值是以那筆為底新增一筆。
Future<void> showExpenseFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  LedgerExpense? expense,
  LedgerExpense? copyFrom,
}) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: expense == null ? '新增支出' : '編輯支出',
      submitLabel: expense == null ? '加入' : '完成',
      submitKey: const ValueKey('expense-form-submit'),
      cancelKey: const ValueKey('expense-form-cancel'),
      controller: controller,
      builder: (_) => ExpenseForm(
        ledger: ledger,
        expense: expense,
        copyFrom: copyFrom,
        formController: controller,
      ),
    );
  } finally {
    controller.dispose();
  }
}

class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({
    super.key,
    required this.ledger,
    required this.formController,
    this.expense,
    this.copyFrom,
  });

  final ExpenseLedger ledger;
  final LedgerExpense? expense;
  final LedgerExpense? copyFrom;
  final AppSheetFormController formController;

  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  late ExpenseDraft _draft;
  late final ExpenseDraft _initial;
  late final TextEditingController _amount;
  late final TextEditingController _title;
  late final TextEditingController _note;
  final Map<String, TextEditingController> _values = {};

  ExpenseLedger get ledger => widget.ledger;
  List<Currency> get _currencies => ref.read(expenseCurrenciesProvider);

  @override
  void initState() {
    super.initState();
    final source = widget.expense ?? widget.copyFrom;
    final currencies = _currencies;
    if (source == null) {
      _draft = newExpenseDraft(
        ledger,
        id: newClientId(),
        today: todayIso(DateTime.now()),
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
              date: todayIso(DateTime.now()),
              category: from.category,
              note: from.note,
            );
    }
    _initial = _draft;
    _amount = TextEditingController(text: _draft.amount);
    _title = TextEditingController(text: _draft.title);
    _note = TextEditingController(text: _draft.note);
    _syncValueControllers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController.attach(_submit);
      _syncFormState();
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _note.dispose();
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _valueOf(DraftRow row) => switch (_draft.splitMethod) {
    'exact' => row.exact,
    'percent' => row.percent,
    _ => row.shares,
  };

  void _syncValueControllers() {
    for (final row in _draft.rows) {
      final text = _valueOf(row);
      final c = _values.putIfAbsent(row.memberId, TextEditingController.new);
      if (c.text != text) c.text = text;
    }
  }

  DraftEvaluation get _evaluation =>
      evaluateDraft(_draft, ledger, ref.read(expenseCurrenciesProvider));

  void _update(ExpenseDraft next) {
    setState(() => _draft = next);
    _syncFormState();
  }

  void _syncFormState() {
    widget.formController.update(
      dirty: !_sameDraft(_draft, _initial),
      canSubmit: _evaluation.expense != null,
    );
  }

  bool _sameDraft(ExpenseDraft a, ExpenseDraft b) {
    final currencies = _currencies;
    final ea = evaluateDraft(a, ledger, currencies).expense;
    final eb = evaluateDraft(b, ledger, currencies).expense;
    if (ea == null || eb == null) {
      return a.amount == b.amount &&
          a.title == b.title &&
          a.note == b.note &&
          a.splitMethod == b.splitMethod;
    }
    return changedFields(expenseBody(a, ea), expenseBody(b, eb)).isEmpty;
  }

  Future<bool> _submit() async {
    final evaluated = _evaluation.expense;
    if (evaluated == null) return false;
    final body = expenseBody(_draft, evaluated);
    final existing = widget.expense;
    final LedgerOp op;
    if (existing == null) {
      op = LedgerOp.put(LedgerCollection.expenses, _draft.id, body);
    } else {
      final original = expenseBody(_initial, existing.core);
      final changed = changedFields(original, body);
      if (changed.isEmpty) return true;
      op = LedgerOp.patch(
        LedgerCollection.expenses,
        existing.id,
        existing.version,
        changed,
      );
    }
    try {
      await submitLedgerOp(ref, ledger.tripId, op);
      return true;
    } on Exception catch (error) {
      if (mounted) showAppError(context, ledgerWriteErrorMessage(error));
      return false;
    }
  }

  void _setMethod(String method) {
    setState(() => _draft = _draft.copyWith(splitMethod: method));
    _syncValueControllers();
    _syncFormState();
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
      'exact' => r.copyWith(exact: text),
      'percent' => r.copyWith(percent: text),
      _ => r.copyWith(shares: text),
    },
  );

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_draft.date) ?? DateTime.now();
    final picked = await showAppDatePicker(
      context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) _update(_draft.copyWith(date: todayIso(picked)));
  }

  String _memberLabel(LedgerMember m) =>
      m.id == ledger.myMemberId ? '${m.name}（你）' : m.name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currencyOptions = ref.watch(currencyOptionsProvider).value ?? [];
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateDraft(_draft, ledger, currencies);
    final members = visibleMembers(ledger);
    final large = isLargeTextScale(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s8,
      ),
      children: [
        TpGroupedSurface(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                TpSpacing.s2,
                TpSpacing.s2,
                TpSpacing.s2,
              ),
              child: Flex(
                direction: large ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: large
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _expandedUnlessLarge(
                    large,
                    TextField(
                      key: const ValueKey('expense-amount-field'),
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: theme.textTheme.headlineSmall,
                      decoration: const InputDecoration(
                        labelText: '金額',
                        border: InputBorder.none,
                      ),
                      onChanged: (v) => _update(_draft.copyWith(amount: v)),
                    ),
                  ),
                  ExpensePopUpButton<String>(
                    key: const ValueKey('expense-currency-button'),
                    tooltip: '幣別',
                    value: _draft.currency,
                    options: {
                      for (final code in allowedCurrencies(ledger))
                        code: currencyLabel(code, currencyOptions),
                    },
                    onChanged: (code) =>
                        _update(_draft.copyWith(currency: code)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s3),
        TpGroupedSurface(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TextField(
                key: const ValueKey('expense-title-field'),
                controller: _title,
                decoration: const InputDecoration(
                  labelText: '名稱',
                  border: InputBorder.none,
                ),
                onChanged: (v) => _update(_draft.copyWith(title: v)),
              ),
            ),
            ExpensePopRow(
              title: '付款人',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('expense-payer-button'),
                tooltip: '付款人',
                value: _draft.payerId,
                options: {for (final m in members) m.id: _memberLabel(m)},
                onChanged: (id) => _update(_draft.copyWith(payerId: id)),
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s5),
        if (large)
          TpGroupedSurface(
            children: [
              ExpensePopRow(
                title: '分攤方式',
                child: ExpensePopUpButton<String>(
                  tooltip: '分攤方式',
                  value: _draft.splitMethod,
                  options: kSplitMethodLabels,
                  onChanged: _setMethod,
                ),
              ),
            ],
          )
        else
          TpSegmentedControl<String>(
            value: _draft.splitMethod,
            options: kSplitMethodLabels,
            onChanged: _setMethod,
          ),
        const SizedBox(height: TpSpacing.s2),
        TpGroupedSurface(
          children: [
            for (final row in _draft.rows)
              _SplitRow(
                label: () {
                  final m = members.where((m) => m.id == row.memberId);
                  return m.isEmpty
                      ? memberName(ledger, row.memberId)
                      : _memberLabel(m.first);
                }(),
                row: row,
                method: _draft.splitMethod,
                controller: _values[row.memberId]!,
                preview: evaluation.preview[row.memberId],
                currency: _draft.currency,
                currencies: currencies,
                onIncluded: (v) =>
                    _setRow(row.memberId, (r) => r.copyWith(included: v)),
                onValue: (v) => _setRowValue(row.memberId, v),
              ),
            _SplitFooter(
              draft: _draft,
              evaluation: evaluation,
              currencies: currencies,
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            ExpensePopRow(
              title: '日期',
              child: _CompactDateButton(
                label: _draft.date.isEmpty ? '沒有日期' : _dateText(_draft.date),
                onPressed: _pickDate,
              ),
            ),
            ExpensePopRow(
              title: '分類',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('expense-category-button'),
                tooltip: '分類',
                value: _draft.category,
                options: const {'': '未分類', ...kExpenseCategories},
                onChanged: (v) => _update(_draft.copyWith(category: v)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TextField(
                key: const ValueKey('expense-note-field'),
                controller: _note,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: '備註',
                  hintText: '選填',
                  border: InputBorder.none,
                ),
                onChanged: (v) => _update(_draft.copyWith(note: v)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _dateText(String iso) {
    final d = DateTime.parse(iso);
    return '${d.year}年${d.month}月${d.day}日';
  }

  static Widget _expandedUnlessLarge(bool large, Widget child) =>
      large ? child : Expanded(child: child);
}

class _SplitRow extends StatelessWidget {
  const _SplitRow({
    required this.label,
    required this.row,
    required this.method,
    required this.controller,
    required this.preview,
    required this.currency,
    required this.currencies,
    required this.onIncluded,
    required this.onValue,
  });

  final String label;
  final DraftRow row;
  final String method;
  final TextEditingController controller;
  final int? preview;
  final String currency;
  final List<Currency> currencies;
  final ValueChanged<bool> onIncluded;
  final ValueChanged<String> onValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    final previewText = Text(
      !row.included
          ? '不參與'
          : preview == null
          ? '—'
          : formatMoney(preview!, currency, currencies),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final Widget? control = method == 'equal' || !row.included
        ? null
        : method == 'shares'
        ? _SharesStepper(
            memberId: row.memberId,
            value: row.shares,
            onChanged: onValue,
          )
        : SizedBox(
            width: 104,
            child: TextField(
              key: ValueKey('expense-split-value-${row.memberId}'),
              controller: controller,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                isDense: true,
                suffixText: method == 'percent' ? '%' : null,
                hintText: '0',
              ),
              onChanged: onValue,
            ),
          );
    final name = Text(label, style: theme.textTheme.bodyLarge);
    final circle = TpSelectionCircle(
      selected: row.included,
      onChanged: onIncluded,
      semanticLabel: label,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s3,
        vertical: TpSpacing.s1,
      ),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    circle,
                    const SizedBox(width: TpSpacing.s2),
                    Expanded(child: name),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 52),
                  child: Wrap(
                    spacing: TpSpacing.s3,
                    runSpacing: TpSpacing.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [?control, previewText],
                  ),
                ),
              ],
            )
          : Row(
              children: [
                circle,
                const SizedBox(width: TpSpacing.s2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, if (control != null) previewText],
                  ),
                ),
                const SizedBox(width: TpSpacing.s2),
                control ?? previewText,
              ],
            ),
    );
  }
}

class _SharesStepper extends StatelessWidget {
  const _SharesStepper({
    required this.memberId,
    required this.value,
    required this.onChanged,
  });

  final String memberId;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(value) ?? 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('expense-shares-minus-$memberId'),
          tooltip: '少一份',
          onPressed: n > 1 ? () => onChanged('${n - 1}') : null,
          icon: const Icon(CupertinoIcons.minus_circle),
        ),
        Text('$n', style: Theme.of(context).textTheme.bodyLarge),
        IconButton(
          key: ValueKey('expense-shares-plus-$memberId'),
          tooltip: '多一份',
          onPressed: () => onChanged('${n + 1}'),
          icon: const Icon(CupertinoIcons.plus_circle),
        ),
      ],
    );
  }
}

class _SplitFooter extends StatelessWidget {
  const _SplitFooter({
    required this.draft,
    required this.evaluation,
    required this.currencies,
  });

  final ExpenseDraft draft;
  final DraftEvaluation evaluation;
  final List<Currency> currencies;

  String _percent(int basis) {
    final whole = basis.abs() ~/ 100;
    final frac = basis.abs() % 100;
    return frac == 0 ? '$whole%' : '$whole.${'$frac'.padLeft(2, '0')}%';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final included = draft.rows.where((r) => r.included).length;
    final remaining = evaluation.remaining ?? 0;
    String money(int n) => formatMoney(n, draft.currency, currencies);
    final (String text, bool ok) = switch (draft.splitMethod) {
      'exact' when remaining > 0 => ('還差 ${money(remaining)} 未分配', false),
      'exact' when remaining < 0 => ('超出 ${money(-remaining)}', false),
      'percent' when remaining > 0 => ('還差 ${_percent(remaining)} 未分配', false),
      'percent' when remaining < 0 => ('超出 ${_percent(remaining)}', false),
      'exact' => ('合計 ${money(evaluation.expense?.amount.toInt() ?? 0)}', true),
      'percent' => ('合計 100%', true),
      'shares' => (
        '共 ${draft.rows.where((r) => r.included).fold<int>(0, (t, r) => t + (int.tryParse(r.shares) ?? 0))} 份',
        true,
      ),
      _ => () {
        final amounts = {
          for (final r in draft.rows)
            if (r.included && evaluation.preview[r.memberId] != null)
              evaluation.preview[r.memberId]!,
        };
        return (
          amounts.length == 1
              ? '$included 人均分，每人 ${money(amounts.single)}'
              : '$included 人均分',
          true,
        );
      }(),
    };
    final color = ok ? null : theme.colorScheme.error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s3,
      ),
      child: Row(
        children: [
          Icon(
            ok
                ? CupertinoIcons.checkmark_circle
                : CupertinoIcons.exclamationmark_circle_fill,
            size: 16,
            color: color ?? theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: TpSpacing.s2),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactDateButton extends StatelessWidget {
  const _CompactDateButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: '日期',
      child: InkWell(
        key: const ValueKey('expense-date-button'),
        onTap: onPressed,
        borderRadius: BorderRadius.circular(TpRadius.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s3,
                vertical: TpSpacing.s1,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TpRadius.sm),
              ),
              child: Text(label, style: theme.textTheme.bodyLarge),
            ),
          ),
        ),
      ),
    );
  }
}
