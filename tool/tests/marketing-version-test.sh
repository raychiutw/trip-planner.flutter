#!/bin/sh
# tool/marketing-version.sh 的測試:VERSION 與 pubspec.yaml 的 x.y.z 必須一致。
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
script="$here/../marketing-version.sh"
require_file "$script"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cd "$work" && git init -q -b master r && cd r
git config user.email t@t; git config user.name t; git config commit.gpgsign false
put() { # VERSION 內容 pubspec 版本行
  printf '%s\n' "$1" > VERSION
  printf 'name: x\nversion: %s\n' "$2" > pubspec.yaml
  git add -A; git commit -q -m "v $1 $2"
}
put 0.49.0 0.49.0+94
eq "一致時印出版本" "$(sh "$script" HEAD)" "0.49.0"
eq "不帶參數預設 HEAD" "$(sh "$script")" "0.49.0"
put 0.50.0 0.49.0+95
expect_fail "VERSION 與 pubspec 不一致" sh "$script" HEAD
eq "較早的 commit 仍可讀" "$(sh "$script" HEAD~1)" "0.49.0"
put 0.50.0 0.50.0
eq "修好後通過" "$(sh "$script")" "0.50.0"
put 0.50 0.50+1
expect_fail "不是 x.y.z" sh "$script" HEAD
put 0.50.0 0.50.0
printf 'name: x\n' > pubspec.yaml; git add -A; git commit -q -m nopubspec
expect_fail "pubspec 沒有 version" sh "$script" HEAD
expect_fail "不存在的 commit" sh "$script" nonexistent
exit "$fail"
