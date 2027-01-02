#!/bin/sh
# tool/release-guards-needed.sh 的測試:在暫存 git repo 造出 PR 的試合併,只有「確定沒動 tool/ 與 .github/」才可印 needed=false;
# 其他事件、歷史不足、git 失敗一律 needed=true(照常跑)。
# RELEASE_GUARDS_NEEDED_SCRIPT 可換成被 mutation 的腳本(本檔最後自己會用)。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
. tool/tests/mutation-helper.sh
script="${RELEASE_GUARDS_NEEDED_SCRIPT:-$PWD/tool/release-guards-needed.sh}"
require_file "$script"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
g() { git -C "$work/repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@" >/dev/null 2>&1; }

# 造 PR 的試合併:master 在分支後又動了 tool/(不算 PR 的變更),PR 動參數列出的檔案。HEAD 停在 merge commit。
pr() { # pr <PR 改的檔案...>
  rm -rf "$work/repo"; mkdir -p "$work/repo/lib" "$work/repo/tool" "$work/repo/.github/workflows" "$work/repo/docs"
  git init -q -b master "$work/repo"
  for f in lib/a.dart tool/a.sh .github/workflows/m.yml docs/tool.md; do echo 1 > "$work/repo/$f"; done
  g add -A; g commit -m base
  g checkout -b pr
  for f in "$@"; do mkdir -p "$(dirname "$work/repo/$f")"; echo 2 > "$work/repo/$f"; done
  g add -A; g commit -m pr
  g checkout master; echo 9 > "$work/repo/tool/other.sh"; g add -A; g commit -m other
  g checkout --detach; g merge --no-ff -m merge pr
}
judge() { out="$(cd "$work/repo" && sh "$script" "$1" 2>/dev/null)"; printf '%s:%s' "$out" "$?"; }

pr lib/a.dart docs/tool.md;       eq "PR 只動 lib 與 docs:不必跑" "$(judge pull_request)" "needed=false:0"
pr lib/a.dart tool/a.sh;          eq "PR 改 tool/:要跑" "$(judge pull_request)" "needed=true:0"
pr tool/tests/new-test.sh;        eq "PR 新增 tool/ 的檔案:要跑" "$(judge pull_request)" "needed=true:0"
pr .github/workflows/m.yml;       eq "PR 改 .github/:要跑" "$(judge pull_request)" "needed=true:0"
pr lib/a.dart; g checkout pr; g rm tool/a.sh; g commit -m rm; g checkout --detach master; g merge --no-ff -m merge pr
eq "PR 刪除 tool/ 的檔案:要跑" "$(judge pull_request)" "needed=true:0"
pr lib/a.dart; g checkout pr; g mv tool/a.sh lib/a.sh; g commit -m mv; g checkout --detach master; g merge --no-ff -m merge pr
eq "PR 把檔案移出 tool/:要跑" "$(judge pull_request)" "needed=true:0"

pr lib/a.dart
eq "push(master 或被 Beta 呼叫):要跑" "$(judge push)" "needed=true:0"
eq "workflow_dispatch(被正式版呼叫):要跑" "$(judge workflow_dispatch)" "needed=true:0"
eq "事件是空字串:要跑" "$(judge '')" "needed=true:0"
g checkout pr
eq "HEAD 不是兩個 parent 的試合併:要跑" "$(judge pull_request)" "needed=true:0"
pr lib/a.dart; mv "$work/repo" "$work/full"; git clone -q --depth 1 "file://$work/full" "$work/repo" 2>/dev/null
eq "歷史只取到一層、看不到 parent:要跑" "$(judge pull_request)" "needed=true:0"
rm -rf "$work/full"
pr lib/a.dart; rm -rf "$work/repo/.git/objects/$(git -C "$work/repo" rev-parse 'HEAD^1^{tree}' | cut -c1-2)"
eq "master 的內容讀不到、無法比對:要跑" "$(judge pull_request)" "needed=true:0"
rm -rf "$work/repo"; mkdir "$work/repo"
eq "不是 git repo:要跑" "$(judge pull_request)" "needed=true:0"

# mutation:把判斷逐條改壞,上面的案例必須轉紅。
if [ -z "${RELEASE_GUARDS_NEEDED_SCRIPT:-}" ]; then
  m() { # m <名稱> <sed 腳本>
    sed_mutation "$1" "$2" "$script" "$work/mutated.sh" || return 0
    expect_fail "mutation:$1" env RELEASE_GUARDS_NEEDED_SCRIPT="$work/mutated.sh" sh tool/tests/release-guards-needed-test.sh
  }
  m "不看事件" 's/^if \[ "$event" != pull_request \]/if false/'
  m "不檢查 parent 數量" 's/^if \[ "$parents" != 2 \]/if false/'
  m "不看 .github/" 's# \.github##'
  m "不看 tool/" 's#-- tool #-- #'
  m "跟 PR head 比,不是跟 master 比" 's/HEAD^1/HEAD^2/'
  m "比對失敗當作沒有變更" 's/needed "無法與 master 比對"/changed=""/'
  m "有變更也說不必跑" 's/^if \[ -n "$changed" \]/if false/'
fi

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
