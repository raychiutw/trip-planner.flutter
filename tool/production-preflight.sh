#!/bin/sh
# 正式 build 開跑前的檢查(mobile-production.yml 的第一關,本機也能跑)。
#   1. 預設值是 production、沒有 stage 網址(tool/app_environment.sh check-release)
#   2. VERSION 與 pubspec.yaml 的版本一致(tool/marketing-version.sh)
#   3. CHANGELOG.md 有這個版本的段落(GitHub Release 的「本版更新」取自它)
#   4. 版本比最近的正式版 tag 大(沒遞增版本就不能發)
#   5. 正式版號 = 這個 commit 的 Beta 版號(tool/beta-version.sh;版號只增不減,#691):測過的 Beta 是幾版,正式就是幾版,
#      只是不帶 beta 字樣;build 號兩顆 App 各自計算。VERSION 落後 Beta 序列(tag+N)就失敗。
#   6. tag v<版本> 與 GitHub Release 都還不存在
#   7. 這個 commit 的 Beta(mobile-beta.yml)已成功上傳:正式版一定是測過的那個 Beta
#   設 TRIPLINE_SKIP_RELEASE_LOOKUP=1 略過 6 的 Release 查詢與 7(本機沒有 gh 或離線)。
# 測試可用 TRIPLINE_CHANGELOG 指向另一份 CHANGELOG。
set -eu
cd "$(dirname "$0")/.."

sh tool/app_environment.sh check-release
version="$(sh tool/marketing-version.sh HEAD)"
sh tool/changelog-section.sh "$version" "${TRIPLINE_CHANGELOG:-CHANGELOG.md}" >/dev/null

latest="$(git tag -l 'v[0-9]*.[0-9]*.[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1 || true)"
if [ -n "$latest" ] && ! sh tool/beta-version.sh greater "$version" "${latest#v}"; then
  echo "版本 $version 沒有比最近的正式版 $latest 大;先遞增 VERSION 與 pubspec.yaml 再發正式版" >&2
  exit 1
fi
beta="$(sh tool/beta-version.sh HEAD)"
if [ "$beta" != "$version" ]; then
  echo "正式版號必須等於這個 commit 的 Beta 版號:Beta 是 ${beta},VERSION 是 ${version}。" >&2
  echo "VERSION 落後 Beta 序列時,發版 PR 要把 VERSION 與 pubspec.yaml 設成大於 ${beta} 的版本(合併後那個 commit 的 Beta 就是 VERSION),測過那個 Beta 再發正式版" >&2
  exit 1
fi
if git rev-parse --verify --quiet "refs/tags/v$version" >/dev/null; then
  echo "tag v$version 已存在,這個版本發過了;先遞增版本號" >&2
  exit 1
fi
if [ "${TRIPLINE_SKIP_RELEASE_LOOKUP:-}" != "1" ]; then
  if gh release view "v$version" >/dev/null 2>&1; then
    echo "GitHub Release v$version 已存在,這個版本發過了;先遞增版本號" >&2
    exit 1
  fi
  sha="$(git rev-parse HEAD)"
  [ "${TRIPLINE_SKIP_BETA_CHECK:-}" = "1" ] && runs=1 || runs="$(gh api "repos/${GITHUB_REPOSITORY:?要有 GITHUB_REPOSITORY(owner/repo)}/actions/workflows/mobile-beta.yml/runs?head_sha=$sha&status=success" --jq '.total_count')"
  if [ "${runs:-0}" -lt 1 ]; then
    echo "這個 commit(${sha})的 Beta 還沒成功上傳:正式版必須是測過的 Beta 同一版。等 Beta 跑完並測過再發;只改文件的 commit 不出 Beta,要從有 Beta 的 commit 發" >&2
    exit 1
  fi
fi
echo "OK:正式版 $version 可以開跑"
