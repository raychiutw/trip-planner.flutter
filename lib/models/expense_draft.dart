/// 記支出表單的草稿與即時試算，以及帳本列的呈現文字（金額、你的份、日期、分攤摘要）。
library;

import 'expense_ledger.dart';
import 'split_core.dart';

class DraftRow {
  const DraftRow({
    required this.memberId,
    required this.included,
    this.exact = '',
    this.percent = '',
    this.shares = '1',
  });

  final String memberId;
  final bool included;
  final String exact;
  final String percent;
  final String shares;

  DraftRow copyWith({
    bool? included,
    String? exact,
    String? percent,
    String? shares,
  }) => DraftRow(
    memberId: memberId,
    included: included ?? this.included,
    exact: exact ?? this.exact,
    percent: percent ?? this.percent,
    shares: shares ?? this.shares,
  );
}

class ExpenseDraft {
  const ExpenseDraft({
    required this.id,
    required this.amount,
    required this.currency,
    required this.payerId,
    required this.splitMethod,
    required this.rows,
    this.title = '',
    this.date = '',
    this.category,
    this.note = '',
  });

  final String id;
  final String amount;
  final String currency;
  final String payerId;
  final SplitMethod splitMethod;
  final List<DraftRow> rows;
  final String title;
  final String date;
  final ExpenseCategory? category;
  final String note;

  ExpenseDraft copyWith({
    String? amount,
    String? currency,
    String? payerId,
    SplitMethod? splitMethod,
    List<DraftRow>? rows,
    String? title,
    String? date,
    String? note,
  }) => ExpenseDraft(
    id: id,
    amount: amount ?? this.amount,
    currency: currency ?? this.currency,
    payerId: payerId ?? this.payerId,
    splitMethod: splitMethod ?? this.splitMethod,
    rows: rows ?? this.rows,
    title: title ?? this.title,
    date: date ?? this.date,
    category: category,
    note: note ?? this.note,
  );

  ExpenseDraft withCategory(ExpenseCategory? category) => ExpenseDraft(
    id: id,
    amount: amount,
    currency: currency,
    payerId: payerId,
    splitMethod: splitMethod,
    rows: rows,
    title: title,
    date: date,
    category: category,
    note: note,
  );
}

/// 試算結果：[error] 是分帳核心的錯誤碼，或 `AMOUNT_FORMAT`／`SPLIT_VALUE_FORMAT`／`DATE_MISSING`；
/// [remaining] 是指定金額（最小單位）或比例（萬分比）還差多少，其他方式為 null。
class DraftEvaluation {
  const DraftEvaluation({
    required this.expense,
    required this.error,
    required this.preview,
    required this.remaining,
  });

  final Expense? expense;
  final String? error;
  final Map<String, int?> preview;
  final int? remaining;
}

/// 帳本上看得到的成員：藏起已被存著的成員對應走的自動帶入成員。
List<LedgerMember> visibleMembers(ExpenseLedger ledger) {
  final claimed = {
    for (final m in ledger.members)
      if (m.version > 0 && m.userId != null) m.userId,
  };
  return [
    for (final m in ledger.members)
      if (!(m.version == 0 && m.userId != null && claimed.contains(m.userId)))
        m,
  ];
}

/// 成員是否已出現在支出（付款人、分攤）或還款（付錢、收錢）裡；出現過就不能刪除。
bool memberInUse(ExpenseLedger ledger, String memberId) =>
    ledger.expenses.any(
      (e) =>
          e.payerId == memberId || e.splits.any((s) => s.memberId == memberId),
    ) ||
    ledger.repayments.any((r) => r.fromId == memberId || r.toId == memberId);

/// 分帳成員可以對應的帳號：自動帶入（還沒存過）且帳號沒被其他存著的成員對應走的成員；
/// 已對應的成員自己的帳號排第一。
List<({String userId, String name})> linkableAccounts(
  ExpenseLedger ledger,
  LedgerMember? member,
) {
  bool claimed(String userId) =>
      ledger.members.any((o) => o.version > 0 && o.userId == userId);
  return [
    if (member?.userId case final own?) (userId: own, name: member!.name),
    for (final m in ledger.members)
      if (m.userId case final userId?)
        if (m.id != member?.id && m.version == 0 && !claimed(userId))
          (userId: userId, name: m.name),
  ];
}

List<String> allowedCurrencies(ExpenseLedger ledger) => {
  ...ledger.settings.travelCurrencies,
  ledger.settings.homeCurrency,
}.toList();

String defaultCurrency(ExpenseLedger ledger) =>
    ledger.settings.travelCurrencies.firstOrNull ??
    ledger.settings.homeCurrency;

ExpenseDraft newExpenseDraft(
  ExpenseLedger ledger, {
  required String id,
  required String today,
}) {
  final members = visibleMembers(ledger);
  final payerId = members.any((m) => m.id == ledger.myMemberId)
      ? ledger.myMemberId!
      : members.firstOrNull?.id ?? '';
  return ExpenseDraft(
    id: id,
    amount: '',
    currency: defaultCurrency(ledger),
    payerId: payerId,
    splitMethod: SplitMethod.equal,
    rows: [
      for (final m in members)
        DraftRow(
          memberId: m.id,
          included: m.defaultIncluded,
          shares: '${m.defaultShares}',
        ),
    ],
    date: today,
  );
}

Currency? _currency(List<Currency> currencies, String code) =>
    currencies.where((c) => c.code == code).firstOrNull;

/// 比例（萬分之一）顯示成百分比的數字。
String percentText(int value) {
  final whole = value ~/ 100;
  final frac = value % 100;
  if (frac == 0) return '$whole';
  final digits = '$frac'.padLeft(2, '0');
  return '$whole.${digits.endsWith('0') ? digits[0] : digits}';
}

ExpenseDraft draftFromExpense(
  LedgerExpense expense,
  ExpenseLedger ledger,
  List<Currency> currencies,
) {
  final currency = _currency(currencies, expense.currency);
  String money(int n) =>
      currency == null ? '$n' : formatMinorUnits(n, currency);
  final members = visibleMembers(ledger);
  final ids = [
    for (final m in members) m.id,
    for (final s in expense.splits)
      if (!members.any((m) => m.id == s.memberId)) s.memberId,
  ];
  return ExpenseDraft(
    id: expense.id,
    amount: money(expense.amount),
    currency: expense.currency,
    payerId: expense.payerId,
    splitMethod: expense.splitMethod,
    rows: [
      for (final id in ids)
        () {
          final split = expense.splits
              .where((s) => s.memberId == id)
              .firstOrNull;
          final member = members.where((m) => m.id == id).firstOrNull;
          final v = split?.value?.toInt();
          return DraftRow(
            memberId: id,
            included: split != null,
            exact: expense.splitMethod == SplitMethod.exact && v != null
                ? money(v)
                : '',
            percent: expense.splitMethod == SplitMethod.percent && v != null
                ? percentText(v)
                : '',
            shares: expense.splitMethod == SplitMethod.shares && v != null
                ? '$v'
                : '${member?.defaultShares ?? 1}',
          );
        }(),
    ],
    title: expense.title ?? '',
    date: expense.date ?? '',
    category: expense.category,
    note: expense.note ?? '',
  );
}

int? _parsePercent(String input) {
  final m = RegExp(r'^(\d{1,3})(?:\.(\d{1,2}))?$').firstMatch(input.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 100 +
      int.parse((m.group(2) ?? '').padRight(2, '0'));
}

int? _parseShares(String input) =>
    RegExp(r'^[1-9]\d{0,8}$').hasMatch(input.trim())
    ? int.parse(input.trim())
    : null;

String _plain(String input) => input.trim().replaceAll(',', '');

DraftEvaluation evaluateDraft(
  ExpenseDraft draft,
  ExpenseLedger ledger,
  List<Currency> currencies,
) {
  final currency = _currency(currencies, draft.currency);
  final included = [
    for (final r in draft.rows)
      if (r.included) r,
  ];
  final emptyPreview = {for (final r in draft.rows) r.memberId: null};
  final amount = currency == null
      ? null
      : toMinorUnits(_plain(draft.amount), currency);
  final values = switch (draft.splitMethod) {
    SplitMethod.exact => [
      for (final r in included)
        currency == null
            ? null
            : toMinorUnits(
                _plain(r.exact).isEmpty ? '0' : _plain(r.exact),
                currency,
              ),
    ],
    SplitMethod.percent => [
      for (final r in included)
        _parsePercent(r.percent.trim().isEmpty ? '0' : r.percent),
    ],
    SplitMethod.shares => [for (final r in included) _parseShares(r.shares)],
    SplitMethod.equal => <int?>[],
  };
  final sum = values.fold<int>(0, (t, v) => t + (v ?? 0));
  final remaining = switch (draft.splitMethod) {
    SplitMethod.exact => (amount ?? 0) - sum,
    SplitMethod.percent => 10000 - sum,
    SplitMethod.equal || SplitMethod.shares => null,
  };
  DraftEvaluation failed(String error) => DraftEvaluation(
    expense: null,
    error: error,
    preview: emptyPreview,
    remaining: remaining,
  );
  if (amount == null || amount == 0) return failed('AMOUNT_FORMAT');
  if (values.any((v) => v == null)) return failed('SPLIT_VALUE_FORMAT');
  final expense = Expense(
    id: draft.id,
    currency: draft.currency,
    amount: amount,
    payerId: draft.payerId,
    splitMethod: draft.splitMethod.wire,
    splits: [
      for (var i = 0; i < included.length; i++)
        ExpenseSplit(
          memberId: included[i].memberId,
          value: draft.splitMethod == SplitMethod.equal ? null : values[i],
        ),
    ],
  );
  final error = validateExpense(
    expense,
    ValidationContext(
      memberIds: [
        for (final m in visibleMembers(ledger)) m.id,
        for (final r in draft.rows) r.memberId,
      ],
      allowedCurrencies: allowedCurrencies(ledger),
    ),
  );
  if (error != null) return failed(error.code);
  final shares = {for (final s in apportion(expense)) s.memberId: s.amount};
  final preview = {for (final r in draft.rows) r.memberId: shares[r.memberId]};
  // 日期必填（和 API、還款一致）：分攤預覽照算，但不能送出。
  if (!_isoDate.hasMatch(draft.date)) {
    return DraftEvaluation(
      expense: null,
      error: 'DATE_MISSING',
      preview: preview,
      remaining: remaining,
    );
  }
  return DraftEvaluation(
    expense: expense,
    error: null,
    preview: preview,
    remaining: remaining,
  );
}

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

Map<String, Object?> expenseBody(ExpenseDraft draft, Expense expense) {
  String? text(String s) => s.trim().isEmpty ? null : s.trim();
  return {
    'currency': expense.currency,
    'amount': expense.amount,
    'payerId': expense.payerId,
    'splitMethod': expense.splitMethod,
    'splits': [
      for (final s in expense.splits)
        {'memberId': s.memberId, 'value': ?s.value},
    ],
    'title': text(draft.title),
    'date': text(draft.date),
    'category': draft.category?.wire,
    'note': text(draft.note),
  };
}

bool _same(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    return a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  }
  return a == b;
}

/// PATCH 只送改到的欄位。
Map<String, Object?> changedFields(
  Map<String, Object?> before,
  Map<String, Object?> after,
) => {
  for (final e in after.entries)
    if (!_same(before[e.key], e.value)) e.key: e.value,
};

const _symbols = {
  'TWD': 'NT\$',
  'JPY': '¥',
  'USD': 'US\$',
  'EUR': '€',
  'GBP': '£',
  'KRW': '￦',
  'CNY': 'CN¥',
  'HKD': 'HK\$',
  'AUD': 'AU\$',
  'CAD': 'CA\$',
  'NZD': 'NZ\$',
  'INR': '₹',
  'VND': '₫',
  'PHP': '₱',
  'THB': '฿',
  'ILS': '₪',
};

String currencySymbol(String code) => _symbols[code] ?? code;

String _groupDigits(String text) {
  final parts = text.split('.');
  final grouped = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.length == 1 ? grouped : '$grouped.${parts[1]}';
}

/// 依幣別最小單位格式化金額：符號＋千分位，負數用減號。
String formatMoney(int amount, String code, List<Currency> currencies) {
  final currency = _currency(currencies, code);
  if (currency == null) return '$code $amount';
  final digits = _groupDigits(formatMinorUnits(amount.abs(), currency));
  final symbol = _symbols[code] ?? '$code ';
  return '${amount < 0 ? '−' : ''}$symbol$digits';
}

/// 不帶符號的金額（千分位、不分正負），用在已經說明幣別的卡片裡。
String formatAmount(int amount, String code, List<Currency> currencies) {
  final currency = _currency(currencies, code);
  if (currency == null) return '${amount.abs()}';
  return _groupDigits(formatMinorUnits(amount.abs(), currency));
}

/// 帳本列上「你的份」或「你借出」的金額。
class MyPart {
  const MyPart.lent(this.amount) : lent = true;
  const MyPart.share(this.amount) : lent = false;

  final bool lent;
  final int amount;

  @override
  bool operator ==(Object other) =>
      other is MyPart && other.lent == lent && other.amount == amount;

  @override
  int get hashCode => Object.hash(lent, amount);
}

/// 這筆支出分攤到 [myMemberId] 的金額；沒有分到是 0。
int myShare(LedgerExpense expense, String? myMemberId) =>
    apportion(
      expense.core,
    ).where((s) => s.memberId == myMemberId).firstOrNull?.amount ??
    0;

MyPart? myPart(LedgerExpense expense, String? myMemberId) {
  if (myMemberId == null) return null;
  final share = myShare(expense, myMemberId);
  if (expense.payerId == myMemberId) return MyPart.lent(expense.amount - share);
  return share > 0 ? MyPart.share(share) : null;
}

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

String dateLabel(String? date) {
  if (date == null || date.isEmpty) return '沒有日期';
  final d = DateTime.parse(date);
  return '${d.month}/${d.day}（${_weekdays[d.weekday - 1]}）';
}

String splitSummary(LedgerExpense expense) =>
    splitSummaryOf(expense.splitMethod, expense.splits.length);

String splitSummaryOf(SplitMethod splitMethod, int count) =>
    '$count 人${splitMethod.summary}';

/// 被拒絕的支出（送出內容）套在帳本上目前那筆（沒有就是新增）上，給「修正…」當草稿來源。
LedgerExpense correctedExpense(
  String id,
  Map<String, dynamic> body,
  LedgerExpense? current,
) => LedgerExpense.fromJson({
  'currency': current?.currency ?? '',
  'amount': current?.amount ?? 0,
  'payerId': current?.payerId ?? '',
  'splitMethod': current?.splitMethod.wire ?? SplitMethod.equal.wire,
  'splits': [
    for (final s in current?.splits ?? const <ExpenseSplit>[])
      {'memberId': s.memberId, 'value': ?s.value},
  ],
  'title': current?.title,
  'date': current?.date,
  'category': current?.category?.wire,
  'note': current?.note,
  'version': current?.version ?? 0,
  for (final e in body.entries)
    if (e.key != 'expectedVersion') e.key: e.value,
  'id': id,
});

String memberName(ExpenseLedger ledger, String id) =>
    ledger.members.where((m) => m.id == id).firstOrNull?.name ?? '已移除的成員';

String memberNameWithMe(ExpenseLedger ledger, String id) =>
    '${memberName(ledger, id)}${id == ledger.myMemberId ? '（你）' : ''}';

/// 寫入者的稱呼：Bot 寫入是「名稱（Bot）」，否則是對應到這個帳號的分帳成員，找不到時是「旅伴」。
String writerName(ExpenseLedger ledger, String? userId, String? botName) {
  if (botName != null) return '$botName（Bot）';
  if (userId == null) return '旅伴';
  return ledger.members.where((m) => m.userId == userId).firstOrNull?.name ??
      '旅伴';
}

/// 記支出的預設日期：今天在行程期間內（含頭尾）是今天，行前或行後是行程第一天；
/// 不知道起日時是今天，不知道迄日時只看起日。
String defaultExpenseDate(DateTime now, {String? startDate, String? endDate}) {
  final today = todayIso(now);
  final start = startDate == null ? null : DateTime.tryParse(startDate);
  if (start == null) return today;
  final first = todayIso(start);
  final end = endDate == null ? null : DateTime.tryParse(endDate);
  final last = end == null ? null : todayIso(end);
  final before = today.compareTo(first) < 0;
  final after = last != null && today.compareTo(last) > 0;
  return before || after ? first : today;
}

String todayIso(DateTime now) =>
    '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}';
