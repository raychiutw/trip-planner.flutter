#!/bin/sh
# tool/check-build-number.sh <beta|production> 的測試。
#   beta(Beta App,空間獨立):build 號 = GITHUB_RUN_NUMBER
#   production(正式 App,承接舊算式約 78,6xx 的商店最大號):build 號 = 80,000 + GITHUB_RUN_NUMBER
# iOS 與 Android 共用同一支腳本;不含 RUN_ATTEMPT(Re-run 沿用同號)。
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
script="$here/../check-build-number.sh"
require_file "$script"
n() { env_name="$1"; GITHUB_RUN_NUMBER="$2" GITHUB_RUN_ATTEMPT="${3:-1}" sh "$script" "$env_name"; }
eq "beta:run number 1 → 1" "$(n beta 1)" "1"
eq "beta:run number 779 → 779" "$(n beta 779)" "779"
eq "production:run number 1 → 80001" "$(n production 1)" "80001"
eq "production:run number 12 → 80012" "$(n production 12)" "80012"
eq "beta Re-run(attempt 不同)號碼不變" "$(n beta 779 1)" "$(n beta 779 3)"
eq "production Re-run(attempt 不同)號碼不變" "$(n production 12 1)" "$(n production 12 3)"
eq "production attempt 99 也不影響" "$(n production 5 99)" "80005"
eq "上限邊界剛好 2,100,000,000(production)" "$(n production 2099920000)" "2100000000"
expect_fail "production 超過 Android versionCode 上限" n production 2099920001
eq "beta 上限邊界剛好 2,100,000,000" "$(n beta 2100000000)" "2100000000"
expect_fail "beta 超過 Android versionCode 上限" n beta 2100000001
expect_fail "未知環境" n staging 5
expect_fail "沒有環境參數" env GITHUB_RUN_NUMBER=5 sh "$script"
expect_fail "run number 為 0" n beta 0
expect_fail "run number 不是數字" n beta abc
expect_fail "run number 帶前導 0" n beta 007
expect_fail "沒有 run number" env -u GITHUB_RUN_NUMBER sh "$script" beta
# 正式的偏移必須大於舊算式在商店留下的最大號(Mobile CI run 786 時約 78,6xx,取 78,700 為下限)
if [ "$(n production 1)" -gt 78700 ]; then pass "production 偏移大於舊算式已用過的最大號"; else bad "production 偏移太小,會和商店上既有 build 號撞號"; fi
if grep -v '^#' "$script" | grep -q 'RUN_ATTEMPT'; then bad "build 號算式不可含 RUN_ATTEMPT"; else pass "算式不含 RUN_ATTEMPT"; fi
if grep -v '^#' "$script" | grep -q 'RUN_ID'; then bad "build 號算式不可用 RUN_ID(超出 Android 上限)"; else pass "算式不含 RUN_ID"; fi
exit "$fail"
