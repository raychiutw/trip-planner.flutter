#!/bin/sh
# tool/changelog-section.sh 的測試:sh tool/tests/changelog-section-test.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
script="$here/../changelog-section.sh"
require_file "$script"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cl="$work/CHANGELOG.md"
cat > "$cl" <<'MD'
# Changelog

## [Unreleased]

### 新增

- 還沒發的東西

## [0.49.0] - 2026-12-15

### 新增

- 甲

### 修正

- 乙

## 0.48.0 - 2026-12-14

- 丙

## 0.47.0

- 丁

## [0.46.0] - 2026-12-01

## [0.45.0] - 2026-11-30
- 戊
MD
sec() { sh "$script" "$1" "$cl"; }
eq "有方括號與日期的標題" "$(sec 0.49.0 | head -1)" "### 新增"
eq "### 子標題不截斷(含後面的修正段)" "$(sec 0.49.0 | grep -c '^- ')" "2"
eq "不含下一個版本的內容" "$(sec 0.49.0 | grep -c '丙')" "0"
eq "無方括號、有日期" "$(sec 0.48.0)" "- 丙"
eq "只有版本號的標題" "$(sec 0.47.0)" "- 丁"
eq "最後一段取到檔尾" "$(sec 0.45.0)" "- 戊"
expect_fail "缺段落" sec 0.99.0
expect_fail "空段落" sec 0.46.0
expect_fail "[Unreleased] 不是版本" sec Unreleased
expect_fail "版本號只比對整段(0.4 不是 0.49.0 的前綴)" sec 0.4
expect_fail "沒給版本號" sh "$script"
exit "$fail"
