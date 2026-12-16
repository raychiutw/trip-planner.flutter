import '../../api/account_repository.dart';
import '../../models/access_token.dart';
import '../../models/my_bot.dart';
import '../../models/oauth.dart';
import '../account/account_display.dart';

const _permissionLabels = {
  'trips:read': '可查看',
  'trips:write': '可修改',
  'trips:delete': '可刪除',
  'trips:manage': '可管理成員',
};

List<String> botPermissionSummary(List<String> scopes) => [
  for (final MapEntry(key: scope, value: label) in _permissionLabels.entries)
    if (scopes.contains(scope)) label,
];

typedef MyBotFact = ({String title, String value, bool expiringSoon});

final class MyBotPresentation {
  const MyBotPresentation({
    required this.kindLabel,
    required this.listSubtitle,
    required this.facts,
    required this.revoke,
    this.oauthScopeLabels,
    this.recreateFrom,
  });

  final String kindLabel;
  final String listSubtitle;
  final List<MyBotFact> facts;
  final Future<void> Function(AccountRepository repository) revoke;
  final List<String>? oauthScopeLabels;
  final AccessToken? recreateFrom;
}

extension MyBotPresenter on MyBot {
  MyBotPresentation present(DateTime now) {
    final range = tripRange;
    final reach = [
      ?botPermissionSummary(scopes).join('、').nonEmpty,
      if (range != null) range.isAll ? '全部行程' : '${range.tripIds.length} 個行程',
    ].join(' · ');
    return switch (this) {
      AccessTokenBot(:final token) => _presentToken(
        token,
        reach: reach,
        expiringSoon: isExpiringSoon(now),
        now: now,
      ),
      LoginAuthorizationBot(:final app) => _presentLoginAuthorization(
        app,
        reach: reach,
      ),
    };
  }
}

String _subtitle(String reach, String usage) =>
    [if (reach.isNotEmpty) reach, usage].join('\n');

MyBotPresentation _presentToken(
  AccessToken token, {
  required String reach,
  required bool expiringSoon,
  required DateTime now,
}) {
  final lastUsed = token.lastUsedAt == null
      ? null
      : humanAccountTime(token.lastUsedAt!, now: now);
  final expiresAt = humanAccountTime(token.expiresAt, now: now);
  return MyBotPresentation(
    kindLabel: '存取權杖',
    listSubtitle: _subtitle(
      reach,
      '${lastUsed == null ? '尚未使用' : '最後使用 $lastUsed'} · $expiresAt 到期',
    ),
    facts: [
      (title: '存取權杖', value: '••••${token.tokenHint}', expiringSoon: false),
      (
        title: '建立於',
        value: humanAccountTime(token.createdAt, now: now),
        expiringSoon: false,
      ),
      (title: '到期日', value: expiresAt, expiringSoon: expiringSoon),
      (title: '最後使用', value: lastUsed ?? '尚未使用', expiringSoon: false),
    ],
    revoke: (repository) => repository.revokeAccessToken(token.id),
    recreateFrom: token,
  );
}

MyBotPresentation _presentLoginAuthorization(
  ConnectedApp app, {
  required String reach,
}) {
  final grantedAt = humanEpochTime(app.grantedAt);
  return MyBotPresentation(
    kindLabel: '帳號登入',
    listSubtitle: _subtitle(reach, '授權於 $grantedAt'),
    facts: [(title: '授權於', value: grantedAt, expiringSoon: false)],
    revoke: (repository) => repository.revokeConnectedApp(app.clientId),
    oauthScopeLabels: app.isMcp
        ? null
        : [for (final scope in app.scopes) oauthScopeLabel(scope)],
  );
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
