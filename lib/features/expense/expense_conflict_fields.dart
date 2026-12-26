/// 分帳資料逐欄的內容，供衝突的三方比對使用。
library;

import '../../models/expense_ledger.dart';
import 'expense_conflict_view.dart';

/// [view] 那一筆在帳本上目前的內容；已不在時是 null。
Map<String, dynamic>? currentLedgerFields(
  LedgerConflictView view,
  ExpenseLedger ledger,
) => switch (view.entity) {
  LedgerConflictEntity.expense => switch (ledger.expenses
      .where((e) => e.id == view.entityId)
      .firstOrNull) {
    null => null,
    final e => {
      'currency': e.currency,
      'amount': e.amount,
      'payerId': e.payerId,
      'splitMethod': e.splitMethod.wire,
      'splits': _splits([
        for (final s in e.splits) {'memberId': s.memberId, 'value': s.value},
      ]),
      'title': e.title,
      'date': e.date,
      'category': e.category?.wire,
      'note': e.note,
    },
  },
  LedgerConflictEntity.member => switch (ledger.members
      .where((m) => m.id == view.entityId)
      .firstOrNull) {
    null => null,
    final m => {
      'name': m.name,
      'userId': m.userId,
      'defaultIncluded': m.defaultIncluded,
      'defaultShares': m.defaultShares,
      'sortOrder': m.sortOrder,
    },
  },
  LedgerConflictEntity.repayment => switch (ledger.repayments
      .where((r) => r.id == view.entityId)
      .firstOrNull) {
    null => null,
    final r => {
      'currency': r.currency,
      'amount': r.amount,
      'fromId': r.fromId,
      'toId': r.toId,
      'date': r.date,
      'note': r.note,
    },
  },
};

/// 分攤與布林值換成和 [currentLedgerFields] 相同的寫法，才能逐欄比對。
Map<String, dynamic> comparableLedgerFields(Map<String, dynamic> fields) => {
  for (final MapEntry(:key, :value) in fields.entries)
    key: switch (key) {
      'splits' when value is List => _splits(value),
      'defaultIncluded' => value == true || value == 1,
      _ => value,
    },
};

List<Map<String, dynamic>> _splits(List<dynamic> splits) => [
  for (final s in splits.cast<Map<dynamic, dynamic>>())
    {'memberId': s['memberId'], 'value': ?s['value']},
];
