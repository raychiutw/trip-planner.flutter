#!/bin/sh
# app 環境(beta／正式)的建置設定與檢查(照 purrdr.ios 的 app-environment.sh)。
#
# 用法:
#   tool/app_environment.sh beta-defines   印出 beta build 要加在 flutter build 後面的 --dart-define(一行一個)
#   tool/app_environment.sh check-release  確認 Dart 預設值是 production、原生檔案不含 stage 網址、正式的 iOS 識別是正式的
#   tool/app_environment.sh check-beta     確認 Beta 身分(iOS xcconfig、Android flavor)彼此一致、回跳路徑與 beta-defines 一致
#
# stage 網址只寫在這支腳本(不進 Dart 預設值),所以正式 build 不含它;沒帶 beta-defines 就是 production。
# 測試可用環境變數 TRIPLINE_ROOT 指向另一份樹(只需要 lib/、ios/Flutter/*.xcconfig、android/app/build.gradle.kts)。
set -eu

STAGE_API_ORIGIN="https://trip-planner-api.lean-lean.workers.dev"
BETA_OAUTH_CLIENT_ID="tripline-mobile-beta"
BETA_OAUTH_CALLBACK_PATH="/mobile/beta/oauth/callback"
BETA_BUNDLE_ID="com.raychiu.tripline.beta"
BETA_DISPLAY_NAME="Tripline Beta"
PROD_BUNDLE_ID="com.raychiu.tripline"
PROD_DISPLAY_NAME="Tripline"

root="${TRIPLINE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
stage_host="${STAGE_API_ORIGIN#https://}"
fail=0
bad() { echo "$1" >&2; fail=1; }

# Dart 常數的預設值:default_of <檔案> <define 名稱>
default_of() {
  tr -d '\n' < "$1" | sed -n "s/.*'$2',[[:space:]]*defaultValue:[[:space:]]*'\([^']*\)'.*/\1/p"
}
xcconfig_value() { sed -n "s/^$2[[:space:]]*=[[:space:]]*\(.*\)$/\1/p" "$1" | head -1; }

check_release() {
  api="$(default_of "$root/lib/api/api_client.dart" TRIPLINE_API_ORIGIN)"
  case "$api" in
    "") bad "lib/api/api_client.dart 找不到 TRIPLINE_API_ORIGIN 的預設值" ;;
    *"$stage_host"|*"$stage_host/"*) bad "TRIPLINE_API_ORIGIN 預設值是 stage:$api" ;;
    https://trip-planner-api-production.*) ;;
    *) bad "TRIPLINE_API_ORIGIN 預設值不是 production 網址:$api" ;;
  esac
  [ "$(default_of "$root/lib/api/oauth/oauth_config.dart" TRIPLINE_OAUTH_CLIENT_ID)" = "tripline-mobile" ] \
    || bad "TRIPLINE_OAUTH_CLIENT_ID 預設值必須是 tripline-mobile"
  [ "$(default_of "$root/lib/api/oauth/oauth_config.dart" TRIPLINE_OAUTH_CALLBACK_PATH)" = "/mobile/oauth/callback" ] \
    || bad "TRIPLINE_OAUTH_CALLBACK_PATH 預設值必須是 /mobile/oauth/callback"
  # TRIPLINE_ENVIRONMENT 沒有 defaultValue:不帶就是空字串,必須被判成 production。
  env_file="$root/lib/app/app_environment.dart"
  grep -q "String.fromEnvironment('TRIPLINE_ENVIRONMENT') == 'beta'" "$env_file" \
    || bad "lib/app/app_environment.dart:沒帶 define 時必須是 production(只有明確的 'beta' 才是 beta)"
  # stage 網址與 UAT 識別不得出現在 lib/ 與原生檔案(Android Beta flavor 的 UAT 回跳路徑除外,見 check-beta)。
  if grep -rIl "$stage_host" "$root/lib" "$root/ios" "$root/android" --exclude-dir=Pods --exclude-dir=build --exclude-dir=.gradle 2>/dev/null | grep .; then
    bad "上面的檔案含 stage 網址 $stage_host(只能寫在 tool/app_environment.sh)"
  fi
  if grep -rIl "$BETA_OAUTH_CLIENT_ID" "$root/lib" "$root/ios" 2>/dev/null | grep .; then
    bad "上面的檔案含 UAT OAuth client($BETA_OAUTH_CLIENT_ID)"
  fi
  prod_xc="$root/ios/Flutter/Identity-production.xcconfig"
  [ "$(xcconfig_value "$prod_xc" PRODUCT_BUNDLE_IDENTIFIER)" = "$PROD_BUNDLE_ID" ] || bad "正式 iOS bundle id 必須恰好是 $PROD_BUNDLE_ID"
  [ "$(xcconfig_value "$prod_xc" TRIPLINE_DISPLAY_NAME)" = "$PROD_DISPLAY_NAME" ] || bad "正式 iOS 顯示名稱必須是 $PROD_DISPLAY_NAME"
}

check_beta() {
  xc="$root/ios/Flutter/Identity-beta.xcconfig"
  g="$root/android/app/build.gradle.kts"
  [ "$(xcconfig_value "$xc" PRODUCT_BUNDLE_IDENTIFIER)" = "$BETA_BUNDLE_ID" ] || bad "Beta iOS bundle id 必須是 $BETA_BUNDLE_ID"
  [ "$(xcconfig_value "$xc" TRIPLINE_DISPLAY_NAME)" = "$BETA_DISPLAY_NAME" ] || bad "Beta iOS 顯示名稱必須是 $BETA_DISPLAY_NAME"
  # Android:beta flavor 區塊(create("beta") 到對應的結束括號)。
  block="$(awk '/create\("beta"\)/{f=1} f{print} f&&/^        }/{exit}' "$g")"
  [ -n "$block" ] || { bad "build.gradle.kts 找不到 beta flavor"; return; }
  printf '%s\n' "$block" | grep -qF 'applicationIdSuffix = ".beta"' || bad "Android beta flavor 必須有 applicationIdSuffix = \".beta\"(→ $BETA_BUNDLE_ID)"
  printf '%s\n' "$block" | grep -qF "manifestPlaceholders[\"appLabel\"] = \"$BETA_DISPLAY_NAME\"" || bad "Android beta flavor 的 appLabel 必須是 $BETA_DISPLAY_NAME"
  printf '%s\n' "$block" | grep -qF "?: \"$BETA_OAUTH_CALLBACK_PATH\"" || bad "Android beta flavor 的 oauthCallbackPath 必須是 $BETA_OAUTH_CALLBACK_PATH(與 beta-defines 一致)"
  # 正式 flavor 不得帶 beta 識別。
  prod_block="$(awk '/create\("production"\)/{f=1} f{print} f&&/^        }/{exit}' "$g")"
  [ -n "$prod_block" ] || bad "build.gradle.kts 找不到 production flavor"
  if printf '%s\n' "$prod_block" | grep -qiE 'beta|uat'; then bad "Android production flavor 不得含 beta／uat 識別"; fi
}

case "${1:?用法:$0 <beta-defines|check-release|check-beta>}" in
  beta-defines)
    printf '%s\n' \
      "--dart-define=TRIPLINE_ENVIRONMENT=beta" \
      "--dart-define=TRIPLINE_API_ORIGIN=$STAGE_API_ORIGIN" \
      "--dart-define=TRIPLINE_OAUTH_CLIENT_ID=$BETA_OAUTH_CLIENT_ID" \
      "--dart-define=TRIPLINE_OAUTH_CALLBACK_PATH=$BETA_OAUTH_CALLBACK_PATH"
    ;;
  check-release) check_release ;;
  check-beta) check_beta ;;
  *) echo "不認得的子命令:$1" >&2; exit 1 ;;
esac
exit "$fail"
