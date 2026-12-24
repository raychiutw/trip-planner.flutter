/// 衝突待處理裡分帳那幾筆的呈現：類型標籤、名稱、依幣別格式化的金額與分攤、被拒絕的原因。
library;

import '../../api/cache/cache_store.dart';
import '../../api/cache/flush_policy.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import 'expense_providers.dart' show kMemberInUseAlternative;

enum LedgerConflictEntity { expense, member, repayment }

class LedgerConflictGroup {
  const LedgerConflictGroup(this.label, this.mine, this.theirs);

  final String label;
  final List<String> mine;
  final List<String> theirs;
}

class LedgerConflictView {
  const LedgerConflictView({
    required this.tripId,
    required this.entity,
    required this.entityId,
    required this.title,
    this.theirsLabel = '對方的',
    this.groups = const [],
    this.autoMerged,
    this.summary,
    this.message,
    this.fixable = false,
  });

  final String tripId;
  final LedgerConflictEntity entity;
  final String entityId;
  final String title;

  /// 「小美的」；查不到最後修改的人時是「對方的」。
  final String theirsLabel;
  final List<LedgerConflictGroup> groups;
  final String? autoMerged;
  final String? summary;
  final String? message;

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

const _moneyFields = {'amount', 'currency', 'splitMethod', 'splits'};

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
  final body = <String, dynamic>{
    for (final e in (c.body is Map ? c.body as Map : const {}).entries)
      if (e.key != 'expectedVersion') e.key as String: e.value,
  };
  final base = c.base ?? const <String, dynamic>{};
  final mine = {...base, ...c.ours, ...body};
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

  List<String> moneyLines(Map<String, dynamic> f) => [
    for (final line in [
      money(f),
      if (entity == LedgerConflictEntity.expense) split(f),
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
        LedgerConflictEntity.repayment => [
          money(mine),
          if (mine['fromId'] != null && mine['toId'] != null)
            '${member(mine['fromId'])} → ${member(mine['toId'])}',
        ],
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
          LedgerConflictGroup('', const [
            '刪除這筆',
          ], lines.isEmpty ? const ['保留這筆'] : lines),
        ],
      );
    case ConflictKind.stale:
      final money = [
        for (final f in c.conflictFields)
          if (_moneyFields.contains(f)) f,
      ];
      final merged = autoMergedFields(c);
      return LedgerConflictView(
        tripId: tripId,
        entity: entity,
        entityId: entityId,
        title: title,
        theirsLabel: theirsLabel,
        groups: [
          if (money.isNotEmpty)
            LedgerConflictGroup(
              money.length > 1
                  ? '金額與分攤（一起選）'
                  : _fieldLabels[money.first] ?? money.first,
              moneyLines(mine),
              moneyLines(theirs),
            ),
          for (final f in c.conflictFields)
            if (!money.contains(f))
              LedgerConflictGroup(
                _fieldLabels[f] ?? f,
                [value(f, mine[f])],
                [value(f, theirs[f])],
              ),
        ],
        autoMerged: merged.isEmpty
            ? null
            : '${merged.map((f) => _fieldLabels[f] ?? f).join('、')}只有你改到，會自動合併。',
      );
  }
}

String _rejectionMessage(ConflictRecord c, Map<String, dynamic> fields) {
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
