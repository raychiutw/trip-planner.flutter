#!/bin/sh
# 印出 CHANGELOG.md 裡某個版本那一段(不含標題行)。
# 標題接受 `## X.Y.Z`、`## [X.Y.Z]`,後面可接 ` - 日期`;取到下一個 `## ` 為止(`###` 子標題不算結束)。
# `[Unreleased]` 不是版本。找不到該版本或那一段是空的就以 1 結束、什麼都不印。
# 用法:tool/changelog-section.sh <版本號> [CHANGELOG 路徑]
set -eu

version="${1:?用法:tool/changelog-section.sh <版本號> [CHANGELOG 路徑]}"
file="${2:-CHANGELOG.md}"
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "不是 x.y.z 版本號:$version" >&2; exit 1 ;;
esac

section="$(awk -v v="$version" '
  /^## / {
    if (found) exit
    h = substr($0, 4)
    sub(/^\[/, "", h)
    split(h, parts, /[] ]/)
    if (parts[1] == v) found = 1
    next
  }
  found
' "$file" | sed '/./,$!d')"

if [ -z "$section" ]; then
  echo "$file 沒有 \"## $version\" 的版本說明" >&2
  exit 1
fi
printf '%s\n' "$section"
