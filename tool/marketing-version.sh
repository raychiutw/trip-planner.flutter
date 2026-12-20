#!/bin/sh
# 印出專案版本(x.y.z):VERSION 與 pubspec.yaml 的 `version: x.y.z+n` 的 x.y.z 必須一致,否則失敗。
# 用法:tool/marketing-version.sh [commit]   預設 HEAD,在要算的 repo 裡執行
set -eu
commit="${1:-HEAD}"
git rev-parse --verify --quiet "$commit^{commit}" >/dev/null || { echo "找不到 commit:$commit" >&2; exit 1; }

file_version="$(git show "$commit:VERSION" 2>/dev/null | tr -d '[:space:]')"
pubspec_version="$(git show "$commit:pubspec.yaml" 2>/dev/null | sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' | head -1)"
for v in "$file_version" "$pubspec_version"; do
  printf '%s\n' "$v" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "$commit 的版本不是 x.y.z(VERSION=「${file_version}」、pubspec=「${pubspec_version}」)" >&2; exit 1; }
done
if [ "$file_version" != "$pubspec_version" ]; then
  echo "$commit 的 VERSION($file_version)與 pubspec.yaml($pubspec_version)不一致" >&2
  exit 1
fi
printf '%s\n' "$file_version"
