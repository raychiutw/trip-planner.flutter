#!/bin/sh
# 執行上傳(或匯出)指令:只有「連線逾時類」錯誤才等待重試,最多 3 次(間隔 base、2*base 秒,預設 60、120)。
# 做法照 purrdr.ios workflow 的 export_with_retry:用 if 判斷結束碼、不用 `||`、不用 continue-on-error。
#
# 用法:tool/upload-with-retry.sh <upload|check> -- <指令> [參數...]
#   upload:商店回「重複上傳」(App Store ITMS-90189、Play 的 versionCode 已使用)視為已送達、成功。
#   check :不認重複(只是匯出檢查用)。
# 環境變數(測試用):UPLOAD_RETRY_BASE_DELAY(預設 60)、UPLOAD_RETRY_SLEEP(預設 sleep)。
# 結束碼:0 成功(含重複上傳);1 失敗(其他錯誤、或逾時用完 3 次)。
set -eu

mode="${1:-}"
case "$mode" in
  upload|check) shift ;;
  *) echo "用法:$0 <upload|check> -- <指令> [參數...]" >&2; exit 2 ;;
esac
if [ "${1:-}" != "--" ]; then
  echo "用法:$0 <upload|check> -- <指令> [參數...]" >&2
  exit 2
fi
shift
if [ "$#" -eq 0 ]; then
  echo "沒有指定指令" >&2
  exit 2
fi

base="${UPLOAD_RETRY_BASE_DELAY:-60}"
sleeper="${UPLOAD_RETRY_SLEEP:-sleep}"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

attempt=1
while true; do
  if "$@" > "$log" 2>&1; then
    cat "$log"
    exit 0
  fi
  cat "$log"
  if [ "$mode" = upload ]; then
    if grep -qiE 'ITMS-90189|redundant binary upload|already uploaded a build|version code [0-9]+ has already been used|apkUpgradeVersionConflict' "$log"; then
      echo "::warning::商店已經收到這個 build(重複上傳),視為成功"
      exit 0
    fi
  fi
  if [ "$attempt" -ge 3 ]; then
    echo "::error::連線逾時,已重試 3 次仍失敗"
    exit 1
  fi
  if ! grep -qiE 'timed out|timeout|network connection was lost|could not connect|internet connection appears to be offline|service unavailable|temporarily unavailable|connection reset|connection refused|503' "$log"; then
    echo "::error::失敗原因不是連線逾時,不重試"
    exit 1
  fi
  delay=$((attempt * base))
  echo "::warning::連線逾時(第 $attempt 次),$delay 秒後重試"
  "$sleeper" "$delay"
  attempt=$((attempt + 1))
done
