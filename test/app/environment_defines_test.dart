import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/oauth/oauth_config.dart';
import 'package:tripline/app/app_environment.dart';

/// 兩輪都要綠:
///  - 一般 `flutter test`:沒有 define,全部是 production 預設值。
///  - CI 的 beta 輪:`flutter test $(tool/app_environment.sh beta-defines) test/app/environment_defines_test.dart`,
///    環境是 beta,api 是 stage、OAuth 是 Beta client 與 Beta 回跳路徑。
/// 期望值寫成字面值,與 `tool/app_environment.sh` 對照(該腳本的測試另外守兩邊一致)。
void main() {
  final beta = AppEnvironment.current.isBeta;

  test('API origin 隨環境', () {
    expect(
      kTriplineOrigin,
      beta
          ? 'https://trip-planner-api.lean-lean.workers.dev'
          : 'https://trip-planner-api-production.lean-lean.workers.dev',
    );
  });

  test('OAuth client 與回跳路徑隨環境', () {
    expect(
      OAuthConfig.clientId,
      beta ? 'tripline-mobile-beta' : 'tripline-mobile',
    );
    expect(
      OAuthConfig.callbackPath,
      beta ? '/mobile/beta/oauth/callback' : '/mobile/oauth/callback',
    );
  });

  test('回跳網域兩個環境都是 web 主站', () {
    expect(OAuthConfig.callbackHost, 'trip-planner-dby.pages.dev');
  });
}
