/// 衝突待處理裡分帳那幾筆的呈現：類型標籤、名稱、依幣別格式化的金額與分攤、被拒絕的原因。
library;

import 'package:flutter/foundation.dart' show mapEquals;

import '../../api/api_error.dart'
    show dataNotFound, permissionDenied, staleEntry;
import '../../api/cache/cache_store.dart';
import '../../api/cache/rebase_merge.dart' show sameValue;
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

/// 分帳欄位的名稱。
String ledgerFieldLabel(String field) => _fieldLabels[field] ?? field;

bool _isGrouped(LedgerConflictEntity entity, String field) =>
    entity.collection.fieldGroups.any((group) => group.contains(field));

/// 要一起選的欄位、名稱，以及雙方的內容。
typedef LedgerFieldGroup = ({
  List<String> fields,
  String name,
  List<String> mine,
  List<String> theirs,
});

/// [fields] 裡要一起選的排在前面合成一組，其餘各自一組。
List<LedgerFieldGroup> describeLedgerFields(
  LedgerConflictEntity entity,
  Iterable<String> fields, {
  required Map<String, dynamic> mine,
  required Map<String, dynamic> theirs,
  required ExpenseLedger? ledger,
  required List<Currency> currencies,
}) {
  final text = _LedgerText(entity, ledger, currencies);
  return [
    for (final group in entity.collection.fieldGroups)
      if (fields.where(group.contains).toList() case final together
          when together.isNotEmpty)
        (
          fields: together,
          name: together.length == 1
              ? ledgerFieldLabel(together.first)
              : entity == LedgerConflictEntity.repayment
              ? '金額與付錢、收錢的人'
              : '金額與分攤',
          mine: text.moneyLines(mine),
          theirs: text.moneyLines(theirs),
        ),
    for (final f in fields)
      if (!_isGrouped(entity, f))
        (
          fields: [f],
          name: ledgerFieldLabel(f),
          mine: [text.value(f, mine[f])],
          theirs: [text.value(f, theirs[f])],
        ),
  ];
}

/// 一筆分帳資料的欄位顯示成文字。
class _LedgerText {
  const _LedgerText(this._entity, this._ledger, this._currencies);

  final LedgerConflictEntity _entity;
  final ExpenseLedger? _ledger;
  final List<Currency> _currencies;

  String member(Object? id) => id is String
      ? (_ledger?.members.where((x) => x.id == id).firstOrNull?.name ??
            '已刪除的成員')
      : '';
  String money(Map<String, dynamic> f) {
    final amount = f['amount'];
    final currency = f['currency'];
    return amount is num && currency is String
        ? formatMoney(amount.toInt(), currency, _currencies)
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

  /// 每個分攤的人，以及他的份數、比例或金額。
  String shares(Map<String, dynamic> f) {
    final splits = f['splits'];
    if (splits is! List) return '';
    String share(Object? value) => switch (f['splitMethod']) {
      _ when value is! num => '',
      'exact' => ' ${money({...f, 'amount': value})}',
      'percent' => ' ${percentText(value.toInt())}%',
      'shares' => ' $value 份',
      _ => '',
    };
    return [
      for (final s in splits.whereType<Map<dynamic, dynamic>>())
        '${member(s['memberId'])}${share(s['value'])}',
    ].join('、');
  }

  List<String> moneyLines(Map<String, dynamic> f) => [
    for (final line in [
      money(f),
      if (_entity == LedgerConflictEntity.expense) split(f),
      if (_entity == LedgerConflictEntity.repayment) parties(f),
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
}

/// 分帳衝突所屬的行程；不是分帳路徑時是 null。
String? ledgerConflictTripId(ConflictRecord c) {
  final id = _path.firstMatch(c.path)?.group(1);
  return id == null ? null : Uri.decodeComponent(id);
}

/// 較早輸入的 [fields] 沒有採用時的說明；不是分帳的紀錄時是 null。
String? notAdoptedMessage(ConflictRecord c, List<String> fields) {
  final view = describeLedgerConflict(c, null, const []);
  if (view == null) return null;
  final labels = fields.map(ledgerFieldLabel).join('、');
  return '「${view.title}」較早改的$labels沒有採用，以你最後存的內容為準。';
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
  final text = _LedgerText(entity, ledger, currencies);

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
          text.money(mine),
          if (mine['payerId'] != null) '${text.member(mine['payerId'])}付',
          text.split(mine),
        ],
        LedgerConflictEntity.repayment => [
          text.money(mine),
          text.parties(mine),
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
            !(c.errorCode == dataNotFound && c.method != 'PUT'),
      );
    case ConflictKind.deleteStale:
      final changed = [
        for (final f in _fieldLabels.keys)
          if (theirs.containsKey(f) && '${theirs[f]}' != '${base[f]}') f,
      ];
      final lines = entity != LedgerConflictEntity.member
          ? [
              if (base.isEmpty)
                ...text.moneyLines(theirs)
              else if (changed.contains('amount') ||
                  changed.contains('currency'))
                '${text.money(base)} → ${text.money(theirs)}',
              if (entity == LedgerConflictEntity.expense &&
                  _isSplitDifferent(base, theirs))
                '分攤：${text.split(theirs)}，${text.shares(theirs)}',
              if (base.isNotEmpty)
                for (final f in changed)
                  if (!const {
                    'amount',
                    'currency',
                    'splitMethod',
                    'splits',
                  }.contains(f))
                    '${_fieldLabels[f]}：${text.value(f, theirs[f])}',
            ]
          : [
              for (final f in changed)
                '${_fieldLabels[f]}：${text.value(f, theirs[f])}',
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
          for (final group in describeLedgerFields(
            entity,
            c.conflictFields,
            mine: mine,
            theirs: theirs,
            ledger: ledger,
            currencies: currencies,
          )) ...[
            ConflictGroup(
              group.fields.length > 1 ? '${group.name}（一起選）' : group.name,
              group.mine,
              group.theirs,
            ),
            if (entity == LedgerConflictEntity.expense &&
                _isGrouped(entity, group.fields.first) &&
                _isSplitDifferent(mine, theirs))
              ConflictGroup('每人', [text.shares(mine)], [text.shares(theirs)]),
          ],
        ],
        autoMerged: autoMergedMessage(c.autoMergedFields.map(ledgerFieldLabel)),
      );
  }
}

bool _isSplitDifferent(Map<String, dynamic> a, Map<String, dynamic> b) {
  Map<Object?, Object?>? sharesOf(Object? splits) => splits is List
      ? {
          for (final s in splits.whereType<Map<dynamic, dynamic>>())
            s['memberId']: s['value'],
        }
      : null;
  final mine = sharesOf(a['splits']);
  final theirs = sharesOf(b['splits']);
  return mine != null &&
      theirs != null &&
      !(sameValue(a['splitMethod'], b['splitMethod']) &&
          mapEquals(mine, theirs));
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
    case dataNotFound:
      return c.method == 'PUT'
          ? '這趟行程或這筆已不存在，這筆沒有存進去。'
          : '這筆已被別人刪除，這次的修改沒有存進去。';
    case 'EXPENSE_MEMBER_IN_USE':
      return '這位分帳成員已被支出或還款引用，不能刪除。$kMemberInUseAlternative';
    case 'EXPENSE_MEMBER_USER_TAKEN':
      return '這個帳號已對應到其他分帳成員，這次的修改沒有存進去。';
    case staleEntry:
      return '這筆在你離線時被別人改過，這次的變更沒有存進去。';
    default:
      return '伺服器不接受這筆變更，沒有存進去。修正後再送出，或捨棄這筆。';
  }
}
