/// PROTOTYPE（#1767，丟棄式）：「存取權杖」與「已連結的應用」的假資料與詞彙。
///
/// 不接 API、不落地；全部存在記憶體，重開就回到初始狀態。
/// 詞彙依 trip-planner `GLOSSARY.md`「第三方存取」與 ADR-0014。
library;

import 'dart:math';

/// 存取範圍（scope）。預設只勾 [tripsRead]。
enum ProtoScope {
  tripsRead('trips:read', '讀取行程', '查看行程、停留點、筆記與交通'),
  tripsWrite('trips:write', '編輯行程', '新增與修改停留點、筆記、交通'),
  tripsDelete('trips:delete', '刪除行程內容', '刪除停留點、整天或整個行程，無法復原'),
  tripsManage('trips:manage', '管理行程', '管理成員與分享連結'),
  favoritesRead('favorites:read', '讀取收藏', '查看收藏的地點'),
  favoritesWrite('favorites:write', '編輯收藏', '新增與移除收藏的地點');

  const ProtoScope(this.wire, this.label, this.detail);

  final String wire;
  final String label;
  final String detail;

  /// 寫入類範圍：群組 bot 情境要額外警告。
  bool get isWrite => this != tripsRead && this != favoritesRead;
}

class ProtoTrip {
  const ProtoTrip(this.id, this.name, this.role);
  final String id;
  final String name;

  /// 使用者在這個行程的成員角色（owner／member／viewer）。
  final String role;
}

const protoTrips = [
  ProtoTrip('t1', '沖繩五日自駕', 'owner'),
  ProtoTrip('t2', '京都賞楓', 'member'),
  ProtoTrip('t3', '首爾週末', 'viewer'),
  ProtoTrip('t4', '花蓮家族旅行', 'owner'),
];

String protoRoleLabel(String role) => switch (role) {
  'owner' => '擁有者',
  'member' => '成員',
  _ => '檢視者',
};

/// 存取權杖：列表只看得到名稱、前綴與後四碼，明文只在建立當下出現一次。
class ProtoToken {
  ProtoToken({
    required this.id,
    required this.name,
    required this.scopes,
    required this.tripIds,
    required this.createdAt,
    required this.expiresAt,
    required this.lastFour,
    this.lastUsedAt,
    this.forGroupBot = false,
  });

  final String id;
  final String name;
  final Set<ProtoScope> scopes;

  /// null＝全部行程（每次請求即時判定，含之後新建或加入的）。
  final Set<String>? tripIds;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? lastUsedAt;
  final String lastFour;
  final bool forGroupBot;

  bool get isExpired => expiresAt.isBefore(DateTime.now());
  int get daysLeft => expiresAt.difference(DateTime.now()).inDays;
  bool get expiresSoon => !isExpired && daysLeft <= 7;
  String get maskedValue => 'tpat_••••$lastFour';
}

/// 已連結的應用：透過 OAuth 同意畫面（只在 web）授權過的 MCP client。
class ProtoLinkedApp {
  const ProtoLinkedApp({
    required this.clientId,
    required this.name,
    required this.host,
    required this.scopes,
    required this.tripIds,
    required this.grantedAt,
    this.lastUsedAt,
  });

  final String clientId;
  final String name;

  /// CIMD client_id 的網域，讓使用者辨識來源。
  final String host;
  final Set<ProtoScope> scopes;
  final Set<String>? tripIds;
  final DateTime grantedAt;
  final DateTime? lastUsedAt;
}

DateTime _ago({int days = 0, int hours = 0}) =>
    DateTime.now().subtract(Duration(days: days, hours: hours));
DateTime _later(int days) => DateTime.now().add(Duration(days: days));

List<ProtoToken> protoInitialTokens() => [
  ProtoToken(
    id: 'tok1',
    name: 'MuseBot 旅遊群組',
    scopes: {ProtoScope.tripsRead},
    tripIds: {'t1'},
    createdAt: _ago(days: 7),
    expiresAt: _later(23),
    lastUsedAt: _ago(hours: 2),
    lastFour: '3f9a',
    forGroupBot: true,
  ),
  ProtoToken(
    id: 'tok2',
    name: '個人筆記同步',
    scopes: {ProtoScope.tripsRead, ProtoScope.tripsWrite},
    tripIds: null,
    createdAt: _ago(days: 85),
    expiresAt: _later(5),
    lastUsedAt: _ago(days: 1),
    lastFour: 'b21c',
  ),
  ProtoToken(
    id: 'tok3',
    name: '舊測試',
    scopes: {ProtoScope.tripsRead},
    tripIds: {'t2', 't3'},
    createdAt: _ago(days: 120),
    expiresAt: _ago(days: 30),
    lastFour: '07de',
  ),
];

List<ProtoLinkedApp> protoInitialApps() => [
  ProtoLinkedApp(
    clientId: 'https://claude.ai/oauth/mcp-client-metadata',
    name: 'Claude',
    host: 'claude.ai',
    scopes: {ProtoScope.tripsRead, ProtoScope.favoritesRead},
    tripIds: null,
    grantedAt: _ago(days: 9),
    lastUsedAt: _ago(hours: 1),
  ),
  ProtoLinkedApp(
    clientId: 'https://inspector.example.dev/client.json',
    name: 'MCP Inspector',
    host: 'inspector.example.dev',
    scopes: {ProtoScope.tripsRead, ProtoScope.tripsWrite},
    tripIds: {'t1', 't4'},
    grantedAt: _ago(days: 40),
    lastUsedAt: _ago(days: 33),
  ),
];

/// 到期日規則：預設 30 天、上限 90 天。
const protoDefaultExpiryDays = 30;
const protoMaxExpiryDays = 90;
const protoExpiryPresets = [7, 30, 60, 90];

/// 假的明文權杖（只在建立當下顯示一次）。
String protoGenerateSecret() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rnd = Random();
  return 'tpat_${List.generate(40, (_) => chars[rnd.nextInt(chars.length)]).join()}';
}

String protoScopeSummary(Set<ProtoScope> scopes) {
  final ordered = ProtoScope.values.where(scopes.contains).map((s) => s.label);
  return ordered.join('、');
}

String protoTripSummary(Set<String>? tripIds) {
  if (tripIds == null) return '全部行程';
  final names = protoTrips
      .where((t) => tripIds.contains(t.id))
      .map((t) => t.name)
      .toList();
  if (names.length <= 2) return names.join('、');
  return '${names.take(2).join('、')} 等 ${names.length} 個行程';
}

String protoRelative(DateTime? time) {
  if (time == null) return '尚未使用';
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 60) return '${max(1, diff.inMinutes)} 分鐘前';
  if (diff.inHours < 24) return '${diff.inHours} 小時前';
  if (diff.inDays < 30) return '${diff.inDays} 天前';
  return '${diff.inDays ~/ 30} 個月前';
}

String protoExpiryLabel(ProtoToken token) {
  if (token.isExpired) return '已過期';
  if (token.daysLeft < 1) return '今天到期';
  return '剩 ${token.daysLeft} 天';
}
