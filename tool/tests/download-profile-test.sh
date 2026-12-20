#!/bin/sh
# 跑 tool/download-profile.rb 的測試(Ruby,假 App Store Connect 回應),並對腳本做 mutation:
# 不看狀態、不看 bundle id、不驗內容、取第一個而非最晚到期，測試都必須轉紅。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
require_file tool/download-profile.rb
ruby tool/tests/download-profile-test.rb
status=$?
[ "$status" = 0 ] || fail=1
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mut() {
  sed "$2" tool/download-profile.rb > "$work/m.rb"
  if cmp -s tool/download-profile.rb "$work/m.rb"; then bad "mutation 沒改到:$1"; return; fi
  if DOWNLOAD_PROFILE_SCRIPT="$work/m.rb" ruby tool/tests/download-profile-test.rb >/dev/null 2>&1; then
    bad "mutation 未被擋下:$1"
  else
    pass "mutation 轉紅:$1"
  fi
}
mut "不看狀態" "s/a\['profileState'\] == 'ACTIVE'/true/"
mut "不看 bundle id" "s/bundles\[ref\] == bundle_id/true/"
mut "不驗內容" "s/content.include?(\"\.#{bundle_id}<\")/true/"
mut "取第一個而非最晚到期" "s/candidates.max_by { |p| p.dig('attributes', 'expirationDate').to_s }/candidates.first/"
mut "不驗 uuid" "s/uuid.match?(UUID)/true/"
[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
