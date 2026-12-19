import 'dart:convert';
import 'dart:math';

class Currency {
  const Currency({
    required this.code,
    required this.decimals,
    required this.countries,
  });

  factory Currency.fromJson(Map<String, dynamic> json) => Currency(
    code: json['code'] as String,
    decimals: (json['decimals'] as num).toInt(),
    countries: (json['countries'] as List<dynamic>? ?? []).cast<String>(),
  );

  final String code;
  final int decimals;
  final List<String> countries;
}

const int maxAmount = 999999999999999;

int? toMinorUnits(String input, Currency currency) {
  final decimals = currency.decimals;
  final fractionPattern = decimals == 0 ? '' : '(?:\\.(\\d{1,$decimals}))?';
  final m = RegExp('^(0|[1-9]\\d*)$fractionPattern\$').firstMatch(input);
  if (m == null) return null;
  final fraction = (m.groupCount > 1 ? m.group(2) : null) ?? '';
  final minor = BigInt.parse(m.group(1)! + fraction.padRight(decimals, '0'));
  return minor > BigInt.from(maxAmount) ? null : minor.toInt();
}

String formatMinorUnits(int amount, Currency currency) {
  if (currency.decimals == 0) return '$amount';
  final digits = '${amount.abs()}'.padLeft(currency.decimals + 1, '0');
  final cut = digits.length - currency.decimals;
  return '${amount < 0 ? '-' : ''}${digits.substring(0, cut)}.${digits.substring(cut)}';
}

class ExpenseSplit {
  const ExpenseSplit({required this.memberId, this.value});

  factory ExpenseSplit.fromJson(Map<String, dynamic> json) => ExpenseSplit(
    memberId: json['memberId'] as String,
    value: json['value'] as num?,
  );

  final String memberId;
  final num? value;
}

class Expense {
  const Expense({
    required this.id,
    required this.currency,
    required this.amount,
    required this.payerId,
    required this.splitMethod,
    required this.splits,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
    id: json['id'] as String,
    currency: json['currency'] as String,
    amount: json['amount'] as num,
    payerId: json['payerId'] as String,
    splitMethod: json['splitMethod'] as String,
    splits: (json['splits'] as List<dynamic>? ?? [])
        .map((s) => ExpenseSplit.fromJson(s as Map<String, dynamic>))
        .toList(),
  );

  final String id;
  final String currency;
  final num amount;
  final String payerId;
  final String splitMethod;
  final List<ExpenseSplit> splits;
}

class Share {
  const Share({required this.memberId, required this.amount});

  final String memberId;
  final int amount;

  Map<String, dynamic> toJson() => {'memberId': memberId, 'amount': amount};
}

int _fnv1a32(String text) {
  var h = 0x811c9dc5;
  for (final byte in utf8.encode(text)) {
    h ^= byte;
    h = (h * 0x193 + ((h << 24) & 0xffffffff)) & 0xffffffff;
  }
  return h;
}

List<Share> apportion(Expense expense) {
  final splits = [...expense.splits]
    ..sort((a, b) => a.memberId.compareTo(b.memberId));
  if (expense.splitMethod == 'exact') {
    return [
      for (final s in splits)
        Share(memberId: s.memberId, amount: (s.value ?? 0).toInt()),
    ];
  }
  final weights = [
    for (final s in splits)
      BigInt.from(expense.splitMethod == 'equal' ? 1 : (s.value ?? 0).toInt()),
  ];
  final total = weights.fold(BigInt.zero, (sum, w) => sum + w);
  final amount = BigInt.from(expense.amount.toInt());
  final n = splits.length;
  final start = _fnv1a32(expense.id) % n;
  final floors = [for (final w in weights) amount * w ~/ total];
  final rests = [for (final w in weights) amount * w % total];
  final turns = [for (var i = 0; i < n; i++) (i - start + n) % n];
  var left = amount - floors.fold(BigInt.zero, (sum, f) => sum + f);
  final order = List.generate(n, (i) => i)
    ..sort((a, b) {
      final byRest = rests[b].compareTo(rests[a]);
      return byRest != 0 ? byRest : turns[a] - turns[b];
    });
  for (final i in order) {
    if (left == BigInt.zero) break;
    floors[i] += BigInt.one;
    left -= BigInt.one;
  }
  return [
    for (var i = 0; i < n; i++)
      Share(memberId: splits[i].memberId, amount: floors[i].toInt()),
  ];
}

class Repayment {
  const Repayment({
    required this.id,
    required this.currency,
    required this.amount,
    required this.fromId,
    required this.toId,
  });

  factory Repayment.fromJson(Map<String, dynamic> json) => Repayment(
    id: json['id'] as String,
    currency: json['currency'] as String,
    amount: json['amount'] as num,
    fromId: json['fromId'] as String,
    toId: json['toId'] as String,
  );

  final String id;
  final String currency;
  final num amount;
  final String fromId;
  final String toId;
}

class ValidationContext {
  const ValidationContext({
    required this.memberIds,
    required this.allowedCurrencies,
  });

  factory ValidationContext.fromJson(Map<String, dynamic> json) =>
      ValidationContext(
        memberIds: (json['memberIds'] as List<dynamic>? ?? []).cast<String>(),
        allowedCurrencies: (json['allowedCurrencies'] as List<dynamic>? ?? [])
            .cast<String>(),
      );

  final List<String> memberIds;
  final List<String> allowedCurrencies;
}

enum ExpenseError {
  currencyNotAllowed('CURRENCY_NOT_ALLOWED'),
  amountInvalid('AMOUNT_INVALID'),
  payerUnknown('PAYER_UNKNOWN'),
  splitMethodInvalid('SPLIT_METHOD_INVALID'),
  splitEmpty('SPLIT_EMPTY'),
  splitMemberUnknown('SPLIT_MEMBER_UNKNOWN'),
  splitMemberDuplicate('SPLIT_MEMBER_DUPLICATE'),
  splitValueInvalid('SPLIT_VALUE_INVALID'),
  splitSumMismatch('SPLIT_SUM_MISMATCH');

  const ExpenseError(this.code);

  final String code;
}

enum RepaymentError {
  currencyNotAllowed('CURRENCY_NOT_ALLOWED'),
  amountInvalid('AMOUNT_INVALID'),
  memberUnknown('MEMBER_UNKNOWN'),
  sameMember('SAME_MEMBER');

  const RepaymentError(this.code);

  final String code;
}

const int _maxSafeInteger = 9007199254740991;
const List<String> _splitMethods = ['equal', 'exact', 'percent', 'shares'];

bool _isIntIn(num? value, num min, num max) {
  if (value == null) return false;
  if (value is double &&
      (!value.isFinite || value != value.truncateToDouble())) {
    return false;
  }
  return value.abs() <= _maxSafeInteger && value >= min && value <= max;
}

bool _isAmount(num value) => _isIntIn(value, 1, maxAmount);

ExpenseError? validateExpense(Expense expense, ValidationContext context) {
  if (!context.allowedCurrencies.contains(expense.currency)) {
    return ExpenseError.currencyNotAllowed;
  }
  if (!_isAmount(expense.amount)) return ExpenseError.amountInvalid;
  if (!context.memberIds.contains(expense.payerId)) {
    return ExpenseError.payerUnknown;
  }
  if (!_splitMethods.contains(expense.splitMethod)) {
    return ExpenseError.splitMethodInvalid;
  }
  final splits = expense.splits;
  if (splits.isEmpty) return ExpenseError.splitEmpty;
  if (splits.any((s) => !context.memberIds.contains(s.memberId))) {
    return ExpenseError.splitMemberUnknown;
  }
  if (splits.map((s) => s.memberId).toSet().length != splits.length) {
    return ExpenseError.splitMemberDuplicate;
  }
  if (expense.splitMethod == 'equal') return null;
  final bool Function(num?) valid = switch (expense.splitMethod) {
    'exact' => (v) => _isIntIn(v, 0, maxAmount),
    'percent' => (v) => _isIntIn(v, 0, 10000),
    _ => (v) => _isIntIn(v, 1, _maxSafeInteger),
  };
  if (splits.any((s) => !valid(s.value))) return ExpenseError.splitValueInvalid;
  final sum = splits.fold<num>(0, (total, s) => total + s.value!);
  if (expense.splitMethod == 'exact' && sum != expense.amount) {
    return ExpenseError.splitSumMismatch;
  }
  if (expense.splitMethod == 'percent' && sum != 10000) {
    return ExpenseError.splitSumMismatch;
  }
  return null;
}

RepaymentError? validateRepayment(
  Repayment repayment,
  ValidationContext context,
) {
  if (!context.allowedCurrencies.contains(repayment.currency)) {
    return RepaymentError.currencyNotAllowed;
  }
  if (!_isAmount(repayment.amount)) return RepaymentError.amountInvalid;
  if (!context.memberIds.contains(repayment.fromId) ||
      !context.memberIds.contains(repayment.toId)) {
    return RepaymentError.memberUnknown;
  }
  if (repayment.fromId == repayment.toId) return RepaymentError.sameMember;
  return null;
}

List<String> suggestTravelCurrencies(
  List<String> countries,
  List<Currency> currencies,
  String? homeCurrency,
) {
  final out = <String>[];
  for (final country in countries) {
    final code = currencies
        .where((c) => c.countries.contains(country))
        .firstOrNull
        ?.code;
    if (code != null && code != homeCurrency && !out.contains(code)) {
      out.add(code);
    }
  }
  return out;
}

class SettleSettings {
  const SettleSettings({
    required this.homeCurrency,
    required this.travelCurrencies,
    required this.settlementCurrency,
    required this.rates,
  });

  factory SettleSettings.fromJson(Map<String, dynamic> json) => SettleSettings(
    homeCurrency: json['homeCurrency'] as String,
    travelCurrencies: (json['travelCurrencies'] as List<dynamic>? ?? [])
        .cast<String>(),
    settlementCurrency: json['settlementCurrency'] as String?,
    rates: (json['rates'] as Map<String, dynamic>? ?? {}).map(
      (code, rate) => MapEntry(code, rate as String),
    ),
  );

  final String homeCurrency;
  final List<String> travelCurrencies;
  final String? settlementCurrency;
  final Map<String, String> rates;
}

class Balance {
  const Balance({
    required this.memberId,
    required this.paid,
    required this.owed,
    required this.sent,
    required this.received,
    required this.net,
  });

  final String memberId;
  final int paid;
  final int owed;
  final int sent;
  final int received;
  final int net;

  Map<String, dynamic> toJson() => {
    'memberId': memberId,
    'paid': paid,
    'owed': owed,
    'sent': sent,
    'received': received,
    'net': net,
  };
}

class Transfer {
  const Transfer({
    required this.fromId,
    required this.toId,
    required this.amount,
  });

  final String fromId;
  final String toId;
  final int amount;

  Map<String, dynamic> toJson() => {
    'fromId': fromId,
    'toId': toId,
    'amount': amount,
  };
}

class CurrencySettlement {
  const CurrencySettlement({
    required this.currency,
    required this.balances,
    required this.transfers,
  });

  final String currency;
  final List<Balance> balances;
  final List<Transfer> transfers;

  bool get settled => transfers.isEmpty;

  Map<String, dynamic> toJson() => {
    'currency': currency,
    'balances': [for (final b in balances) b.toJson()],
    'transfers': [for (final t in transfers) t.toJson()],
    'settled': settled,
  };
}

class NetBalance {
  const NetBalance({required this.memberId, required this.net});

  final String memberId;
  final int net;

  Map<String, dynamic> toJson() => {'memberId': memberId, 'net': net};
}

class CombinedSettlement {
  const CombinedSettlement({
    required this.currency,
    required this.balances,
    required this.transfers,
  });

  final String currency;
  final List<NetBalance> balances;
  final List<Transfer> transfers;

  bool get settled => transfers.isEmpty;

  Map<String, dynamic> toJson() => {
    'currency': currency,
    'balances': [for (final b in balances) b.toJson()],
    'transfers': [for (final t in transfers) t.toJson()],
    'settled': settled,
  };
}

class Settlement {
  const Settlement({
    required this.byCurrency,
    required this.combined,
    required this.missingRates,
  });

  final List<CurrencySettlement> byCurrency;
  final CombinedSettlement? combined;
  final List<String> missingRates;

  bool get settled => byCurrency.every((c) => c.settled);

  Map<String, dynamic> toJson() => {
    'byCurrency': [for (final c in byCurrency) c.toJson()],
    'settled': settled,
    'combined': combined?.toJson(),
    'missingRates': missingRates,
  };
}

Settlement settle({
  required List<String> memberIds,
  required List<Expense> expenses,
  required List<Repayment> repayments,
  required List<Currency> currencies,
  required SettleSettings settings,
}) {
  final index = {for (var i = 0; i < memberIds.length; i++) memberIds[i]: i};
  int at(String id) =>
      index[id] ??
      (throw ArgumentError.value(id, 'memberId', 'UNKNOWN_MEMBER'));
  final sheets = <String, List<_Tally>>{};
  List<_Tally> sheet(String code) =>
      sheets.putIfAbsent(code, () => [for (final _ in memberIds) _Tally()]);
  for (final e in expenses) {
    final s = sheet(e.currency);
    s[at(e.payerId)].paid += e.amount.toInt();
    for (final share in apportion(e)) {
      s[at(share.memberId)].owed += share.amount;
    }
  }
  for (final r in repayments) {
    final s = sheet(r.currency);
    s[at(r.fromId)].sent += r.amount.toInt();
    s[at(r.toId)].received += r.amount.toInt();
  }

  final byCurrency = [
    for (final currency in _currencyOrder(sheets.keys.toSet(), settings))
      _settleCurrency(currency, memberIds, sheets[currency]!),
  ];

  final target = settings.settlementCurrency;
  if (target == null) {
    return Settlement(byCurrency: byCurrency, combined: null, missingRates: []);
  }
  int decimalsOf(String code) =>
      currencies.where((c) => c.code == code).firstOrNull?.decimals ??
      (throw ArgumentError.value(code, 'currency', 'UNKNOWN_CURRENCY'));
  final rates = {
    for (final c in byCurrency)
      c.currency: c.currency == target
          ? BigInt.from(100000000)
          : _parseRate(settings.rates[c.currency]),
  };
  final missingRates = [
    for (final c in byCurrency)
      if (rates[c.currency] == null) c.currency,
  ];
  if (missingRates.isNotEmpty) {
    return Settlement(
      byCurrency: byCurrency,
      combined: null,
      missingRates: missingRates,
    );
  }

  final denominator = BigInt.from(10).pow(10);
  final targetScale = BigInt.from(10).pow(decimalsOf(target));
  final exact = [for (final _ in memberIds) BigInt.zero];
  for (final c in byCurrency) {
    final factor =
        rates[c.currency]! *
        targetScale *
        BigInt.from(10).pow(2 - decimalsOf(c.currency));
    for (var i = 0; i < c.balances.length; i++) {
      exact[i] += BigInt.from(c.balances[i].net) * factor;
    }
  }
  final floors = [for (final x in exact) _floorDiv(x, denominator)];
  var carry = -floors.fold(BigInt.zero, (sum, f) => sum + f);
  final rests = [
    for (var i = 0; i < exact.length; i++) exact[i] - floors[i] * denominator,
  ];
  final order = List.generate(exact.length, (i) => i)
    ..sort((a, b) {
      final byRest = rests[b].compareTo(rests[a]);
      return byRest != 0 ? byRest : a - b;
    });
  for (final i in order) {
    if (carry <= BigInt.zero) break;
    floors[i] += BigInt.one;
    carry -= BigInt.one;
  }
  final nets = [for (final f in floors) f.toInt()];
  return Settlement(
    byCurrency: byCurrency,
    combined: CombinedSettlement(
      currency: target,
      balances: [
        for (var i = 0; i < memberIds.length; i++)
          NetBalance(memberId: memberIds[i], net: nets[i]),
      ],
      transfers: _simplify(memberIds, nets),
    ),
    missingRates: const [],
  );
}

class _Tally {
  int paid = 0;
  int owed = 0;
  int sent = 0;
  int received = 0;
}

CurrencySettlement _settleCurrency(
  String currency,
  List<String> memberIds,
  List<_Tally> tallies,
) {
  final balances = [
    for (var i = 0; i < memberIds.length; i++)
      Balance(
        memberId: memberIds[i],
        paid: tallies[i].paid,
        owed: tallies[i].owed,
        sent: tallies[i].sent,
        received: tallies[i].received,
        net:
            tallies[i].paid -
            tallies[i].owed +
            tallies[i].sent -
            tallies[i].received,
      ),
  ];
  return CurrencySettlement(
    currency: currency,
    balances: balances,
    transfers: _simplify(memberIds, [for (final b in balances) b.net]),
  );
}

final RegExp _rate = RegExp(r'^(0|[1-9]\d{0,11})(?:\.(\d{1,8}))?$');

BigInt? _parseRate(String? rate) {
  final m = rate == null ? null : _rate.firstMatch(rate);
  if (m == null) return null;
  final scaled = BigInt.parse(
    m.group(1)! + (m.group(2) ?? '').padRight(8, '0'),
  );
  return scaled > BigInt.zero ? scaled : null;
}

List<Transfer> _simplify(List<String> memberIds, List<int> nets) {
  final left = [...nets];
  final transfers = <Transfer>[];
  while (true) {
    var creditor = -1;
    var debtor = -1;
    for (var i = 0; i < left.length; i++) {
      final v = left[i];
      if (v > 0 && (creditor < 0 || v > left[creditor])) creditor = i;
      if (v < 0 && (debtor < 0 || v < left[debtor])) debtor = i;
    }
    if (creditor < 0 || debtor < 0) return transfers;
    final amount = min(left[creditor], -left[debtor]);
    transfers.add(
      Transfer(
        fromId: memberIds[debtor],
        toId: memberIds[creditor],
        amount: amount,
      ),
    );
    left[creditor] -= amount;
    left[debtor] += amount;
  }
}

List<String> _currencyOrder(Set<String> used, SettleSettings settings) {
  final ordered = <String>[];
  for (final c in [...settings.travelCurrencies, settings.homeCurrency]) {
    if (used.contains(c) && !ordered.contains(c)) ordered.add(c);
  }
  final rest = used.where((c) => !ordered.contains(c)).toList()..sort();
  return [...ordered, ...rest];
}

BigInt _floorDiv(BigInt a, BigInt b) {
  final q = a ~/ b;
  return a.remainder(b) != BigInt.zero && a.isNegative ? q - BigInt.one : q;
}
