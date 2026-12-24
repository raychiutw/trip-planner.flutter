/// 認證 redirect 政策:一個純函式,輸入登入狀態與 URI,輸出目標 location 或 null。
///
/// 公開路由清單只在這裡;`/s/:token` 依單一動態路徑段比對。
library;

import 'root_tabs.dart';

const publicShellOutsideRoutes = {
  '/welcome',
  '/login',
  '/signup',
  '/signup/check-email',
  '/login/forgot',
  '/auth/password/reset',
  '/auth/verify-email',
  '/oauth/consent',
  '/invite',
  '/s/:token',
};

const publicShellRoutes = {'/bot'};

bool isPublicShellOutsideRoute(Uri uri) {
  if (publicShellOutsideRoutes.contains(uri.path)) return true;
  final segments = uri.pathSegments;
  return publicShellOutsideRoutes.contains('/s/:token') &&
      segments.length == 2 &&
      segments.first == 's';
}

/// root tabs 與行程 / 收藏子頁、共編與分享連結;`/trips/new` 是 shell 外表單。
bool isShellContentLocation(String path) =>
    path != '/trips/new' &&
    (path.startsWith('/collab/') ||
        path.startsWith('/share-trip/') ||
        RootTab.values.any(
          (tab) =>
              path == tab.path ||
              (tab.hasSubpages && path.startsWith('${tab.path}/')),
        ));

/// GoRouter 全域 redirect 的唯一決策。
String? authRedirect({
  required bool isLoading,
  required bool isLoggedIn,
  required Uri uri,
}) {
  // 認證狀態尚未解析時不 redirect,避免閃跳
  if (isLoading) return null;
  final isOnLogin = uri.path == '/login';
  final isOnWelcome = uri.path == '/welcome';
  if (!isLoggedIn &&
      !isOnLogin &&
      !isPublicShellOutsideRoute(uri) &&
      !publicShellRoutes.contains(uri.path)) {
    return welcomeLocationWithRedirect(uri);
  }
  if (isLoggedIn && (isOnLogin || isOnWelcome)) {
    return redirectAfterLogin(uri);
  }
  return null;
}

String welcomeLocationWithRedirect(Uri uri) {
  final requestedLocation = uri.toString();
  if (requestedLocation == '/trips') return '/welcome';
  return '/welcome?redirect_after=${Uri.encodeComponent(requestedLocation)}';
}

/// 舊 `/login` 已併入歡迎頁：轉到 `/welcome`，保留有效的 `redirect_after` 與
/// `verified=1`（Email 驗證成功提示）。
String welcomeLocationFromLogin(Uri uri) {
  final redirectAfter = redirectAfterLogin(uri);
  final query = <String, String>{
    if (redirectAfter != '/trips') 'redirect_after': redirectAfter,
    if (uri.queryParameters['verified'] == '1') 'verified': '1',
  };
  return Uri(
    path: '/welcome',
    queryParameters: query.isEmpty ? null : query,
  ).toString();
}

/// 登入後只跳站內路徑:拒絕 scheme / authority / `//` 與登入頁本身。
String redirectAfterLogin(Uri uri) {
  final rawRedirect = uri.queryParameters['redirect_after'];
  if (rawRedirect == null) return '/trips';

  final redirectUri = Uri.tryParse(rawRedirect);
  if (redirectUri == null ||
      redirectUri.hasScheme ||
      redirectUri.hasAuthority ||
      !rawRedirect.startsWith('/') ||
      rawRedirect.startsWith('//') ||
      redirectUri.path == '/login' ||
      redirectUri.path == '/welcome') {
    return '/trips';
  }
  return redirectUri.toString();
}
