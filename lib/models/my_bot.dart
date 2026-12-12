/// 我的 Bot：兩種連線方式（存取權杖、登入授權）合成的一張清單（GLOSSARY「我的 Bot」）。
library;

import 'access_token.dart';
import 'oauth.dart';

const int kBotExpiringSoonDays = 7;

sealed class MyBot {
  const MyBot();

  factory MyBot.fromAccessToken(AccessToken token) = AccessTokenBot;
  factory MyBot.fromLoginAuthorization(ConnectedApp app) =
      LoginAuthorizationBot;

  String get key;
  String get name;

  List<String> get scopes;

  TripRange? get tripRange;

  bool isExpiringSoon(DateTime now) => false;
}

final class AccessTokenBot extends MyBot {
  const AccessTokenBot(this.token);

  final AccessToken token;

  @override
  String get key => 'access-token:${token.id}';
  @override
  String get name => token.name;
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

final class LoginAuthorizationBot extends MyBot {
  const LoginAuthorizationBot(this.app);

  final ConnectedApp app;

  @override
  String get key => 'oauth:${app.clientId}@${app.grantedAt}';
  @override
  String get name => app.appName;
  @override
  List<String> get scopes => app.scopes;
  @override
  TripRange? get tripRange => app.tripRange;
}
