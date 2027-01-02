#!/bin/sh
# 跑整個 test/ 目錄,先把測試檔合併成少數入口檔以減少重複編譯(tool/merge-test-entries.rb)。CI 用這支;本機可照常用 flutter test。
# 用法:tool/run-tests.sh [flutter test 的選項...]
#
# 入口檔每次重新產生在 build/merged_test、跑完就刪,不入庫,所以不會與測試檔不同步。
# 開始前另外以 find 列出所有 *_test.dart,與「入口檔 import 而且以 group 呼叫的＋單獨跑的」逐一核對,少一個或重複都直接失敗。
set -eu
cd "$(dirname "$0")/.."
entries=build/merged_test
trap 'rm -rf "$entries"' EXIT

targets="$(ruby tool/merge-test-entries.rb "$entries")"

expected="$(find test -name '*_test.dart' | LC_ALL=C sort)"
listed="$({
  printf '%s\n' "$targets" | { grep '^test/' || true; }
  # 每個 `group('<檔案>', tN.main)` 換成同一個入口檔裡 tN 實際 import 的檔案;只 import 沒呼叫的不算
  # shellcheck disable=SC2046
  awk -F"'" '
    FNR == 1 { split("", imported) }
    /^import .* as t[0-9]+;$/ { alias = $3; gsub(/ as |;/, "", alias); path = $2; sub(/^\.\.\/\.\.\//, "", path); imported[alias] = path }
    /^  group\(.*, t[0-9]+\.main\);$/ { alias = $3; gsub(/, |\.main\);/, "", alias); print imported[alias] }
  ' /dev/null $(printf '%s\n' "$targets" | { grep "^$entries/" || true; })
} | LC_ALL=C sort)"
if [ "$listed" != "$expected" ]; then
  echo "測試檔與要跑的清單不一致(漏掉或重複):" >&2
  work="$(mktemp -d)"
  printf '%s\n' "$expected" > "$work/expected"; printf '%s\n' "$listed" > "$work/listed"
  diff "$work/expected" "$work/listed" >&2 || true
  rm -rf "$work"
  exit 1
fi

# 路徑由本 repo 的檔名組成,不含空白
# shellcheck disable=SC2086
flutter test "$@" $targets
