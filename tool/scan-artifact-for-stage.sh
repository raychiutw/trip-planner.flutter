#!/bin/sh
# 掃正式 build 的產物(ipa、aab,或 .xcarchive／.app 目錄):不得含 stage 網址,也不得含 Beta App 的識別。
# 用法:tool/scan-artifact-for-stage.sh <產物路徑>
# 檢查:
#   (1) iOS:app 的 CFBundleIdentifier 恰好是 com.raychiu.tripline(正式 id 是 Beta id 的前綴,不能用前綴比對)。
#   (2) 解開後的所有檔案(含 Dart AOT 的 App.framework/App、libapp.so、Info.plist、Manifest)不含:
#       stage 網址、Beta 識別(com.raychiu.tripline.beta、顯示名稱 Tripline Beta)、UAT OAuth client 與回跳路徑。
#   (3) Android:Manifest 含正式 package com.raychiu.tripline(是否混進 .beta 由 (2) 負責;Manifest 裡的 Activity 類別名稱也以 package 開頭,所以不比對「恰好」)。
# 以 grep -a 掃二進位。Dart AOT 的字串常量能不能被掃到,由實際建置驗證(PR 說明有紅燈證明)。
# 注意 production 網址 trip-planner-api-production.lean-lean… 不含 stage 子字串 trip-planner-api.lean-lean…,可精確比對。
set -eu

target="${1:?用法:$0 <ipa|aab|xcarchive|app>}"
STAGE_HOST="trip-planner-api.lean-lean.workers.dev"
PROD_ID="com.raychiu.tripline"
[ -e "$target" ] || { echo "找不到 $target" >&2; exit 1; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
kind=""
case "$target" in
  *.ipa) kind=ios; unzip -q "$target" -d "$work/x" || { echo "解不開 $target" >&2; exit 1; }; root="$work/x" ;;
  *.aab) kind=android; unzip -q "$target" -d "$work/x" || { echo "解不開 $target" >&2; exit 1; }; root="$work/x" ;;
  *.xcarchive) kind=ios; root="$target/Products/Applications" ;;
  *.app) kind=ios; root="$target" ;;
  *) echo "不支援的產物:$target(要 .ipa／.aab／.xcarchive／.app)" >&2; exit 1 ;;
esac
[ -d "$root" ] || { echo "找不到內容:$root" >&2; exit 1; }

plist_value() { # plist key
  plutil -extract "$2" raw -o - "$1" 2>/dev/null \
    || LC_ALL=C tr -d '\n\r' < "$1" | sed -n "s/.*<key>$2<\/key>[[:space:]]*<string>\([^<]*\)<\/string>.*/\1/p"
}

fail=0
if [ "$kind" = ios ]; then
  plist="$(find "$root" -name Info.plist -path '*.app/Info.plist' | head -1)"
  [ -z "$plist" ] && [ -f "$root/Info.plist" ] && plist="$root/Info.plist"
  [ -n "$plist" ] || { echo "$root 裡找不到 app 的 Info.plist" >&2; exit 1; }
  id="$(plist_value "$plist" CFBundleIdentifier)"
  if [ "$id" != "$PROD_ID" ]; then
    echo "app 的 CFBundleIdentifier 是「${id}」,正式 build 必須恰好是 $PROD_ID" >&2; fail=1
  fi
else
  manifest="$(find "$root" -path '*manifest/AndroidManifest.xml' | head -1)"
  [ -n "$manifest" ] || { echo "aab 裡找不到 AndroidManifest.xml" >&2; exit 1; }
  grep -aq "$PROD_ID" "$manifest" || { echo "aab 的 Manifest 沒有正式 package $PROD_ID" >&2; fail=1; }
fi

# 每個「不得出現」的字串各掃一次,命中就列出檔案。
forbid() { # 說明 字串
  hits="$(grep -arlF -- "$2" "$root" 2>/dev/null || true)"
  if [ -n "$hits" ]; then
    echo "正式 build 含 $1(「${2}」):" >&2
    printf '%s\n' "$hits" | sed "s|^$work/x/||" >&2
    fail=1
  fi
}
forbid "stage 網址" "$STAGE_HOST"
forbid "Beta 的識別" "$PROD_ID.beta"
forbid "Beta 的顯示名稱" "Tripline Beta"
forbid "Beta OAuth client" "tripline-mobile-beta"
forbid "Beta 回跳路徑" "/mobile/beta/"
[ "$fail" -eq 0 ] || exit 1
echo "OK:$target 是正式 build(識別是正式的,不含 stage 網址與 Beta 識別)"
