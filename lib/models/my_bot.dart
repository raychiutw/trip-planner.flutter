/// 我的 Bot：兩種連線方式（存取權杖、登入授權）合成的一張清單（GLOSSARY「我的 Bot」）。
library;

import 'access_token.dart';
import 'oauth.dart';

/// 存取權杖剩下幾天內標「即將到期」。
const int kBotExpiringSoonDays = 7;

const _permissionLabels = {
  'trips:read': '可查看',
  'trips:write': '可修改',
  'trips:delete': '可刪除',
  'trips:manage': '可管理成員',
};

/// 清單列的權限摘要，依固定順序；沒有行程相關範圍時是空的。
List<String> botPermissionSummary(List<String> scopes) => [
  for (final MapEntry(key: scope, value: label) in _permissionLabels.entries)
    if (scopes.contains(scope)) label,
];

/// 我的 Bot 的一筆：存取權杖（[AccessTokenBot]）或登入授權（[LoginAuthorizationBot]）。
sealed class MyBot {
  const MyBot();

  factory MyBot.fromAccessToken(AccessToken token) = AccessTokenBot;
  factory MyBot.fromLoginAuthorization(ConnectedApp app) =
      LoginAuthorizationBot;

  /// 清單內唯一的識別；登入授權含授權時間，重新授權算新的一筆。
  String get key;
  String get name;

  /// 類型標籤文案。
  String get kindLabel;
  List<String> get scopes;

  /// 沒有行程範圍（預先註冊的 OAuth client）時是 null。
  TripRange? get tripRange;

  /// 到期前 [kBotExpiringSoonDays] 天內為 true；登入授權沒有到期日。
  bool isExpiringSoon(DateTime now) => false;
}

/// 存取權杖這一種 Bot。
final class AccessTokenBot extends MyBot {
  const AccessTokenBot(this.token);

  final AccessToken token;

  @override
  String get key => 'access-token:${token.id}';
  @override
  String get name => token.name;
  @override
  String get kindLabel => '存取權杖';
  @override
  List<String> get scopes => token.scopes;
  @override
  TripRange get tripRange => token.tripRange;

  @override
  bool isExpiringSoon(DateTime now) {
    final expiresAt = DateTime.tryParse(token.expiresAt);
    if (expiresAt == null) return false;
    return !expiresAt.difference(now).isNegative &&
        expiresAt.difference(now) <= const Duration(days: kBotExpiringSoonDays);
  }
}

/// 登入授權：使用者在 Bot 那邊登入 Tripline 並同意（OAuth）。
final class LoginAuthorizationBot extends MyBot {
  const LoginAuthorizationBot(this.app);

  final ConnectedApp app;

  @override
  String get key => 'oauth:${app.clientId}@${app.grantedAt}';
  @override
  String get name => app.appName;
  @override
  String get kindLabel => '登入授權';
  @override
  List<String> get scopes => app.scopes;
  @override
  TripRange? get tripRange => app.tripRange;
}
