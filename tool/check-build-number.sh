#!/bin/sh
# 印出這次 run 的 build 號(iOS 的 CFBundleVersion 與 Android 的 versionCode 共用,同一次 run 兩端相同)。
# build 號公式只在這裡;workflow 一律呼叫它,不自行計算。
# 用法:tool/check-build-number.sh <beta|production>
#   beta       = GITHUB_RUN_NUMBER                  (Beta App 是新 App,build 號空間獨立,從 1 開始)
#   production = 80,000 + GITHUB_RUN_NUMBER         (承接舊算式 RUN_NUMBER*100+ATTEMPT 在商店留下的最大號,約 78,6xx)
# - 不含 GITHUB_RUN_ATTEMPT:Re-run 的 run number 不變,沿用的產物與重編的號碼一致;重複上傳視為已送達。
# - 不用 GITHUB_RUN_ID(約 4.9e10,超出 Android versionCode 上限)。
# - 超過 Android versionCode 上限 2,100,000,000 就失敗。
# - GITHUB_RUN_NUMBER 是「每個 workflow 檔」各自的計數器:beta 與正式各自單調。
# - 上線前要到 App Store Connect 與 Play 確認正式 App 目前最大 build 號小於 80,000。
set -eu
case "${1:-}" in
  beta) offset=0 ;;
  production) offset=80000 ;;
  *) echo "用法:$0 <beta|production>" >&2; exit 2 ;;
esac
limit=2100000000
n="${GITHUB_RUN_NUMBER:-}"
case "$n" in
  ''|*[!0-9]*|0*) echo "GITHUB_RUN_NUMBER 必須是正整數(不帶前導 0):「${n}」" >&2; exit 1 ;;
esac
build=$((offset + n))
if [ "$build" -gt "$limit" ]; then
  echo "build 號 $build 超過 Android versionCode 上限 $limit" >&2
  exit 1
fi
printf '%s\n' "$build"
