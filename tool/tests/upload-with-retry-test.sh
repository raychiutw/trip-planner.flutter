#!/bin/sh
# tool/upload-with-retry.sh 的測試:用假指令模擬「逾時、重複上傳、其他錯誤」,斷言重試次數與結束碼。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
script=tool/upload-with-retry.sh
require_file "$script"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export UPLOAD_RETRY_DELAY=0

# 假指令:依序讀 $work/script 每行的「輸出|結束碼」,每呼叫一次消耗一行,並計次到 $work/count。
cat > "$work/fake.sh" <<'FAKE'
#!/bin/sh
n=$(( $(cat "$WORK/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$WORK/count"
line="$(sed -n "${n}p" "$WORK/script")"
printf '%s\n' "${line%|*}"
exit "${line##*|}"
FAKE
chmod +x "$work/fake.sh"
export WORK="$work"

run() { # run <mode> <腳本內容...>;印結束碼
  mode="$1"; shift
  : > "$work/script"; rm -f "$work/count"
  for l in "$@"; do printf '%s\n' "$l" >> "$work/script"; done
  sh "$script" "$mode" -- "$work/fake.sh" >/dev/null 2>&1
  echo $?
}
calls() { cat "$work/count" 2>/dev/null || echo 0; }

eq "成功:只呼叫一次、結束碼 0" "$(run upload 'ok|0')" 0
eq "成功:呼叫次數 1" "$(calls)" 1

eq "逾時一次後成功:結束碼 0" "$(run upload 'The network connection was lost.|1' 'ok|0')" 0
eq "逾時一次後成功:呼叫 2 次" "$(calls)" 2

eq "逾時兩次:放棄、結束碼 1" "$(run upload 'The request timed out.|1' 'The request timed out.|1' 'ok|0')" 1
eq "逾時兩次:只呼叫 2 次(不超過上限)" "$(calls)" 2

sh "$script" upload -- sh -c 'test -f "$1" && { echo "invalid signature"; exit 1; }; : > "$1"; echo "The request timed out."; exit 1' _ "$work/first" > "$work/out" 2>&1
if grep -q '失敗原因不是連線逾時' "$work/out"; then pass "重試後遇到其他錯誤:照實回報原因"; else bad "重試後遇到其他錯誤:照實回報原因"; fi

eq "其他錯誤:立即失敗" "$(run upload 'invalid signature|1' 'ok|0')" 1
eq "其他錯誤:只呼叫 1 次(不重試)" "$(calls)" 1

eq "upload 模式的重複上傳視為成功" "$(run upload 'ITMS-90189 Redundant Binary Upload|1')" 0
eq "upload 模式的重複上傳:不重試" "$(calls)" 1
eq "Play 的 versionCode 重複視為成功" "$(run upload 'Version code 1000005 has already been used|1')" 0
eq "check 模式的重複不算成功" "$(run check 'ITMS-90189 Redundant Binary Upload|1')" 1

eq "指令把錯誤碼原樣傳出(其他錯誤退出碼 3 仍是失敗)" "$(run upload 'boom|3')" 1

# 會重試的明確樣本(每個都先逾時、再成功:呼叫 2 次)
for sample in \
  'error: The request timed out.' \
  'NSURLErrorDomain Code=-1001' \
  'NSURLErrorDomain Code=-1005 "The network connection was lost."' \
  'The Internet connection appears to be offline.' \
  'Could not connect to the server.' \
  'Net::ReadTimeout with #<TCPSocket:(closed)>' \
  'Net::OpenTimeout: execution expired' \
  'Faraday::ConnectionFailed: Connection refused' \
  'Connection reset by peer' \
  'googleapi: Error 503: HTTP 503 backendError' \
  'status: 503' \
  '503 Service Unavailable'; do
  r="$(run upload "$sample|1" 'ok|0')"
  eq "重試樣本:$sample" "$r:$(calls)" "0:2"
done

# 不可重試的樣本(立即失敗,只呼叫 1 次):看起來像但不是連線逾時
for sample in \
  'build number 1000503 was rejected' \
  'error 5030: invalid bundle' \
  'The provisioning profile timeout setting is invalid' \
  'invalid signature' \
  'HTTP 401 Unauthorized' \
  'HTTP 5031' \
  'NSURLErrorDomain Code=-10010' \
  'Version 503.1 is not supported'; do
  r="$(run upload "$sample|1" 'ok|0')"
  eq "不重試樣本:$sample" "$r:$(calls)" "1:1"
done

# 間隔:不設 UPLOAD_RETRY_DELAY 時只等一次、60 秒
cat > "$work/sleep" <<'S'
#!/bin/sh
echo "$1" >> "$WORK/sleeps"
S
chmod +x "$work/sleep"
rm -f "$work/sleeps"; : > "$work/script"; rm -f "$work/count"
printf '%s\n' 'The request timed out.|1' 'ok|0' > "$work/script"
env -u UPLOAD_RETRY_DELAY UPLOAD_RETRY_SLEEP="$work/sleep" sh "$script" upload -- "$work/fake.sh" >/dev/null 2>&1
eq "重試間隔 60 秒" "$(tr '\n' ' ' < "$work/sleeps")" "60 "

# 參數錯誤
expect_fail "沒有指令:失敗" sh "$script" upload --
expect_fail "不認得的 mode:失敗" sh "$script" bogus -- true

# 守門:腳本本身不可有 || 與 set +e(照 workflow 的規則)
if grep -vE '^\s*#' "$script" | grep -q '||'; then bad "腳本不可含 ||"; else pass "腳本不含 ||"; fi
if grep -qE 'set \+e' "$script"; then bad "腳本不可 set +e"; else pass "腳本不含 set +e"; fi

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
