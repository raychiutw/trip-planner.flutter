#!/bin/sh
# tool/production-preflight.sh 的測試:在暫存 repo 造出各種情境。
set -u
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
repo="$(cd "$here/../.." && pwd)"
require_file "$repo/tool/production-preflight.sh"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cd "$work" && git init -q -b master r && cd r
git config user.email t@t; git config user.name t; git config commit.gpgsign false
cp -R "$repo/lib" lib; mkdir -p tool ios/Flutter android/app
cp "$repo"/tool/*.sh tool/; cp "$repo"/ios/Flutter/*.xcconfig ios/Flutter/; cp "$repo/android/app/build.gradle.kts" android/app/
export TRIPLINE_SKIP_RELEASE_LOOKUP=1
setver() { # VERSION pubspec CHANGELOG 標題
  printf '%s\n' "$1" > VERSION
  printf 'name: x\nversion: %s+1\n' "$2" > pubspec.yaml
  printf '# Changelog\n\n## [%s] - 2026-12-16\n\n- 改了東西\n' "$3" > CHANGELOG.md
  git add -A; git commit -q -m "ver $1" --allow-empty
}
pf() { sh tool/production-preflight.sh; }
setver 0.49.0 0.49.0 0.49.0; git tag v0.49.0
expect_fail "版本與最近 tag 相同(還沒遞增版本)" pf
setver 0.50.0 0.50.0 0.50.0
expect_ok "版本大於最近 tag、各項一致" pf
setver 0.50.0 0.50.1 0.50.0
expect_fail "VERSION 與 pubspec 不一致" pf
setver 0.50.0 0.50.0 0.49.9
expect_fail "CHANGELOG 沒有該版本段落" pf
setver 0.50.0 0.50.0 0.50.0
git tag v0.50.0
expect_fail "v0.50.0 tag 已存在" pf
git tag -d v0.50.0 >/dev/null
printf '%s\n' "$(cat CHANGELOG.md)" > CHANGELOG.md
# 正式的 Dart 預設值被改成 stage 要紅
sedi 's#trip-planner-api-production.lean-lean.workers.dev#trip-planner-api.lean-lean.workers.dev#' lib/api/api_client.dart
git commit -qam "stage default"
expect_fail "Dart 預設值指向 stage" pf
exit "$fail"
