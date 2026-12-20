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
# 正式版號 = 這個 commit 的 Beta 版號(版號只增不減,#691):VERSION 落後 Beta 序列(tag+N)就不能發
git tag v0.50.0
for i in 1 2 3 4; do git commit -q --allow-empty -m "merge $i"; done
setver 0.50.2 0.50.2 0.50.2
expect_fail "VERSION 落後 Beta 序列(Beta 已是 0.50.5,VERSION 0.50.2)" pf
expect_fail_msg "落後時提示 VERSION 至少要設多少" "0.50.5" pf
setver 0.50.6 0.50.6 0.50.6 # 這次 commit 是 tag 後第 6 個 → Beta 0.50.6
expect_ok "VERSION 等於這個 commit 的 Beta 版號" pf
setver 0.51.0 0.51.0 0.51.0
expect_ok "發版 PR 把 VERSION 拉到 Beta 序列之上:Beta 版號就是 VERSION" pf
# 這個 commit 的 Beta 必須已成功上傳(正式版就是測過的那個 Beta);用假的 gh 代替 GitHub API
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
case "$1" in
  release) exit 1 ;;                       # Release 不存在
  api) printf '%s\n' "${FAKE_BETA_RUNS:?}" ;;  # mobile-beta.yml 在這個 commit 成功的次數
  *) exit 2 ;;
esac
GH
chmod +x "$work/bin/gh"
lookup() { PATH="$work/bin:$PATH" TRIPLINE_SKIP_RELEASE_LOOKUP= GITHUB_REPOSITORY=o/r FAKE_BETA_RUNS="$1" sh tool/production-preflight.sh; }
expect_fail_msg "這個 commit 沒有成功的 Beta" "還沒成功上傳" lookup 0
expect_ok "這個 commit 的 Beta 已成功上傳" lookup 1
skip_beta() { PATH="$work/bin:$PATH" TRIPLINE_SKIP_RELEASE_LOOKUP= TRIPLINE_SKIP_BETA_CHECK=1 GITHUB_REPOSITORY=o/r FAKE_BETA_RUNS="$1" sh tool/production-preflight.sh; }
expect_ok "手動選擇略過 Beta 檢查時，沒有成功的 Beta 也能發" skip_beta 0
git tag -d v0.50.0 >/dev/null
printf '%s\n' "$(cat CHANGELOG.md)" > CHANGELOG.md
# 正式的 Dart 預設值被改成 stage 要紅
sedi 's#trip-planner-api-production.lean-lean.workers.dev#trip-planner-api.lean-lean.workers.dev#' lib/api/api_client.dart
git commit -qam "stage default"
expect_fail "Dart 預設值指向 stage" pf
exit "$fail"
