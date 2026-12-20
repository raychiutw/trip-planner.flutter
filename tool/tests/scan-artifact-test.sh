#!/bin/sh
# tool/scan-artifact-for-stage.sh 的測試:正式 ipa／aab 含 stage 網址或 Beta 識別必須失敗(紅燈證明)。
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
script="$here/../scan-artifact-for-stage.sh"
require_file "$script"
command -v zip >/dev/null || { echo "需要 zip"; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
STAGE="trip-planner-api.lean-lean.workers.dev"
PROD="trip-planner-api-production.lean-lean.workers.dev"

# 做一個假的 ipa:bundle id、額外塞進二進位的字串、額外塞進 plist 的字串。
make_ipa() { # 輸出檔 bundle-id 二進位內容 [plist 額外內容]
  d="$work/ipa-$$"; rm -rf "$d"; mkdir -p "$d/Payload/Runner.app/Frameworks/App.framework"
  cat > "$d/Payload/Runner.app/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleDisplayName</key><string>Tripline</string>
${4:-}
</dict></plist>
PL
  printf '\000\001dart-aot\000%s\000more\377' "$3" > "$d/Payload/Runner.app/Frameworks/App.framework/App"
  (cd "$d" && zip -qr "$1" Payload)
}
make_aab() { # 輸出檔 manifest 內容 libapp 內容
  d="$work/aab-$$"; rm -rf "$d"; mkdir -p "$d/base/manifest" "$d/base/lib/arm64-v8a"
  printf '\n\022\033package\022%s\n' "$2" > "$d/base/manifest/AndroidManifest.xml"
  printf '\177ELF\000%s\000' "$3" > "$d/base/lib/arm64-v8a/libapp.so"
  (cd "$d" && zip -qr "$1" base)
}

make_ipa "$work/ok.ipa" com.raychiu.tripline "https://$PROD"
expect_ok "乾淨的正式 ipa 通過" sh "$script" "$work/ok.ipa"
make_ipa "$work/stage.ipa" com.raychiu.tripline "https://$STAGE"
expect_fail "二進位含 stage 網址的 ipa 失敗" sh "$script" "$work/stage.ipa"
make_ipa "$work/betaid.ipa" com.raychiu.tripline.beta "https://$PROD"
expect_fail "bundle id 是 Beta 的 ipa 失敗" sh "$script" "$work/betaid.ipa"
make_ipa "$work/subid.ipa" com.raychiu.tripline.other "https://$PROD"
expect_fail "bundle id 不是恰好正式 id(前綴相同)失敗" sh "$script" "$work/subid.ipa"
make_ipa "$work/betaname.ipa" com.raychiu.tripline "https://$PROD" '<key>X</key><string>Tripline Beta</string>'
expect_fail "含 Tripline Beta 顯示名稱的 ipa 失敗" sh "$script" "$work/betaname.ipa"
make_ipa "$work/betaclient.ipa" com.raychiu.tripline "tripline-mobile-beta"
expect_fail "含 Beta OAuth client 的 ipa 失敗" sh "$script" "$work/betaclient.ipa"
make_ipa "$work/betapath.ipa" com.raychiu.tripline "/mobile/beta/oauth/callback"
expect_fail "含 Beta 回跳路徑的 ipa 失敗" sh "$script" "$work/betapath.ipa"

make_aab "$work/ok.aab" com.raychiu.tripline "https://$PROD"
expect_ok "乾淨的正式 aab 通過" sh "$script" "$work/ok.aab"
make_aab "$work/stage.aab" com.raychiu.tripline "https://$STAGE"
expect_fail "libapp.so 含 stage 網址的 aab 失敗" sh "$script" "$work/stage.aab"
make_aab "$work/beta.aab" com.raychiu.tripline.beta "https://$PROD"
expect_fail "package 是 Beta 的 aab 失敗" sh "$script" "$work/beta.aab"
make_aab "$work/other.aab" com.example.other "https://$PROD"
expect_fail "aab 的 package 不是正式 id 失敗" sh "$script" "$work/other.aab"

expect_fail "檔案不存在" sh "$script" "$work/none.ipa"
printf x > "$work/x.zip"; expect_fail "不支援的副檔名" sh "$script" "$work/x.zip"
printf notazip > "$work/bad.ipa"; expect_fail "壞掉的 ipa" sh "$script" "$work/bad.ipa"
expect_fail "沒給參數" sh "$script"
exit "$fail"
