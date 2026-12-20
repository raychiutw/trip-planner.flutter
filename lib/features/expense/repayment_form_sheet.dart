/// 新增還款的單頁 sheet（「取消／新增還款／加入」）：付錢的人、收錢的人、金額＋幣別、日期、備註；
/// 從建議轉帳打開時全部帶入。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settlement.dart';
import '../../models/repayment_draft.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_settings_group.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

/// [suggestion] 是要帶入的建議轉帳；[correction] 是被拒絕的還款（id 與送出內容），
/// 修正後以同一個 id 重送，成功後呼叫 [onSubmitted]。
Future<void> showRepaymentFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  CurrencyTransfer? suggestion,
  ({String id, Map<String, dynamic> body})? correction,
  Future<void> Function()? onSubmitted,
}) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: correction == null ? '新增還款' : '修正還款',
      submitLabel: correction == null ? '加入' : '送出',
      submitKey: const ValueKey('repayment-form-submit'),
      cancelKey: const ValueKey('repayment-form-cancel'),
      controller: controller,
      builder: (_) => _RepaymentForm(
        ledger: ledger,
        suggestion: suggestion,
        correction: correction,
        onSubmitted: onSubmitted,
        formController: controller,
      ),
    );
  } finally {
    controller.dispose();
  }
}

String _errorText(String? error, RepaymentDraft draft, List<Currency> all) {
  switch (error) {
    case null:
      return '';
    case 'SAME_MEMBER':
      return '付錢和收錢的人不能是同一位';
    case 'AMOUNT_FORMAT':
      final input = draft.amount.trim();
      if (input.isEmpty) return '';
      final currency = all.where((c) => c.code == draft.currency).firstOrNull;
      if (currency != null && RegExp(r'^[\d,]*\.\d*$').hasMatch(input)) {
        return currency.decimals == 0
            ? '這個幣別不能有小數'
            : '最多 ${currency.decimals} 位小數';
      }
      return '請輸入大於 0 的金額';
    case 'AMOUNT_INVALID':
      return '金額超出範圍';
    case 'DATE_MISSING':
      return '請選日期';
    case 'CURRENCY_NOT_ALLOWED':
      return '這個幣別不在這趟行程的幣別裡';
    default:
      return '請選付錢和收錢的人';
  }
}

class _RepaymentForm extends ConsumerStatefulWidget {
  const _RepaymentForm({
    required this.ledger,
    required this.suggestion,
    required this.correction,
    required this.onSubmitted,
    required this.formController,
  });

  final ExpenseLedger ledger;
  final CurrencyTransfer? suggestion;
  final ({String id, Map<String, dynamic> body})? correction;
  final Future<void> Function()? onSubmitted;
  final AppSheetFormController formController;

  @override
  ConsumerState<_RepaymentForm> createState() => _RepaymentFormState();
}

class _RepaymentFormState extends ConsumerState<_RepaymentForm> {
  late RepaymentDraft _draft;
  late final RepaymentDraft _initial;
  late final TextEditingController _amount;
  late final TextEditingController _note;

  ExpenseLedger get ledger => widget.ledger;

  @override
  void initState() {
    super.initState();
    final currencies = ref.read(expenseCurrenciesProvider);
    final correction = widget.correction;
    _draft = correction != null
        ? repaymentDraftFromBody(correction.id, correction.body, currencies)
        : newRepaymentDraft(
            ledger,
            id: newClientId(),
            today: todayIso(DateTime.now()),
            currencies: currencies,
            suggestion: widget.suggestion,
          );
    _initial = _draft;
    _amount = TextEditingController(text: _draft.amount);
    _note = TextEditingController(text: _draft.note);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController.attach(_submit);
      _syncFormState();
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  RepaymentEvaluation get _evaluation =>
      evaluateRepayment(_draft, ledger, ref.read(expenseCurrenciesProvider));

  void _update(RepaymentDraft next) {
    setState(() => _draft = next);
    _syncFormState();
  }

  void _syncFormState() {
    widget.formController.update(
      dirty: widget.correction != null || _draft != _initial,
      canSubmit: _evaluation.repayment != null,
    );
  }

  Future<bool> _submit() async {
    final repayment = _evaluation.repayment;
    if (repayment == null) return false;
    try {
      await submitLedgerOp(
        ref,
        ledger.tripId,
        LedgerOp.put(
          LedgerCollection.repayments,
          _draft.id,
          repaymentBody(_draft, repayment),
        ),
      );
      await widget.onSubmitted?.call();
      return true;
    } on Exception catch (error) {
      if (mounted) showAppError(context, ledgerWriteErrorMessage(error));
      return false;
    }
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context,
      initialDate: DateTime.tryParse(_draft.date) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) _update(_draft.copyWith(date: todayIso(picked)));
  }

  Map<String, String> _memberOptions(String selected) {
    final members = visibleMembers(ledger);
    String label(String id) =>
        '${memberName(ledger, id)}${id == ledger.myMemberId ? '（你）' : ''}';
    return {
      if (selected.isNotEmpty && !members.any((m) => m.id == selected))
        selected: label(selected),
      for (final m in members) m.id: label(m.id),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currencyOptions = ref.watch(expenseCurrencyOptionsProvider);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateRepayment(_draft, ledger, currencies);
    final error = _errorText(evaluation.error, _draft, currencies);
    final allowed = allowedCurrencies(ledger);
    final options = allowed.contains(_draft.currency)
        ? allowed
        : [_draft.currency, ...allowed];
    final suggested = widget.suggestion?.currency;
    final large = isLargeTextScale(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String currencyName(String code) =>
        currencyOptions.where((c) => c.code == code).firstOrNull?.name ?? code;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s8,
      ),
      children: [
        if (suggested != null) ...[
          Text('已依結算建議帶入，可以改金額或幣別。', style: note),
          const SizedBox(height: TpSpacing.s3),
        ],
        TpGroupedSurface(
          children: [
            ExpensePopRow(
              title: '付錢的人',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('repayment-from-button'),
                tooltip: '付錢的人',
                value: _draft.fromId,
                options: _memberOptions(_draft.fromId),
                onChanged: (id) => _update(_draft.copyWith(fromId: id)),
              ),
            ),
            ExpensePopRow(
              title: '收錢的人',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('repayment-to-button'),
                tooltip: '收錢的人',
                value: _draft.toId,
                options: _memberOptions(_draft.toId),
                onChanged: (id) => _update(_draft.copyWith(toId: id)),
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s3),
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
                      key: const ValueKey('repayment-amount-field'),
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
                    key: const ValueKey('repayment-currency-button'),
                    tooltip: '幣別',
                    value: _draft.currency,
                    options: {
                      for (final code in options)
                        code: currencyLabel(code, currencyOptions),
                    },
                    onChanged: (code) =>
                        _update(_draft.copyWith(currency: code)),
                  ),
                ],
              ),
            ),
            ExpensePopRow(
              title: '日期',
              child: ExpenseCompactDateButton(
                buttonKey: const ValueKey('repayment-date-button'),
                label: _draft.date.isEmpty ? '選日期' : _dateText(_draft.date),
                onPressed: _pickDate,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TextField(
                key: const ValueKey('repayment-note-field'),
                controller: _note,
                maxLength: 2000,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: '備註',
                  hintText: '選填',
                  border: InputBorder.none,
                  counterText: '',
                ),
                onChanged: (v) => _update(_draft.copyWith(note: v)),
              ),
            ),
          ],
        ),
        const ExpenseCurrencyOptionsStatus(),
        if (error.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s2),
          Text(
            error,
            key: const ValueKey('repayment-error'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: TpSpacing.s3),
        if (suggested == null && options.length > 1)
          Text('各幣別分開結算，還款只會沖抵同一幣別的債。', style: note),
        if (suggested != null && suggested != _draft.currency)
          Text(
            '用${currencyName(_draft.currency)}還，不會沖抵'
            '${currencyName(suggested)}的債：各幣別分開結算時兩邊都會留著，'
            '要看合併結算才會互抵。',
            key: const ValueKey('repayment-cross-currency'),
            style: note,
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
