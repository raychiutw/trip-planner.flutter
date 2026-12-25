/// 記還款與修正還款的視窗：付錢的人、收錢的人，再來金額、幣別、日期，最後是備註；
/// 從建議轉帳打開時全部帶入。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/expense_settlement.dart';
import '../../models/repayment_draft.dart';
import '../../ui/tp_compact_date_field.dart';
import '../../ui/tp_form.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';
import 'ledger_form.dart';
import 'thousands_formatter.dart';

/// [suggestion] 是要帶入的建議轉帳；[repayment] 有值是修正既有還款；[correction] 是
/// 被拒絕的還款（id 與送出內容），套在 [repayment]（沒有就是新增）上修正，
/// 成功後呼叫 [onSubmitted]。
Future<void> showRepaymentFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  CurrencyTransfer? suggestion,
  LedgerRepayment? repayment,
  LedgerCorrection? correction,
  Future<void> Function()? onSubmitted,
}) => showAppTaskSheet<void>(
  context,
  builder: (_) => _RepaymentForm(
    ledger: ledger,
    suggestion: suggestion,
    repayment: repayment,
    correction: correction,
    onSubmitted: onSubmitted,
  ),
);

String? _errorText(
  String? error,
  RepaymentDraft draft,
  List<CurrencyOption> options,
) => switch (error) {
  null => null,
  'SAME_MEMBER' => '付錢和收錢的人不能是同一位',
  'AMOUNT_FORMAT' => amountFormatError(draft.amount, draft.currency, options),
  'AMOUNT_INVALID' => '金額超出範圍',
  'DATE_MISSING' => '請選日期',
  'CURRENCY_NOT_ALLOWED' => '這個幣別不在這趟行程的幣別裡',
  _ => '請選付錢和收錢的人',
};

class _RepaymentForm extends ConsumerStatefulWidget {
  const _RepaymentForm({
    required this.ledger,
    required this.suggestion,
    required this.repayment,
    required this.correction,
    required this.onSubmitted,
  });

  final ExpenseLedger ledger;
  final CurrencyTransfer? suggestion;
  final LedgerRepayment? repayment;
  final LedgerCorrection? correction;
  final Future<void> Function()? onSubmitted;

  @override
  ConsumerState<_RepaymentForm> createState() => _RepaymentFormState();
}

class _RepaymentFormState extends ConsumerState<_RepaymentForm>
    with LedgerFormState {
  late RepaymentDraft _draft;
  late final RepaymentDraft _opened;
  late final TextEditingController _amount;
  late final TextEditingController _note;

  ExpenseLedger get ledger => widget.ledger;

  static Map<String, Object?> _bodyOf(LedgerRepayment r) => {
    'currency': r.currency,
    'amount': r.amount,
    'fromId': r.fromId,
    'toId': r.toId,
    'date': r.date,
    'note': r.note,
  };

  @override
  void initState() {
    super.initState();
    final currencies = ref.read(expenseCurrenciesProvider);
    final existing = widget.repayment;
    final correction = widget.correction;
    _draft = existing != null || correction != null
        ? repaymentDraftFromBody(correction?.id ?? existing!.id, {
            if (existing != null) ..._bodyOf(existing),
            ...?correction?.body,
          }, currencies)
        : newRepaymentDraft(
            ledger,
            id: newClientId(),
            today: todayIso(DateTime.now()),
            currencies: currencies,
            suggestion: widget.suggestion,
          );
    _opened = _draft;
    _amount = TextEditingController(
      text: ThousandsSeparatorFormatter.format(_draft.amount),
    );
    _note = TextEditingController(text: _draft.note);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  bool get changed => _draft != _opened;

  void _update(RepaymentDraft next) => setState(() => _draft = next);

  Future<void> _submit() async {
    final repayment = evaluateRepayment(
      _draft,
      ledger,
      ref.read(expenseCurrenciesProvider),
    ).repayment;
    if (repayment == null) return;
    final body = repaymentBody(_draft, repayment);
    final existing = widget.repayment;
    final changes = existing == null
        ? body
        : changedFields(_bodyOf(existing), body);
    if (!await confirmClashes(widget.correction, changes)) return;
    await save(() => _send(changes));
  }

  Future<void> _send(Map<String, Object?> changes) async {
    final existing = widget.repayment;
    if (changes.isNotEmpty) {
      await submitLedgerOp(
        ref,
        ledger.tripId,
        existing == null
            ? LedgerOp.put(LedgerCollection.repayments, _draft.id, changes)
            : LedgerOp.patch(
                LedgerCollection.repayments,
                existing.id,
                existing.version,
                changes,
              ),
      );
    }
    await widget.onSubmitted?.call();
  }

  Map<String, String> _memberOptions(String selected) {
    final members = visibleMembers(ledger);
    return {
      if (selected.isNotEmpty && !members.any((m) => m.id == selected))
        selected: memberNameWithMe(ledger, selected),
      for (final m in members) m.id: memberNameWithMe(ledger, m.id),
    };
  }

  Widget _memberRow({
    required Key key,
    required String title,
    required String value,
    required ValueChanged<String> onChanged,
  }) => ExpensePopRow(
    title: title,
    child: ExpensePopUpButton<String>(
      key: key,
      tooltip: title,
      value: value,
      options: _memberOptions(value),
      onChanged: onChanged,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final currencyOptions = ref.watch(expenseCurrencyOptionsProvider);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateRepayment(_draft, ledger, currencies);
    final error = _errorText(evaluation.error, _draft, currencyOptions);
    final memberError =
        evaluation.error == 'SAME_MEMBER' ||
        evaluation.error == 'MEMBER_UNKNOWN';
    final dateMissing = evaluation.error == 'DATE_MISSING';
    final fixing = widget.repayment != null || widget.correction != null;
    final suggested = widget.suggestion?.currency;
    final allowed = allowedCurrencies(ledger);
    return AppFormPage(
      title: fixing ? '修正還款' : '記還款',
      action: AppFormAction(
        key: const ValueKey('repayment-form-submit'),
        label: fixing ? '儲存' : '加入',
        busyLabel: '儲存中',
        onPressed: evaluation.repayment == null
            ? null
            : () => unawaited(_submit()),
      ),
      hasChanges: hasChanges,
      busy: busy,
      error: formError,
      onRetry: retry(() => unawaited(_submit())),
      children: [
        TpFormSection(
          error: memberError ? error : null,
          footer: memberError
              ? null
              : fixing
              ? '修正後，結算會重新計算。'
              : suggested == null
              ? null
              : '已依結算建議帶入，可以修改。',
          children: [
            _memberRow(
              key: const ValueKey('repayment-from-button'),
              title: '付錢的人',
              value: _draft.fromId,
              onChanged: (id) => _update(_draft.copyWith(fromId: id)),
            ),
            _memberRow(
              key: const ValueKey('repayment-to-button'),
              title: '收錢的人',
              value: _draft.toId,
              onChanged: (id) => _update(_draft.copyWith(toId: id)),
            ),
          ],
        ),
        const ExpenseCurrencyOptionsStatus(),
        TpFormSection(
          error: memberError || dateMissing ? null : error,
          footer: error != null && !memberError
              ? null
              : suggested != null && suggested != _draft.currency
              ? '用${currencyName(_draft.currency, currencyOptions)}還，不會沖抵'
                    '${currencyName(suggested, currencyOptions)}的債；合併結算時才會互抵。'
              : suggested == null && allowed.length > 1
              ? '各幣別分開結算，還款只會沖抵同一幣別的債。'
              : null,
          children: [
            ExpensePopRow(
              title: '金額',
              child: LedgerNumberField(
                fieldKey: const ValueKey('repayment-amount-field'),
                controller: _amount,
                label: '金額',
                inputFormatters: const [ThousandsSeparatorFormatter()],
                onChanged: (v) => _update(
                  _draft.copyWith(
                    amount: ThousandsSeparatorFormatter.stripped(v),
                  ),
                ),
              ),
            ),
            ExpensePopRow(
              title: '幣別',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('repayment-currency-button'),
                tooltip: '幣別',
                value: _draft.currency,
                options: {
                  for (final code in {_draft.currency, ...allowed})
                    code: currencyLabel(code, currencyOptions),
                },
                onChanged: (code) => _update(_draft.copyWith(currency: code)),
              ),
            ),
            TpCompactDateField(
              label: '日期',
              buttonKey: const ValueKey('repayment-date-button'),
              value: ledgerDate(_draft.date),
              firstDate: ledgerFirstDate,
              lastDate: ledgerLastDate,
              errorText: dateMissing ? error : null,
              onChanged: (date) =>
                  _update(_draft.copyWith(date: todayIso(date))),
            ),
          ],
        ),
        TpFormSection(
          title: '備註',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('repayment-note-field'),
              controller: _note,
              label: '備註',
              hint: '選填',
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              onChanged: (v) => _update(_draft.copyWith(note: v)),
            ),
          ],
        ),
      ],
    );
  }
}
