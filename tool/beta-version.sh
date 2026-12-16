#!/bin/sh
# beta build 的版本號(照 purrdr.ios 的 beta-version.sh):建置時算出、不 commit 進 master。
#   版本號 = max(tag 算法, 專案版本)(以 x.y.z 數字比較):
#     tag 算法:最近一個正式版 tag(v<x.y.z>,必須是該 commit 的祖先)的 x.y.(z + N),
#       N = 該 tag 之後、該 commit 沿 first-parent 的 commit 數(master 上等於 tag 之後合併的 PR 數)。
#     專案版本:該 commit 的 VERSION 檔(x.y.z)。pubspec.yaml 與它是否一致由 tool/marketing-version.sh 守。
#   所以發版 PR 已把 VERSION 遞增到新版、tag 還停在舊版時,beta 就是新版本號;兩個正式版之間 VERSION 不大於 tag 算法結果,每次合併遞增。
#   Beta 與正式是不同的 App,版本號互不相干;同一個版本號可有多個 build(build 號見 tool/check-build-number.sh)。
#   該 commit 沒有 VERSION 檔(測試用的暫存 repo)時只用 tag 算法。
# 用法:
#   tool/beta-version.sh [commit]           印出 beta 版本號(預設 HEAD);在要算的 repo 裡執行
#   tool/beta-version.sh greater A B        A 的 x.y.z 嚴格大於 B 時 exit 0,否則 exit 1
# 找不到正式版 tag 就失敗(beta workflow 的 checkout 要有 fetch-depth: 0 與 fetch-tags)。
# 結果是 x.y.z 三段純數字,以 --build-name 傳給 flutter(iOS 的 CFBundleShortVersionString 與 Android 的 versionName 都吃它)。
set -eu

greater() { # A B:A > B
  a="$1"; b="$2"
  for v in "$a" "$b"; do
    printf '%s\n' "$v" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "不是 x.y.z 版本號:$v" >&2; return 2; }
  done
  [ "$a" != "$b" ] && [ "$(printf '%s\n%s\n' "$a" "$b" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$a" ]
}

if [ "${1:-}" = "greater" ]; then
  greater "${2:?用法:$0 greater A B}" "${3:?用法:$0 greater A B}"
  exit $?
fi

commit="${1:-HEAD}"
git rev-parse --verify --quiet "$commit^{commit}" >/dev/null || { echo "找不到 commit:$commit" >&2; exit 1; }

tag="$(git tag --merged "$commit" -l 'v[0-9]*.[0-9]*.[0-9]*' \
  | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' \
  | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1 || true)"
if [ -z "$tag" ]; then
  echo "$commit 之前沒有正式版 tag(v<x.y.z>):算不出 beta 版本號;checkout 要 fetch-depth: 0 並取回 tag" >&2
  exit 1
fi

base="${tag#v}"
major="${base%%.*}"; rest="${base#*.}"; minor="${rest%%.*}"; patch="${rest#*.}"
count="$(git rev-list --count --first-parent "$tag..$commit")"
computed="$major.$minor.$((patch + count))"

if git cat-file -e "$commit:VERSION" 2>/dev/null; then
  project="$(git show "$commit:VERSION" | tr -d '[:space:]')"
  printf '%s\n' "$project" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "$commit 的 VERSION 不是 x.y.z:$project" >&2; exit 1; }
  if greater "$project" "$computed"; then computed="$project"; fi
fi
printf '%s\n' "$computed"
