/// 新增還款表單的草稿、檢查與送出內容。
library;

import 'expense_draft.dart';
import 'expense_ledger.dart';
import 'expense_settlement.dart';
import 'split_core.dart';

class RepaymentDraft {
  const RepaymentDraft({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.amount,
    required this.currency,
    required this.date,
    this.note = '',
  });

  final String id;
  final String fromId;
  final String toId;
  final String amount;
  final String currency;
  final String date;
  final String note;

  RepaymentDraft copyWith({
    String? fromId,
    String? toId,
    String? amount,
    String? currency,
    String? date,
    String? note,
  }) => RepaymentDraft(
    id: id,
    fromId: fromId ?? this.fromId,
    toId: toId ?? this.toId,
    amount: amount ?? this.amount,
    currency: currency ?? this.currency,
    date: date ?? this.date,
    note: note ?? this.note,
  );

  @override
  bool operator ==(Object other) =>
      other is RepaymentDraft &&
      other.id == id &&
      other.fromId == fromId &&
      other.toId == toId &&
      other.amount == amount &&
      other.currency == currency &&
      other.date == date &&
      other.note == note;

  @override
  int get hashCode =>
      Object.hash(id, fromId, toId, amount, currency, date, note);
}

String _amountText(int amount, String code, List<Currency> currencies) {
  final currency = currencies.where((c) => c.code == code).firstOrNull;
  if (amount <= 0) return '';
  return currency == null ? '$amount' : formatMinorUnits(amount, currency);
}

/// 新還款：從建議轉帳打開時全部帶入，否則是我付給另一位、預設幣別、今天。
RepaymentDraft newRepaymentDraft(
  ExpenseLedger ledger, {
  required String id,
  required String today,
  List<Currency> currencies = const [],
  CurrencyTransfer? suggestion,
}) {
  if (suggestion != null) {
    return RepaymentDraft(
      id: id,
      fromId: suggestion.fromId,
      toId: suggestion.toId,
      amount: _amountText(suggestion.amount, suggestion.currency, currencies),
      currency: suggestion.currency,
      date: today,
    );
  }
  final members = visibleMembers(ledger);
  final fromId = members.any((m) => m.id == ledger.myMemberId)
      ? ledger.myMemberId!
      : members.firstOrNull?.id ?? '';
  final toId = members.where((m) => m.id != fromId).firstOrNull?.id ?? '';
  return RepaymentDraft(
    id: id,
    fromId: fromId,
    toId: toId,
    amount: '',
    currency: defaultCurrency(ledger),
    date: today,
  );
}

/// 被拒絕的還款（送出內容）還原成草稿，讓人修正後再送。
RepaymentDraft repaymentDraftFromBody(
  String id,
  Map<String, dynamic> body,
  List<Currency> currencies,
) {
  final currency = body['currency'] as String? ?? '';
  return RepaymentDraft(
    id: id,
    fromId: body['fromId'] as String? ?? '',
    toId: body['toId'] as String? ?? '',
    amount: _amountText(
      (body['amount'] as num?)?.toInt() ?? 0,
      currency,
      currencies,
    ),
    currency: currency,
    date: body['date'] as String? ?? '',
    note: body['note'] as String? ?? '',
  );
}

/// 檢查結果：[error] 是分帳核心的錯誤碼，或 `AMOUNT_FORMAT`／`DATE_MISSING`。
class RepaymentEvaluation {
  const RepaymentEvaluation(this.repayment, this.error);

  final Repayment? repayment;
  final String? error;
}

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

RepaymentEvaluation evaluateRepayment(
  RepaymentDraft draft,
  ExpenseLedger ledger,
  List<Currency> currencies,
) {
  if (draft.fromId.isNotEmpty && draft.fromId == draft.toId) {
    return const RepaymentEvaluation(null, 'SAME_MEMBER');
  }
  final currency = currencies
      .where((c) => c.code == draft.currency)
      .firstOrNull;
  final amount = currency == null
      ? null
      : toMinorUnits(draft.amount.trim().replaceAll(',', ''), currency);
  if (amount == null || amount <= 0) {
    return const RepaymentEvaluation(null, 'AMOUNT_FORMAT');
  }
  if (!_isoDate.hasMatch(draft.date)) {
    return const RepaymentEvaluation(null, 'DATE_MISSING');
  }
  final repayment = Repayment(
    id: draft.id,
    currency: draft.currency,
    amount: amount,
    fromId: draft.fromId,
    toId: draft.toId,
  );
  final error = validateRepayment(
    repayment,
    ValidationContext(
      memberIds: [for (final m in ledger.members) m.id],
      allowedCurrencies: allowedCurrencies(ledger),
    ),
  );
  return error == null
      ? RepaymentEvaluation(repayment, null)
      : RepaymentEvaluation(null, error.code);
}

Map<String, Object?> repaymentBody(RepaymentDraft draft, Repayment repayment) {
  final note = draft.note.trim();
  return {
    'currency': repayment.currency,
    'amount': repayment.amount,
    'fromId': repayment.fromId,
    'toId': repayment.toId,
    'date': draft.date,
    'note': note.isEmpty ? null : note,
  };
}
