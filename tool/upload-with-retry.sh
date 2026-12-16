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

# 會重試的明確錯誤型態(其他一律立即失敗)。樣本在 tool/tests/upload-with-retry-test.sh。
#   xcodebuild／altool(NSURLError):The request timed out(-1001)、Could not connect to the server(-1004)、
#     The network connection was lost(-1005)、The Internet connection appears to be offline(-1009)
#   fastlane／Google API(Ruby):Net::ReadTimeout、Net::OpenTimeout、Faraday::TimeoutError、Faraday::ConnectionFailed、execution expired
#   連線被對方重設:Connection reset by peer
#   HTTP 503 只認「狀態碼」寫法(HTTP 503、status 503、503 Service Unavailable),不認任意含 503 的數字或字串
retryable='The request timed out|NSURLErrorDomain Code=-(1001|1004|1005|1009)\b|The network connection was lost|The Internet connection appears to be offline|Could not connect to the server|Net::(ReadTimeout|OpenTimeout)|Faraday::(TimeoutError|ConnectionFailed)|execution expired|Connection reset by peer|(HTTP|[Ss]tatus)[ :=/]+503\b|\b503 Service Unavailable'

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
  if ! grep -qE "$retryable" "$log"; then
    echo "::error::失敗原因不是連線逾時,不重試"
    exit 1
  fi
  delay=$((attempt * base))
  echo "::warning::連線逾時(第 $attempt 次),$delay 秒後重試"
  "$sleeper" "$delay"
  attempt=$((attempt + 1))
done
