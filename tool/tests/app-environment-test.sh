#!/bin/sh
# tool/app_environment.sh 的測試:Dart 預設值被改成 stage/beta 要紅、beta 身分不一致要紅。
# 用法:sh tool/tests/app-environment-test.sh(在 repo 任一處執行)
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
repo="$(cd "$here/../.." && pwd)"
script="$repo/tool/app_environment.sh"
require_file "$script"
cd "$repo"

STAGE_API="https://trip-planner-api.lean-lean.workers.dev"

# beta-defines:內容固定、而且每個 key 在 lib 都真的有人讀(避免打錯字而靜默失效)。
defines="$(sh "$script" beta-defines)"
eq "beta-defines 共 4 行" "$(printf '%s\n' "$defines" | grep -c .)" "4"
for expected in \
  "--dart-define=TRIPLINE_ENVIRONMENT=beta" \
  "--dart-define=TRIPLINE_API_ORIGIN=$STAGE_API" \
  "--dart-define=TRIPLINE_OAUTH_CLIENT_ID=tripline-mobile-beta" \
  "--dart-define=TRIPLINE_OAUTH_CALLBACK_PATH=/mobile/beta/oauth/callback"; do
  if printf '%s\n' "$defines" | grep -qxF -- "$expected"; then pass "beta-defines 含 $expected"; else bad "beta-defines 缺 $expected"; fi
done
for key in $(printf '%s\n' "$defines" | sed 's/^--dart-define=\([A-Z_]*\)=.*/\1/'); do
  if grep -rqF "'$key'" lib; then pass "lib 有讀 $key"; else bad "lib 沒有讀 $key"; fi
done

expect_ok "目前的 repo 通過 check-release" sh "$script" check-release
expect_ok "目前的 repo 通過 check-beta" sh "$script" check-beta
expect_fail "未知子命令" sh "$script" nonsense

# mutation:複製會被檢查的檔案到暫存樹,改壞一處,對應的檢查必須轉紅。
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fresh() { # 建一份乾淨的暫存樹到 $work/tree
  rm -rf "$work/tree"; mkdir -p "$work/tree/ios" "$work/tree/android/app"
  cp -R lib "$work/tree/lib"
  mkdir -p "$work/tree/ios/Flutter" "$work/tree/ios/Runner"
  cp ios/Flutter/*.xcconfig "$work/tree/ios/Flutter/" 2>/dev/null
  cp ios/Runner/Info.plist "$work/tree/ios/Runner/"
  cp android/app/build.gradle.kts "$work/tree/android/app/"
  mkdir -p "$work/tree/android/app/src/main"; cp android/app/src/main/AndroidManifest.xml "$work/tree/android/app/src/main/"
}
in_tree() { TRIPLINE_ROOT="$work/tree" sh "$script" "$@"; }
fresh; expect_ok "暫存樹(未改)通過 check-release" in_tree check-release
fresh; expect_ok "暫存樹(未改)通過 check-beta" in_tree check-beta

mut_release() { name="$1"; file="$2"; expr="$3"; fresh; sedi "$expr" "$work/tree/$file"
  if cmp -s "$repo/$file" "$work/tree/$file"; then bad "mutation 沒有改到東西:$name"; return; fi
  expect_fail "check-release mutation:$name" in_tree check-release; }
mut_beta() { name="$1"; file="$2"; expr="$3"; fresh; sedi "$expr" "$work/tree/$file"
  if cmp -s "$repo/$file" "$work/tree/$file"; then bad "mutation 沒有改到東西:$name"; return; fi
  expect_fail "check-beta mutation:$name" in_tree check-beta; }

mut_release "API 預設改成 stage" lib/api/api_client.dart "s#trip-planner-api-production.lean-lean.workers.dev#trip-planner-api.lean-lean.workers.dev#"
mut_release "OAuth client 預設改成 Beta" lib/api/oauth/oauth_config.dart "s#defaultValue: 'tripline-mobile'#defaultValue: 'tripline-mobile-beta'#"
mut_release "回跳路徑預設改成 Beta" lib/api/oauth/oauth_config.dart "s#/mobile/oauth/callback#/mobile/beta/oauth/callback#"
mut_release "環境預設改成 beta" lib/app/app_environment.dart "s#== 'beta'#!= 'beta'#"
mut_release "原生檔案混進 stage 網址" android/app/build.gradle.kts '1i\
// https://trip-planner-api.lean-lean.workers.dev
'
mut_release "正式 iOS 識別被改成 beta" ios/Flutter/Identity-production.xcconfig "s#com.raychiu.tripline\$#com.raychiu.tripline.beta#"
mut_beta "Beta iOS bundle id 拿掉 .beta" ios/Flutter/Identity-beta.xcconfig "s#tripline.beta#tripline#"
mut_beta "Beta 顯示名稱改成 Tripline" ios/Flutter/Identity-beta.xcconfig "s#Tripline Beta#Tripline#"
mut_beta "Android Beta 沒有 .beta 後綴" android/app/build.gradle.kts 's#applicationIdSuffix = ".beta"#applicationIdSuffix = ".x"#'
mut_beta "Android Beta 回跳路徑與 Dart 不一致" android/app/build.gradle.kts 's#/mobile/beta/oauth/callback#/mobile/oauth/callback#'
mut_beta "Android Beta 標籤改成 Tripline" android/app/build.gradle.kts 's#"Tripline Beta"#"Tripline"#'
exit "$fail"
