#!/bin/sh
# 正式 build 開跑前的檢查(mobile-production.yml 的第一關,本機也能跑)。
#   1. 預設值是 production、沒有 stage 網址(tool/app_environment.sh check-release)
#   2. VERSION 與 pubspec.yaml 的版本一致(tool/marketing-version.sh)
#   3. CHANGELOG.md 有這個版本的段落(GitHub Release 的「本版更新」取自它)
#   4. 版本比最近的正式版 tag 大(沒遞增版本就不能發)
#   5. tag v<版本> 與 GitHub Release 都還不存在;設 TRIPLINE_SKIP_RELEASE_LOOKUP=1 略過 Release 查詢(本機沒有 gh 或離線)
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
if git rev-parse --verify --quiet "refs/tags/v$version" >/dev/null; then
  echo "tag v$version 已存在,這個版本發過了;先遞增版本號" >&2
  exit 1
fi
if [ "${TRIPLINE_SKIP_RELEASE_LOOKUP:-}" != "1" ]; then
  if gh release view "v$version" >/dev/null 2>&1; then
    echo "GitHub Release v$version 已存在,這個版本發過了;先遞增版本號" >&2
    exit 1
  fi
fi
echo "OK:正式版 $version 可以開跑"
