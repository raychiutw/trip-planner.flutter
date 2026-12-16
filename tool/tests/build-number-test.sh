#!/bin/sh
# tool/check-build-number.sh 的測試:build 號 = 1,000,000 + GITHUB_RUN_NUMBER,iOS 與 Android 共用。
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
script="$here/../check-build-number.sh"
require_file "$script"
n() { GITHUB_RUN_NUMBER="$1" GITHUB_RUN_ATTEMPT="${2:-1}" sh "$script"; }
eq "run number 1" "$(n 1)" "1000001"
eq "run number 779" "$(n 779)" "1000779"
eq "Re-run(attempt 不同)號碼不變" "$(n 779 1)" "$(n 779 3)"
eq "attempt 99 也不影響" "$(n 5 99)" "1000005"
eq "上限邊界剛好 2,100,000,000" "$(n 2099000000)" "2100000000"
expect_fail "超過 Android versionCode 上限" n 2099000001
expect_fail "run number 為 0" n 0
expect_fail "run number 不是數字" n abc
expect_fail "run number 帶前導 0" n 007
expect_fail "沒有 run number" env -u GITHUB_RUN_NUMBER sh "$script"
if grep -v '^#' "$script" | grep -q 'RUN_ATTEMPT'; then bad "build 號算式不可含 RUN_ATTEMPT"; else pass "算式不含 RUN_ATTEMPT"; fi
if grep -v '^#' "$script" | grep -q 'RUN_ID'; then bad "build 號算式不可用 RUN_ID(超出 Android 上限)"; else pass "算式不含 RUN_ID"; fi
exit "$fail"
