/// 第三方存取：存取權杖、行程範圍與存取範圍文案（ADR-0014，GLOSSARY「第三方存取」）。
library;

/// 存取範圍（scope）的固定順序，建立表單與詳情頁都照這個順序列。
const List<String> kAccessScopes = [
  'trips:read',
  'trips:write',
  'trips:delete',
  'trips:manage',
  'favorites:read',
  'favorites:write',
];

/// 建立存取權杖時預設只勾「查看行程」。
const List<String> kDefaultAccessScopes = ['trips:read'];

const List<String> kPersonalBotAccessScopes = ['trips:read', 'trips:write'];

/// 存取權杖到期天數：介面預設 30 天，api 上限 90 天。
const int kAccessTokenDefaultExpiryDays = 30;
const int kAccessTokenMaxExpiryDays = 90;

const int kAccessTokenMaxActive = 10;

/// 存取權杖名稱長度上限（api 驗證 1–50 字）。
const int kAccessTokenNameMaxLength = 50;

/// 存取範圍的使用者文案；未知範圍原樣顯示。
String accessScopeLabel(String scope) {
  return switch (scope) {
    'trips:read' => '查看行程',
    'trips:write' => '修改行程',
    'trips:delete' => '刪除行程',
    'trips:manage' => '管理成員、邀請與分享連結',
    'favorites:read' => '查看收藏',
    'favorites:write' => '修改收藏',
    _ => scope,
  };
}

/// 寫入類存取範圍：群組 bot 情境要加重警告。
bool isWriteAccessScope(String scope) =>
    scope == 'trips:write' ||
    scope == 'trips:delete' ||
    scope == 'trips:manage' ||
    scope == 'favorites:write';

/// 行程範圍：全部行程（每次請求即時判定），或指定行程。
class TripRange {
  const TripRange.all() : isAll = true, tripIds = const [];
  const TripRange.selected(this.tripIds) : isAll = false;

  final bool isAll;
  final List<String> tripIds;

  /// 壞掉或缺漏一律視為「指定 0 個行程」（與 api 相同 fail closed），不會變成全部行程。
  factory TripRange.fromJson(Object? json) {
    if (json is Map) {
      final kind = json['kind'];
      if (kind == 'all') return const TripRange.all();
      final ids = json['tripIds'];
      if (kind == 'selected' && ids is List) {
        return TripRange.selected(ids.whereType<String>().toList());
      }
    }
    return const TripRange.selected([]);
  }

  Map<String, dynamic> toJson() =>
      isAll ? const {'kind': 'all'} : {'kind': 'selected', 'tripIds': tripIds};
}

/// 存取權杖（列表與詳情只看得到名稱與末四碼，明文只在建立回應出現一次）。
class AccessToken {
  const AccessToken({
    required this.id,
    required this.name,
    required this.tokenHint,
    required this.scopes,
    required this.tripRange,
    required this.expiresAt,
    this.lastUsedAt,
    required this.createdAt,
  });

  final String id;
  final String name;

  /// 明文末 4 碼。
  final String tokenHint;
  final List<String> scopes;
  final TripRange tripRange;

  /// ISO 8601（UTC）。
  final String expiresAt;
  final String? lastUsedAt;
  final String createdAt;

  factory AccessToken.fromJson(Map<String, dynamic> json) {
    return AccessToken(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      tokenHint: json['tokenHint'] as String? ?? '',
      scopes: (json['scopes'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
      tripRange: TripRange.fromJson(json['tripRange']),
      expiresAt: json['expiresAt'] as String? ?? '',
      lastUsedAt: json['lastUsedAt'] as String?,
      createdAt: json['createdAt'] as String? ?? '',
    );
  }
}

/// POST /account/access-tokens 的回應：`token` 是只回一次的明文。
class CreatedAccessToken {
  const CreatedAccessToken({required this.token, required this.accessToken});

  final String token;
  final AccessToken accessToken;

  factory CreatedAccessToken.fromJson(Map<String, dynamic> json) {
    return CreatedAccessToken(
      token: json['token'] as String? ?? '',
      accessToken: AccessToken.fromJson(
        json['accessToken'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }
}
