/// 帳本（`GET /api/trips/:id/ledger`）：分帳設定、分帳成員、支出、還款、我的成員 id 與寫入權限；
/// 以及用戶端產生的 UUID 與送出一個帳本操作的描述。
library;

import 'dart:math';

import 'expense_settings.dart';
import 'split_core.dart';

bool _flag(Object? value) => value == true || value == 1;

/// 分攤方式：[wire] 是 API 與分帳核心的字串，[label] 是分段控制的名稱，
/// [summary] 是帳本列「N 人…」的說法。
enum SplitMethod {
  equal('equal', label: '均分', summary: '均分'),
  exact('exact', label: '金額', summary: '指定金額'),
  percent('percent', label: '比例', summary: '依比例'),
  shares('shares', label: '份數', summary: '依份數');

  const SplitMethod(this.wire, {required this.label, required this.summary});

  final String wire;
  final String label;
  final String summary;
}

/// 未知或缺漏的分攤方式當成均分，不 throw。
SplitMethod parseSplitMethod(String? raw) => SplitMethod.values.firstWhere(
  (m) => m.wire == raw,
  orElse: () => SplitMethod.equal,
);

/// 支出分類；未分類是 null。
enum ExpenseCategory {
  food('food', '餐飲'),
  transport('transport', '交通'),
  lodging('lodging', '住宿'),
  ticket('ticket', '門票'),
  shopping('shopping', '購物'),
  other('other', '其他');

  const ExpenseCategory(this.wire, this.label);

  final String wire;
  final String label;
}

/// 缺漏或空字串是未分類（null）；不認得的分類歸為「其他」，不 throw。
ExpenseCategory? parseExpenseCategory(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return ExpenseCategory.values.firstWhere(
    (c) => c.wire == raw,
    orElse: () => ExpenseCategory.other,
  );
}

class LedgerMember {
  const LedgerMember({
    required this.id,
    required this.name,
    this.userId,
    this.defaultIncluded = true,
    this.defaultShares = 1,
    this.sortOrder = 0,
    this.version = 0,
    this.json,
  });

  factory LedgerMember.fromJson(Map<String, dynamic> json) => LedgerMember(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    userId: json['userId'] as String?,
    defaultIncluded: !json.containsKey('defaultIncluded')
        ? true
        : _flag(json['defaultIncluded']),
    defaultShares: (json['defaultShares'] as num?)?.toInt() ?? 1,
    sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
    version: (json['version'] as num?)?.toInt() ?? 0,
    json: json,
  );

  final String id;
  final String name;
  final String? userId;
  final bool defaultIncluded;
  final int defaultShares;
  final int sortOrder;
  final int version;

  /// 這一筆的原始回應。
  final Map<String, dynamic>? json;
}

class LedgerExpense {
  const LedgerExpense({
    required this.id,
    required this.currency,
    required this.amount,
    required this.payerId,
    required this.splitMethod,
    required this.splits,
    this.title,
    this.date,
    this.category,
    this.note,
    this.createdBy,
    this.updatedBy,
    this.botName,
    this.updatedByBotName,
    this.createdAt,
    this.updatedAt,
    this.version = 0,
    this.json,
  });

  factory LedgerExpense.fromJson(Map<String, dynamic> json) {
    final bot = json['createdByBot'];
    final updatedBot = json['updatedByBot'];
    return LedgerExpense(
      id: json['id'] as String,
      currency: json['currency'] as String,
      amount: (json['amount'] as num).toInt(),
      payerId: json['payerId'] as String,
      splitMethod: parseSplitMethod(json['splitMethod'] as String?),
      splits: (json['splits'] as List<dynamic>? ?? [])
          .map((s) => ExpenseSplit.fromJson(s as Map<String, dynamic>))
          .toList(),
      title: json['title'] as String?,
      date: json['date'] as String?,
      category: parseExpenseCategory(json['category'] as String?),
      note: json['note'] as String?,
      createdBy: json['createdBy'] as String?,
      updatedBy: json['updatedBy'] as String?,
      botName: bot is Map ? bot['name'] as String? : null,
      updatedByBotName: updatedBot is Map
          ? updatedBot['name'] as String?
          : null,
      createdAt: json['createdAt'] as String?,
      updatedAt: json['updatedAt'] as String?,
      version: (json['version'] as num?)?.toInt() ?? 0,
      json: json,
    );
  }

  final String id;
  final String currency;
  final int amount;
  final String payerId;
  final SplitMethod splitMethod;
  final List<ExpenseSplit> splits;
  final String? title;
  final String? date;
  final ExpenseCategory? category;
  final String? note;
  final String? createdBy;
  final String? updatedBy;
  final String? botName;
  final String? updatedByBotName;
  final String? createdAt;
  final String? updatedAt;
  final int version;

  /// 這一筆的原始回應。
  final Map<String, dynamic>? json;

  Expense get core => Expense(
    id: id,
    currency: currency,
    amount: amount,
    payerId: payerId,
    splitMethod: splitMethod.wire,
    splits: splits,
  );
}

class LedgerRepayment {
  const LedgerRepayment({
    required this.id,
    required this.currency,
    required this.amount,
    required this.fromId,
    required this.toId,
    this.date,
    this.note,
    this.version = 0,
    this.json,
  });

  factory LedgerRepayment.fromJson(Map<String, dynamic> json) =>
      LedgerRepayment(
        id: json['id'] as String,
        currency: json['currency'] as String,
        amount: (json['amount'] as num).toInt(),
        fromId: json['fromId'] as String,
        toId: json['toId'] as String,
        date: json['date'] as String?,
        note: json['note'] as String?,
        version: (json['version'] as num?)?.toInt() ?? 0,
        json: json,
      );

  final String id;
  final String currency;
  final int amount;
  final String fromId;
  final String toId;
  final String? date;
  final String? note;
  final int version;

  /// 這一筆的原始回應。
  final Map<String, dynamic>? json;

  Repayment get core => Repayment(
    id: id,
    currency: currency,
    amount: amount,
    fromId: fromId,
    toId: toId,
  );
}

class ExpenseLedger {
  const ExpenseLedger({
    required this.tripId,
    required this.settings,
    required this.members,
    required this.expenses,
    this.repayments = const [],
    this.myMemberId,
    this.canWrite = false,
  });

  factory ExpenseLedger.fromJson(Map<String, dynamic> json) => ExpenseLedger(
    tripId: json['tripId'] as String,
    settings: ExpenseSettings.fromJson(
      (json['settings'] as Map<String, dynamic>?) ?? {'tripId': json['tripId']},
    ),
    members: (json['members'] as List<dynamic>? ?? [])
        .map((m) => LedgerMember.fromJson(m as Map<String, dynamic>))
        .toList(),
    expenses: (json['expenses'] as List<dynamic>? ?? [])
        .map((e) => LedgerExpense.fromJson(e as Map<String, dynamic>))
        .toList(),
    repayments: (json['repayments'] as List<dynamic>? ?? [])
        .map((r) => LedgerRepayment.fromJson(r as Map<String, dynamic>))
        .toList(),
    myMemberId: json['myMemberId'] as String?,
    canWrite: _flag(json['canWrite']),
  );

  final String tripId;
  final ExpenseSettings settings;
  final List<LedgerMember> members;
  final List<LedgerExpense> expenses;
  final List<LedgerRepayment> repayments;
  final String? myMemberId;
  final bool canWrite;
}

/// 分帳寫入的唯一判斷：帳本還沒讀到（角色未知）或伺服器沒明說可寫時都不給寫。
bool canWriteLedger(ExpenseLedger? ledger) => ledger?.canWrite == true;

/// 分帳資料的用戶端 id：以安全亂數產生的小寫 UUID v4。
String newClientId([Random? random]) {
  final source = random ?? Random.secure();
  final bytes = [for (var i = 0; i < 16; i++) source.nextInt(256)];
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

enum LedgerCollection {
  expenses(
    path: 'expenses',
    field: 'expenses',
    type: 'expense',
    fieldGroups: [
      {'amount', 'currency', 'splitMethod', 'splits'},
    ],
  ),
  members(path: 'expense-members', field: 'members', type: 'expenseMember'),
  repayments(
    path: 'repayments',
    field: 'repayments',
    type: 'repayment',
    fieldGroups: [
      {'amount', 'currency', 'fromId', 'toId'},
    ],
  );

  const LedgerCollection({
    required this.path,
    required this.field,
    required this.type,
    this.fieldGroups = const [],
  });

  final String path;
  final String field;
  final String type;

  /// 衝突時要一起選的欄位。
  final List<Set<String>> fieldGroups;
}

enum LedgerAction { put, patch, delete }

/// 對帳本送出的一個操作：依 id 新增（PUT）、只改送出的欄位（PATCH）或刪除。
class LedgerOp {
  const LedgerOp.put(this.collection, this.id, this.body)
    : action = LedgerAction.put,
      expectedVersion = null,
      seen = null,
      recheck = const {};

  const LedgerOp.patch(
    this.collection,
    this.id,
    int this.expectedVersion,
    this.body, {
    this.seen,
    this.recheck = const {},
  }) : action = LedgerAction.patch;

  const LedgerOp.delete(
    this.collection,
    this.id,
    int this.expectedVersion, {
    this.seen,
  }) : action = LedgerAction.delete,
       body = const {},
       recheck = const {};

  final LedgerCollection collection;
  final LedgerAction action;
  final String id;
  final int? expectedVersion;
  final Map<String, Object?> body;

  /// 操作當時畫面上那一筆的內容（帳本回應的原始欄位）；null 表示不知道。
  final Map<String, dynamic>? seen;

  /// 和 [seen] 相同也要送出比對的欄位。
  final Set<String> recheck;
}
