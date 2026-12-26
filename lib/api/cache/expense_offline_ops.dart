import 'dart:math';

import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import 'cache_keys.dart';
import 'offline_op.dart';
import 'optimistic_patchers.dart' show withSeenVersion;

String ledgerCacheKey(String tripId) =>
    cacheKeyFor('GET', '/trips/${Uri.encodeComponent(tripId)}/ledger');

const _editableFields = {
  LedgerCollection.expenses: [
    'currency',
    'amount',
    'payerId',
    'splitMethod',
    'splits',
    'title',
    'date',
    'category',
    'note',
  ],
  LedgerCollection.members: [
    'name',
    'userId',
    'defaultIncluded',
    'defaultShares',
    'sortOrder',
  ],
  LedgerCollection.repayments: [
    'currency',
    'amount',
    'fromId',
    'toId',
    'date',
    'note',
  ],
};

Map<String, dynamic> _editable(
  LedgerCollection collection,
  Map<String, dynamic> row,
) => {
  for (final f in _editableFields[collection]!) f: row[f],
  'version': row['version'] ?? 0,
};

Map<String, dynamic> _body(Map<String, dynamic> args) => {
  for (final e in (args['body'] as Map? ?? const {}).entries)
    if (e.key != 'expectedVersion') e.key as String: e.value,
};

int _dateOrder(Object? a, Object? b) {
  if (a == b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return (a as String).compareTo(b as String);
}

List<Map<String, dynamic>> _rows(Map cached, LedgerCollection collection) => [
  for (final row in cached[collection.field] as List? ?? const [])
    (row as Map).cast<String, dynamic>(),
];

/// 依 id 寫入或移除帳本的一筆：PUT 只在 id 不存在時新增（同 api 的冪等建立），
/// PATCH 合併欄位，版本停在修改時看到的，DELETE 依 id 移除。重播多次結果相同。
Object? applyLedgerOp(
  LedgerCollection collection,
  LedgerAction action,
  Object? cached,
  Map<String, dynamic> args,
) {
  if (cached is! Map) return null;
  final id = args['id'] as String;
  final rows = _rows(cached, collection);
  final index = rows.indexWhere((row) => row['id'] == id);
  switch (action) {
    case LedgerAction.put:
      if (index >= 0) return cached;
      final row = <String, dynamic>{..._body(args), 'id': id, 'version': 1};
      if (collection == LedgerCollection.members) {
        final orders = [
          for (final r in rows) (r['sortOrder'] as num?)?.toInt() ?? 0,
        ];
        row.putIfAbsent(
          'sortOrder',
          () => orders.isEmpty ? 0 : orders.reduce(max) + 1,
        );
        row.putIfAbsent('defaultIncluded', () => true);
        row.putIfAbsent('defaultShares', () => 1);
        row.putIfAbsent('userId', () => null);
        rows.add(row);
      } else {
        final at = rows.indexWhere(
          (r) => _dateOrder(r['date'], row['date']) > 0,
        );
        rows.insert(at < 0 ? rows.length : at, row);
      }
    case LedgerAction.patch:
      if (index < 0) return cached;
      rows[index] = withSeenVersion({...rows[index], ..._body(args)}, args);
    case LedgerAction.delete:
      if (index < 0) return cached;
      rows.removeAt(index);
  }
  return {...cached.cast<String, dynamic>(), collection.field: rows};
}

Map<String, dynamic>? _pick(
  LedgerCollection collection,
  Object? snapshot,
  Map<String, dynamic> args,
) {
  if (snapshot is! Map) return null;
  final row = _rows(
    snapshot,
    collection,
  ).where((r) => r['id'] == args['id']).firstOrNull;
  return row == null ? null : _editable(collection, row);
}

bool _fitsAsExpense(Map<String, dynamic> row) {
  final {'amount': amount, 'splitMethod': method, 'splits': splits} = {
    'amount': null,
    'splitMethod': null,
    'splits': null,
    ...row,
  };
  if (amount is! num || method is! String || splits is! List) return true;
  final shares = [
    for (final s in splits) ExpenseSplit.fromJson((s as Map).cast()),
  ];
  final members = [for (final s in shares) s.memberId];
  final currency = '${row['currency']}';
  final error = validateExpense(
    Expense(
      id: '',
      currency: currency,
      amount: amount,
      payerId: members.firstOrNull ?? '',
      splitMethod: method,
      splits: shares,
    ),
    ValidationContext(memberIds: members, allowedCurrencies: [currency]),
  );
  return error != ExpenseError.splitValueInvalid &&
      error != ExpenseError.splitSumMismatch;
}

bool _fitsAsRepayment(Map<String, dynamic> row) =>
    row['fromId'] == null || row['fromId'] != row['toId'];

OfflineOpSpec _spec(LedgerCollection collection, LedgerAction action) =>
    OfflineOpSpec(
      type: '${collection.type}.${action.name}',
      cacheKey: ledgerCacheKey,
      keepWhenRejected: true,
      patch: (cached, args) => applyLedgerOp(collection, action, cached, args),
      rebase: action == LedgerAction.patch
          ? OfflineRebaseSpec(
              refetch: (tripId) => (path: '/trips/$tripId/ledger', query: null),
              pick: (snapshot, args) => _pick(collection, snapshot, args),
              ours: _body,
              fieldGroups: collection.fieldGroups,
              sameScreen: collection == LedgerCollection.expenses
                  ? const [
                      {'splitMethod', 'splits'},
                    ]
                  : const [],
              fits: switch (collection) {
                LedgerCollection.expenses => _fitsAsExpense,
                LedgerCollection.repayments => _fitsAsRepayment,
                LedgerCollection.members => null,
              },
              fieldsKey: 'body',
            )
          : null,
      pick: action == LedgerAction.delete
          ? (snapshot, args) => _pick(collection, snapshot, args)
          : null,
    );

abstract final class ExpenseOfflineOps {
  static final Map<(LedgerCollection, LedgerAction), OfflineOpSpec> _byOp = {
    for (final collection in LedgerCollection.values)
      for (final action in LedgerAction.values)
        (collection, action): _spec(collection, action),
  };

  static List<OfflineOpSpec> get specs => _byOp.values.toList();

  /// 送出 [op] 用的離線操作：args 帶 id、只含改到欄位的 body 與 expectedVersion。
  static OfflineOp forOp(String tripId, LedgerOp op) => OfflineOp(
    _byOp[(op.collection, op.action)]!,
    tripId,
    {'id': op.id, 'body': op.body, 'expectedVersion': ?op.expectedVersion},
    seen: switch (op.seen) {
      null => null,
      final row => _editable(
        op.collection,
        row,
      )..removeWhere((f, _) => op.recheck.contains(f)),
    },
  );
}
