#!/bin/sh
# 印出這次 run 的 build 號(iOS 的 CFBundleVersion 與 Android 的 versionCode 共用,同一次 run 兩端相同):
#   build 號 = 1,000,000 + GITHUB_RUN_NUMBER
# - 不含 GITHUB_RUN_ATTEMPT:Re-run 的 run number 不變,沿用的產物與重編的號碼一致。
# - 不用 GITHUB_RUN_ID(約 4.9e10,超出 Android versionCode 上限)。
# - 偏移 1,000,000 要大於兩個商店上既有的最大 build 號(舊算式 RUN_NUMBER*100+ATTEMPT,約 78,000)。
# - 超過 Android versionCode 上限 2,100,000,000 就失敗。
# GITHUB_RUN_NUMBER 是「每個 workflow 檔」各自的計數器:beta 與正式是不同的 App,各自單調即可。
set -eu
offset=1000000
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
