#!/bin/sh
# 跑 tool/next-build-number.rb 的測試(Ruby,假商店回應),並對腳本做 mutation:
# 改成只看一邊、失敗時退回 run number、拿掉起點、拿掉上限,測試都必須轉紅。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
require_file tool/next-build-number.rb
ruby tool/tests/next-build-number-test.rb
status=$?
[ "$status" = 0 ] || fail=1
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# mut 名稱 sed表達式:改出變異腳本,要求測試轉紅
mut() {
  sed "$2" tool/next-build-number.rb > "$work/m.rb"
  if cmp -s tool/next-build-number.rb "$work/m.rb"; then bad "mutation 沒改到:$1"; return; fi
  if NEXT_BUILD_NUMBER_SCRIPT="$work/m.rb" ruby tool/tests/next-build-number-test.rb >/dev/null 2>&1; then
    bad "mutation 未被擋下:$1"
  else
    pass "mutation 轉紅:$1"
  fi
}
mut "只看 ASC 一邊" 's/\[asc_max, play_max, start - 1\].max/[asc_max, start - 1].max/'
mut "只看 Play 一邊" 's/\[asc_max, play_max, start - 1\].max/[play_max, start - 1].max/'
mut "失敗時退回 run number" 's/    warn "next-build-number: #{e.message}"/    puts ENV.fetch("GITHUB_RUN_NUMBER", "1"); exit 0/'
mut "拿掉起點" 's/\[asc_max, play_max, start - 1\].max/[asc_max, play_max].max/'
mut "拿掉上限" 's/ if n > LIMIT$//'
mut "不算 bundle" 's/bundles_max = .*/bundles_max = 0/'
mut "ASC 不跟分頁" "s/url = body.dig('links', 'next')/url = nil/"
[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
