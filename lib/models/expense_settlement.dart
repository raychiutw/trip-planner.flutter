/// 帳本的結算：以分帳核心在本機算（含尚未送出的支出與還款），以及首頁「我的收支」、
/// 建議轉帳與這趟總花費的呈現資料。
library;

import 'expense_draft.dart' show formatMoney;
import 'expense_ledger.dart';
import 'expense_settings.dart';
import 'split_core.dart';

class CurrencyTransfer {
  const CurrencyTransfer({
    required this.currency,
    required this.fromId,
    required this.toId,
    required this.amount,
  });

  final String currency;
  final String fromId;
  final String toId;
  final int amount;
}

class CurrencyAmount {
  const CurrencyAmount(this.currency, this.amount);

  final String currency;
  final int amount;
}

class MyPosition {
  const MyPosition({required this.byCurrency, required this.combined});

  final List<CurrencyAmount> byCurrency;
  final CurrencyAmount? combined;
}

List<String> _memberIds(ExpenseLedger ledger) {
  final ids = [for (final m in ledger.members) m.id];
  void add(String id) {
    if (!ids.contains(id)) ids.add(id);
  }

  for (final e in ledger.expenses) {
    add(e.payerId);
    for (final s in e.splits) {
      add(s.memberId);
    }
  }
  for (final r in ledger.repayments) {
    add(r.fromId);
    add(r.toId);
  }
  return ids;
}

/// 帳本目前的結算；幣別清單缺了用到的幣別時只分開算，不合併。
Settlement ledgerSettlement(ExpenseLedger ledger, List<Currency> currencies) {
  final settings = ledger.settings;
  final target = settings.settlementCurrency;
  final used = {
    for (final e in ledger.expenses) e.currency,
    for (final r in ledger.repayments) r.currency,
    ?target,
  };
  final known = used.every((code) => currencies.any((c) => c.code == code));
  return settle(
    memberIds: _memberIds(ledger),
    expenses: [for (final e in ledger.expenses) e.core],
    repayments: [for (final r in ledger.repayments) r.core],
    currencies: currencies,
    settings: SettleSettings(
      homeCurrency: settings.homeCurrency,
      travelCurrencies: settings.travelCurrencies,
      settlementCurrency: known ? target : null,
      rates: settings.rates,
    ),
  );
}

/// [memberId] 在各幣別的淨額（正數應收、負數應付）與合併後的約略值。
MyPosition myPosition(Settlement settlement, String memberId) {
  final combined = settlement.combined;
  return MyPosition(
    byCurrency: [
      for (final c in settlement.byCurrency)
        CurrencyAmount(
          c.currency,
          c.balances.where((b) => b.memberId == memberId).firstOrNull?.net ?? 0,
        ),
    ],
    combined: combined == null
        ? null
        : CurrencyAmount(
            combined.currency,
            combined.balances
                    .where((b) => b.memberId == memberId)
                    .firstOrNull
                    ?.net ??
                0,
          ),
  );
}

/// 各幣別的建議轉帳；給了 [memberId] 時只留他付或他收的。
List<CurrencyTransfer> transfersFor(Settlement settlement, String? memberId) =>
    [
      for (final c in settlement.byCurrency)
        for (final t in c.transfers)
          if (memberId == null || t.fromId == memberId || t.toId == memberId)
            CurrencyTransfer(
              currency: c.currency,
              fromId: t.fromId,
              toId: t.toId,
              amount: t.amount,
            ),
    ];

/// 各幣別支出合計，依旅行幣別、本國幣別、其他（依代碼）的順序。
List<CurrencyAmount> totalSpend(ExpenseLedger ledger) {
  final totals = <String, int>{};
  for (final e in ledger.expenses) {
    totals.update(e.currency, (v) => v + e.amount, ifAbsent: () => e.amount);
  }
  final order = [
    ...ledger.settings.travelCurrencies,
    ledger.settings.homeCurrency,
  ];
  int rank(String code) {
    final i = order.indexOf(code);
    return i < 0 ? order.length : i;
  }

  final codes = totals.keys.toList()
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.compareTo(b);
    });
  return [for (final code in codes) CurrencyAmount(code, totals[code]!)];
}

String tripSpentText(ExpenseLedger ledger, List<Currency> currencies) {
  final totals = totalSpend(ledger);
  if (totals.isEmpty) {
    return formatMoney(0, ledger.settings.homeCurrency, currencies);
  }
  final first = formatMoney(
    totals.first.amount,
    totals.first.currency,
    currencies,
  );
  return totals.length == 1 ? first : '$first 等';
}

class MySpending {
  const MySpending(this.currency, {required this.paid, required this.share});

  final String currency;
  final int paid;
  final int share;
}

List<MySpending> mySpending(ExpenseLedger ledger, String memberId) {
  final paid = <String, int>{};
  final share = <String, int>{};
  for (final e in ledger.expenses) {
    final mine = e.payerId == memberId ? e.amount : 0;
    final part =
        apportion(
          e.core,
        ).where((s) => s.memberId == memberId).firstOrNull?.amount ??
        0;
    if (mine == 0 && part == 0) continue;
    paid.update(e.currency, (v) => v + mine, ifAbsent: () => mine);
    share.update(e.currency, (v) => v + part, ifAbsent: () => part);
  }
  final order = [
    for (final t in totalSpend(ledger))
      if (paid.containsKey(t.currency)) t.currency,
  ];
  return [
    for (final code in order)
      MySpending(code, paid: paid[code]!, share: share[code]!),
  ];
}

final RegExp _rate = RegExp(r'^(0|[1-9]\d{0,11})(?:\.(\d{1,8}))?$');

/// 匯率：大於 0 的十進位數字，整數最多 12 位、小數最多 8 位（同分帳核心）。
bool rateValid(String text) {
  final trimmed = text.trim();
  return _rate.hasMatch(trimmed) && double.parse(trimmed) > 0;
}

/// 存結算幣別與匯率的 PATCH：只留這趟行程的幣別、不含結算幣別本身與空白或不合格的值。
Map<String, Object?> settlementRatesPatch(
  ExpenseSettings settings,
  String target,
  Map<String, String> rates,
) {
  final codes = {...settings.travelCurrencies, settings.homeCurrency};
  return {
    'expectedVersion': settings.version,
    'settlementCurrency': target,
    'rates': {
      for (final MapEntry(:key, :value) in rates.entries)
        if (key != target && codes.contains(key) && rateValid(value))
          key: value.trim(),
    },
  };
}
