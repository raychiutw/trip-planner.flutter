/// 衝突待處理裡分帳那幾筆的呈現：類型標籤、名稱、依幣別格式化的金額與分攤、被拒絕的原因。
library;

import '../../api/api_error.dart' show permissionDenied;
import '../../api/cache/cache_store.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../offline/conflict_view.dart';
import 'expense_providers.dart' show kMemberInUseAlternative;

enum LedgerConflictEntity {
  expense(LedgerCollection.expenses),
  member(LedgerCollection.members),
  repayment(LedgerCollection.repayments);

  const LedgerConflictEntity(this.collection);

  final LedgerCollection collection;
}

/// 分帳衝突的呈現內容，另帶打開編輯修正需要的對象。
class LedgerConflictView extends ConflictView {
  const LedgerConflictView({
    required this.tripId,
    required this.entity,
    required this.entityId,
    required super.title,
    super.theirsLabel,
    super.groups,
    super.autoMerged,
    super.summary,
    super.message,
    this.fixable = false,
  }) : super(summaryCaption: '你離線時記的');

  final String tripId;
  final LedgerConflictEntity entity;
  final String entityId;

  /// 被拒絕的新增或修改可以打開編輯修正。
  final bool fixable;
}

final _path = RegExp(
  r'^/trips/([^/]+)/(expenses|expense-members|repayments)/([^/?]+)',
);

const _untitled = {
  LedgerConflictEntity.expense: '未命名支出',
  LedgerConflictEntity.member: '未命名成員',
  LedgerConflictEntity.repayment: '還款',
};

const _fieldLabels = {
  'title': '名稱',
  'date': '日期',
  'category': '分類',
  'note': '備註',
  'payerId': '付款人',
  'name': '名字',
  'userId': '對應帳號',
  'defaultIncluded': '新支出預設包含',
  'defaultShares': '預設份數',
  'sortOrder': '順序',
  'fromId': '付錢的人',
  'toId': '收錢的人',
  'amount': '金額',
  'currency': '幣別',
  'splitMethod': '分攤方式',
  'splits': '分攤',
};

String _labelOf(String field) => _fieldLabels[field] ?? field;

bool _isGrouped(LedgerConflictEntity entity, String field) =>
    entity.collection.fieldGroups.any((group) => group.contains(field));

/// 要一起選的欄位排在前面合成一組，其餘各自一組。
List<List<String>> conflictFieldGroups(
  LedgerConflictEntity entity,
  Iterable<String> fields,
) => [
  for (final group in entity.collection.fieldGroups)
    if (fields.any(group.contains)) fields.where(group.contains).toList(),
  for (final f in fields)
    if (!_isGrouped(entity, f)) [f],
];

/// 分帳衝突所屬的行程；不是分帳路徑時是 null。
String? ledgerConflictTripId(ConflictRecord c) {
  final id = _path.firstMatch(c.path)?.group(1);
  return id == null ? null : Uri.decodeComponent(id);
}

/// 分帳路徑（`/trips/:id/(expenses|expense-members|repayments)/:id`）的衝突才有值。
LedgerConflictView? describeLedgerConflict(
  ConflictRecord c,
  ExpenseLedger? ledger,
  List<Currency> currencies,
) {
  final m = _path.firstMatch(c.path);
  if (m == null) return null;
  final entity = switch (m.group(2)) {
    'expenses' => LedgerConflictEntity.expense,
    'repayments' => LedgerConflictEntity.repayment,
    _ => LedgerConflictEntity.member,
  };
  final base = c.base ?? const <String, dynamic>{};
  final mine = {...base, ...c.ours, ...c.sentFields};
  final theirs = c.theirs;
  String member(Object? id) => id is String
      ? (ledger?.members.where((x) => x.id == id).firstOrNull?.name ?? '已刪除的成員')
      : '';
  String money(Map<String, dynamic> f) {
    final amount = f['amount'];
    final currency = f['currency'];
    return amount is num && currency is String
        ? formatMoney(amount.toInt(), currency, currencies)
        : '';
  }

  String split(Map<String, dynamic> f) {
    final method = f['splitMethod'];
    final splits = f['splits'];
    return method is String
        ? splitSummaryOf(
            parseSplitMethod(method),
            splits is List ? splits.length : 0,
          )
        : '';
  }

  String parties(Map<String, dynamic> f) =>
      f['fromId'] == null || f['toId'] == null
      ? ''
      : '${member(f['fromId'])} → ${member(f['toId'])}';

  List<String> moneyLines(Map<String, dynamic> f) => [
    for (final line in [
      money(f),
      if (entity == LedgerConflictEntity.expense) split(f),
      if (entity == LedgerConflictEntity.repayment) parties(f),
    ])
      if (line.isNotEmpty) line,
  ];
  String value(String field, Object? v) {
    if (v == null || v == '') return '（空白）';
    if (field == 'category' && v is String) {
      return parseExpenseCategory(v)?.label ?? v;
    }
    if (field == 'payerId' || field == 'fromId' || field == 'toId') {
      return member(v);
    }
    if (v is bool) return v ? '是' : '否';
    return '$v';
  }

  final nameKey = entity == LedgerConflictEntity.member ? 'name' : 'title';
  String? titleOf(Map<String, dynamic> f) {
    final v = f[nameKey];
    return v is String && v.isNotEmpty ? v : null;
  }

  final entityId = Uri.decodeComponent(m.group(3)!);
  final current = switch (entity) {
    LedgerConflictEntity.expense =>
      ledger?.expenses.where((e) => e.id == entityId).firstOrNull?.title,
    LedgerConflictEntity.member =>
      ledger?.members.where((e) => e.id == entityId).firstOrNull?.name,
    LedgerConflictEntity.repayment => null,
  };
  final title =
      (c.kind == ConflictKind.deleteStale ? titleOf(theirs) : titleOf(mine)) ??
      titleOf(theirs) ??
      titleOf(base) ??
      current ??
      _untitled[entity]!;
  final tripId = Uri.decodeComponent(m.group(1)!);

  final currentExpense = entity == LedgerConflictEntity.expense
      ? ledger?.expenses.where((e) => e.id == entityId).firstOrNull
      : null;
  final updatedBy = theirs['updatedBy'] ?? currentExpense?.updatedBy;
  final updater = updatedBy == null
      ? null
      : ledger?.members
            .where((x) => x.userId == updatedBy && x.id != ledger.myMemberId)
            .firstOrNull
            ?.name;
  final theirsLabel = updater == null ? '對方的' : '$updater的';

  switch (c.kind) {
    case ConflictKind.rejected:
      final summary = switch (entity) {
        LedgerConflictEntity.expense => [
          money(mine),
          if (mine['payerId'] != null) '${member(mine['payerId'])}付',
          split(mine),
        ],
        LedgerConflictEntity.repayment => [money(mine), parties(mine)],
        LedgerConflictEntity.member => <String>[],
      }.where((s) => s.isNotEmpty).join(' · ');
      return LedgerConflictView(
        tripId: tripId,
        entity: entity,
        entityId: entityId,
        title: title,
        summary: summary.isEmpty ? null : summary,
        message: _rejectionMessage(c, mine),
        fixable:
            c.method != 'DELETE' &&
            !(c.errorCode == 'DATA_NOT_FOUND' && c.method != 'PUT'),
      );
    case ConflictKind.deleteStale:
      final changed = [
        for (final f in _fieldLabels.keys)
          if (theirs.containsKey(f) && '${theirs[f]}' != '${base[f]}') f,
      ];
      final lines = entity != LedgerConflictEntity.member
          ? moneyLines(theirs)
          : [
              for (final f in changed)
                '${_fieldLabels[f]}：${value(f, theirs[f])}',
            ];
      return LedgerConflictView(
        tripId: tripId,
        entity: entity,
        entityId: entityId,
        title: title,
        theirsLabel: theirsLabel,
        groups: [
          ConflictGroup('', const [
            '刪除這筆',
          ], lines.isEmpty ? const ['保留這筆'] : lines),
        ],
      );
    case ConflictKind.stale:
      return LedgerConflictView(
        tripId: tripId,
        entity: entity,
        entityId: entityId,
        title: title,
        theirsLabel: theirsLabel,
        groups: [
          for (final fields in conflictFieldGroups(entity, c.conflictFields))
            if (_isGrouped(entity, fields.first))
              ConflictGroup(
                fields.length == 1
                    ? _labelOf(fields.first)
                    : entity == LedgerConflictEntity.repayment
                    ? '金額與付錢、收錢的人（一起選）'
                    : '金額與分攤（一起選）',
                moneyLines(mine),
                moneyLines(theirs),
              )
            else
              ConflictGroup(
                _labelOf(fields.first),
                [value(fields.first, mine[fields.first])],
                [value(fields.first, theirs[fields.first])],
              ),
        ],
        autoMerged: autoMergedMessage(c.autoMergedFields.map(_labelOf)),
      );
  }
}

String _rejectionMessage(ConflictRecord c, Map<String, dynamic> fields) {
  if (c.errorCode == permissionDenied) return conflictPermissionMessage;
  switch (c.reason ?? c.errorCode) {
    case 'CURRENCY_NOT_ALLOWED':
      return '幣別「${fields['currency'] ?? ''}」已不在這趟行程的旅行幣別裡，'
          '這筆沒有存進去。修正後再送出，或捨棄這筆。';
    case 'PAYER_UNKNOWN':
    case 'SPLIT_MEMBER_UNKNOWN':
    case 'MEMBER_UNKNOWN':
      return '引用的分帳成員已被刪除，這筆沒有存進去。修正後再送出，或捨棄這筆。';
    case 'DATA_NOT_FOUND':
      return c.method == 'PUT'
          ? '這趟行程或這筆已不存在，這筆沒有存進去。'
          : '這筆已被別人刪除，這次的修改沒有存進去。';
    case 'EXPENSE_MEMBER_IN_USE':
      return '這位分帳成員已被支出或還款引用，不能刪除。$kMemberInUseAlternative';
    case 'EXPENSE_MEMBER_USER_TAKEN':
      return '這個帳號已對應到其他分帳成員，這次的修改沒有存進去。';
    case 'STALE_ENTRY':
      return '這筆在你離線時被別人改過，這次的變更沒有存進去。';
    default:
      return '伺服器不接受這筆變更，沒有存進去。修正後再送出，或捨棄這筆。';
  }
}
