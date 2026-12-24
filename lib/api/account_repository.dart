/// 帳號自己的 repository:個人資料、通知偏好、登入裝置、已連結 app、存取權杖、developer
/// apps、公開行程 clone。與行程無關,只是共用同一個 [ApiClient]。
library;

import '../models/access_token.dart';
import '../models/oauth.dart';
import '../models/user.dart';
import 'api_client.dart';
import 'cache_read_policy.dart';

class AccountRepository {
  AccountRepository({required ApiClient client}) : _client = client;

  final ApiClient _client;

  /// PATCH /account/profile（displayName 傳 null 表示清除）。
  Future<UserInfo> updateProfile({String? displayName}) async {
    final responseBody = await _client.patch(
      '/account/profile',
      body: {'displayName': displayName},
    );
    return UserInfo.fromJson(responseBody as Map<String, dynamic>);
  }

  /// POST /account/password，已登入的變更密碼（要帶目前密碼）。
  ///
  /// 成功後後端會登出其他裝置、保留目前這台。目前密碼錯回 403
  /// `CHANGE_PASSWORD_CURRENT_INVALID`（刻意不是 401，所以不會被當成登入過期）；
  /// 其餘錯誤碼見 trip-planner-api 的 `CHANGE_PASSWORD_*`。錯誤一律丟 [ApiError]，由畫面依 code 分支。
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _client.post(
      '/account/password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
  }

  /// GET /account/notifications，讀取通知偏好。
  Future<AccountNotificationPreferences>
  fetchAccountNotificationPreferences() async {
    final responseBody = await _client.get('/account/notifications');
    final preferencesJson =
        (responseBody as Map<String, dynamic>)['preferences']
            as Map<String, dynamic>? ??
        const <String, dynamic>{};
    return AccountNotificationPreferences.fromJson(preferencesJson);
  }

  /// PATCH /account/notifications，更新單一或多個通知偏好。
  Future<AccountNotificationPreferences> updateAccountNotificationPreferences({
    bool? tripUpdates,
    bool? invitations,
    bool? system,
  }) async {
    final body = <String, bool>{
      'tripUpdates': ?tripUpdates,
      'invitations': ?invitations,
      'system': ?system,
    };
    if (body.isEmpty) {
      throw ArgumentError.value(body, 'body', '至少提供一個通知設定欄位');
    }
    final responseBody = await _client.patch(
      '/account/notifications',
      body: body,
    );
    final preferencesJson =
        (responseBody as Map<String, dynamic>)['preferences']
            as Map<String, dynamic>? ??
        const <String, dynamic>{};
    return AccountNotificationPreferences.fromJson(preferencesJson);
  }

  /// GET /account/stats，行程數、旅程總天數與旅伴數。
  Future<AccountStats> fetchAccountStats() async {
    final responseBody = await _client.get('/account/stats');
    return AccountStats.fromJson(responseBody as Map<String, dynamic>);
  }

  /// GET /account/sessions，列出目前帳號登入裝置。
  Future<AccountSessionsPage> fetchAccountSessions() async {
    final responseBody = await _client.get('/account/sessions');
    return AccountSessionsPage.fromJson(responseBody as Map<String, dynamic>);
  }

  /// DELETE /account/sessions，登出其他裝置並回傳撤銷數量。
  ///
  /// [password] 是沒有用裝置驗證時的帳號密碼，錯誤碼見 `SESSION_REVOKE_*`；帶了就不自動重送。
  Future<int> revokeOtherAccountSessions({String? password}) async {
    final responseBody = await _deleteSessions('/account/sessions', password);
    if (responseBody is Map<String, dynamic>) {
      return (responseBody['revoked'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// DELETE /account/sessions/:sid，登出指定裝置；[password] 同 [revokeOtherAccountSessions]。
  Future<void> revokeAccountSession(String sid, {String? password}) =>
      _deleteSessions(
        '/account/sessions/${Uri.encodeComponent(sid)}',
        password,
      );

  Future<dynamic> _deleteSessions(String path, String? password) =>
      password == null
      ? _client.delete(path)
      : _client.delete(path, body: {'password': password}, resend: false);

  /// GET /account/connected-apps，列出目前帳號授權過的 OAuth app。
  Future<List<ConnectedApp>> fetchConnectedApps() async {
    final responseBody = await _client.get('/account/connected-apps');
    final appsJson =
        (responseBody as Map<String, dynamic>)['apps'] as List<dynamic>? ??
        const [];
    return appsJson
        .map(
          (appJson) => ConnectedApp.fromJson(appJson as Map<String, dynamic>),
        )
        .toList();
  }

  /// DELETE /account/connected-apps/:clientId，撤銷 app access/refresh token。
  Future<void> revokeConnectedApp(String clientId) {
    return _client.delete(
      '/account/connected-apps/${Uri.encodeComponent(clientId)}',
    );
  }

  /// GET /account/access-tokens，列出目前有效的存取權杖（不落地快取）。
  Future<List<AccessToken>> fetchAccessTokens() async {
    final responseBody = await _client.get(
      '/account/access-tokens',
      policy: CacheReadPolicy.noStore,
    );
    final tokensJson =
        (responseBody as Map<String, dynamic>)['accessTokens']
            as List<dynamic>? ??
        const [];
    return tokensJson
        .map((json) => AccessToken.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// POST /account/access-tokens，建立存取權杖；回應的明文只出現這一次。
  ///
  /// `name` 1–50 字、`expiresInDays` 1–90 必填。已達 10 張上限回 409
  /// `ACCESS_TOKEN_LIMIT_REACHED`（丟 [ApiError]，由畫面依 code 分支）。
  Future<CreatedAccessToken> createAccessToken({
    required String name,
    required List<String> scopes,
    required TripRange tripRange,
    required int expiresInDays,
  }) async {
    final responseBody = await _client.post(
      '/account/access-tokens',
      body: {
        'name': name,
        'scopes': scopes,
        'tripRange': tripRange.toJson(),
        'expiresInDays': expiresInDays,
      },
    );
    return CreatedAccessToken.fromJson(responseBody as Map<String, dynamic>);
  }

  /// DELETE /account/access-tokens/:id，撤銷存取權杖（立即生效）。
  Future<void> revokeAccessToken(String id) {
    return _client.delete('/account/access-tokens/${Uri.encodeComponent(id)}');
  }

  /// GET /dev/apps，列出目前帳號建立的 OAuth client apps。
  Future<List<DeveloperApp>> fetchDeveloperApps() async {
    final responseBody = await _client.get('/dev/apps');
    final appsJson =
        (responseBody as Map<String, dynamic>)['apps'] as List<dynamic>? ??
        const [];
    return appsJson
        .map(
          (appJson) => DeveloperApp.fromJson(appJson as Map<String, dynamic>),
        )
        .toList();
  }

  /// GET /dev/apps/:clientId，讀取單一 OAuth client app。
  Future<DeveloperApp> fetchDeveloperApp(String clientId) async {
    final responseBody = await _client.get(
      '/dev/apps/${Uri.encodeComponent(clientId)}',
    );
    return DeveloperApp.fromJson(responseBody as Map<String, dynamic>);
  }

  /// POST /dev/apps，建立 OAuth client app。
  Future<CreatedDeveloperApp> createDeveloperApp({
    required String appName,
    String clientType = 'public',
    required List<String> redirectUris,
    List<String> allowedScopes = const ['openid', 'profile', 'email'],
    String? appDescription,
    String? homepageUrl,
  }) async {
    final responseBody = await _client.post(
      '/dev/apps',
      body: {
        'app_name': appName.trim(),
        'client_type': clientType == 'confidential' ? 'confidential' : 'public',
        'redirect_uris': redirectUris
            .map((uri) => uri.trim())
            .where((uri) => uri.isNotEmpty)
            .toList(),
        'allowed_scopes': allowedScopes
            .where(kDeveloperAllowedScopes.contains)
            .toList(),
        'app_description': _trimmedOrNull(appDescription),
        'homepage_url': _trimmedOrNull(homepageUrl),
      },
    );
    return CreatedDeveloperApp.fromJson(responseBody as Map<String, dynamic>);
  }

  /// PATCH /dev/apps/:clientId，更新 OAuth client app metadata。
  Future<DeveloperApp> updateDeveloperApp({
    required String clientId,
    String? appName,
    String? appDescription,
    bool clearAppDescription = false,
    String? appLogoUrl,
    bool clearAppLogoUrl = false,
    String? homepageUrl,
    bool clearHomepageUrl = false,
    List<String>? redirectUris,
    List<String>? allowedScopes,
  }) async {
    final body = <String, dynamic>{
      'app_name': ?_trimmedOrNull(appName),
      if (appDescription != null || clearAppDescription)
        'app_description': clearAppDescription
            ? null
            : _trimmedOrNull(appDescription),
      if (appLogoUrl != null || clearAppLogoUrl)
        'app_logo_url': clearAppLogoUrl ? null : _trimmedOrNull(appLogoUrl),
      if (homepageUrl != null || clearHomepageUrl)
        'homepage_url': clearHomepageUrl ? null : _trimmedOrNull(homepageUrl),
      if (redirectUris != null)
        'redirect_uris': redirectUris
            .map((uri) => uri.trim())
            .where((uri) => uri.isNotEmpty)
            .toList(),
      if (allowedScopes != null)
        'allowed_scopes': allowedScopes
            .where(kDeveloperAllowedScopes.contains)
            .toList(),
    };
    if (body.isEmpty) {
      throw ArgumentError.value(body, 'body', '至少提供一個應用更新欄位');
    }
    final responseBody = await _client.patch(
      '/dev/apps/${Uri.encodeComponent(clientId)}',
      body: body,
    );
    return DeveloperApp.fromJson(responseBody as Map<String, dynamic>);
  }

  /// DELETE /dev/apps/:clientId，soft-delete 為 suspended。
  Future<String> suspendDeveloperApp(String clientId) async {
    final responseBody = await _client.delete(
      '/dev/apps/${Uri.encodeComponent(clientId)}',
    );
    if (responseBody is Map<String, dynamic>) {
      return responseBody['suspended_client_id'] as String? ?? clientId;
    }
    return clientId;
  }

  /// POST /share/:token/clone，將公開行程複製到目前登入帳號。
  Future<String> clonePublicTripShare(String token) async {
    final responseBody = await _client.post(
      '/share/${Uri.encodeComponent(token)}/clone',
      body: <String, dynamic>{},
    );
    return (responseBody as Map<String, dynamic>)['tripId'] as String;
  }
}

String? _trimmedOrNull(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}
