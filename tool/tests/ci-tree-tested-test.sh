#!/bin/sh
# tool/ci-tree-tested.sh 的測試:用假的 gh(讀 JSON 檔、以 jq 執行腳本給的 --jq)造出各種 commit 與 CI 紀錄。
# 只有「tree 與 CI 全部通過的 PR 完全相同」才可印 tested=true;其他情況一律 tested=false 且結束碼 0(照常跑完整驗證)。
# CI_TREE_TESTED_SCRIPT 可換成被 mutation 的腳本(本檔最後自己會用)。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
. tool/tests/mutation-helper.sh
script="${CI_TREE_TESTED_SCRIPT:-tool/ci-tree-tested.sh}"
require_file "$script"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
export API="$work/api"

# 假 gh:`gh api <路徑> --jq <式>`;路徑對到 $API 下的檔名,沒有那個檔就像 API 失敗一樣回 1。
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
[ "$1" = api ] && [ "$3" = --jq ] || exit 2
case "$2" in
  repos/o/r/commits/*) f="commit-${2##*/}" ;;
  "repos/o/r/compare/base1...head1?per_page=1") f=compare ;;
  "repos/o/r/actions/workflows/mobile.yml/runs?head_sha=head1&event=pull_request&per_page=100") f=runs ;;
  *) echo "沒預期的路徑:$2" >&2; exit 2 ;;
esac
[ -f "$API/$f" ] || { echo "HTTP 502" >&2; exit 1; }
jq -r "$4" "$API/$f"
GH
chmod +x "$work/bin/gh"

run_json() { printf '{"head_sha":"head1","event":"pull_request","status":"%s","conclusion":%s}' "$1" "$2"; }
ok_run="$(run_json completed '"success"')"
# 預設情境:master 的 merge commit m1(base1 + head1),tree 相同、base1 已在 head1 裡、PR 的 CI 通過。
reset() {
  rm -rf "$API"; mkdir -p "$API"
  echo '{"commit":{"tree":{"sha":"treeA"}},"parents":[{"sha":"base1"},{"sha":"head1"}]}' > "$API/commit-m1"
  echo '{"commit":{"tree":{"sha":"treeA"}},"parents":[{"sha":"base1"}]}' > "$API/commit-head1"
  echo '{"merge_base_commit":{"sha":"base1"}}' > "$API/compare"
  runs "$ok_run"
}
runs() { # runs [run JSON...]
  n=$#; list=""
  for r in "$@"; do list="$list${list:+,}$r"; done
  printf '{"total_count":%s,"workflow_runs":[%s]}' "$n" "$list" > "$API/runs"
}
judge() { out="$(PATH="$work/bin:$PATH" sh "$script" o/r m1 2>/dev/null)"; printf '%s:%s' "$out" "$?"; }

reset;                                  eq "tree 相同且 PR 的 CI 通過:不必重跑" "$(judge)" "tested=true:0"
reset; runs "$ok_run" "$ok_run";        eq "PR 的 CI 跑過兩次都通過:不必重跑" "$(judge)" "tested=true:0"

reset; echo '{"commit":{"tree":{"sha":"treeB"}},"parents":[]}' > "$API/commit-head1"
eq "tree 不同:完整跑" "$(judge)" "tested=false:0"
reset; echo '{"merge_base_commit":{"sha":"older"}}' > "$API/compare"
eq "PR 沒有包含當時的 master(CI 測的內容無法確定):完整跑" "$(judge)" "tested=false:0"
reset; echo '{"commit":{"tree":{"sha":"treeA"}},"parents":[{"sha":"base1"}]}' > "$API/commit-m1"
eq "直接 push(只有一個 parent):完整跑" "$(judge)" "tested=false:0"
reset; echo '{"commit":{"tree":{"sha":"treeA"}},"parents":[{"sha":"base1"},{"sha":"head1"},{"sha":"head2"}]}' > "$API/commit-m1"
eq "三個 parent 的合併:完整跑" "$(judge)" "tested=false:0"

reset; runs;                                                eq "PR 沒有 CI 紀錄:完整跑" "$(judge)" "tested=false:0"
reset; runs "$(run_json completed '"failure"')";            eq "PR 的 CI 失敗:完整跑" "$(judge)" "tested=false:0"
reset; runs "$(run_json completed '"cancelled"')";          eq "PR 的 CI 被取消:完整跑" "$(judge)" "tested=false:0"
reset; runs "$(run_json in_progress null)";                 eq "PR 的 CI 還在跑:完整跑" "$(judge)" "tested=false:0"
reset; runs "$ok_run" "$(run_json completed '"failure"')";  eq "PR 的 CI 一次通過一次失敗:完整跑" "$(judge)" "tested=false:0"
reset; printf '{"total_count":101,"workflow_runs":[%s]}' "$ok_run" > "$API/runs"
eq "CI 紀錄沒有全部取回:完整跑" "$(judge)" "tested=false:0"

for f in commit-m1 commit-head1 compare runs; do
  reset; rm "$API/$f";                  eq "$f 查詢失敗:完整跑" "$(judge)" "tested=false:0"
  reset; echo '{}' > "$API/$f";         eq "$f 回應缺欄位:完整跑" "$(judge)" "tested=false:0"
  reset; echo 'not json' > "$API/$f";   eq "$f 回應不是 JSON:完整跑" "$(judge)" "tested=false:0"
done
reset; echo '{"parents":[{"sha":"base1"},{"sha":"head1"}]}' > "$API/commit-m1"; echo '{}' > "$API/commit-head1"
eq "兩邊都查不到 tree(空值不算相同):完整跑" "$(judge)" "tested=false:0"
expect_fail "沒有參數:失敗" sh "$script"

# mutation:把判斷逐條改壞,上面的案例必須轉紅。
if [ -z "${CI_TREE_TESTED_SCRIPT:-}" ]; then
  m() { # m <名稱> <sed 腳本>
    sed_mutation "$1" "$2" "$script" "$work/mutated.sh" || return 0
    expect_fail "mutation:$1" env CI_TREE_TESTED_SCRIPT="$work/mutated.sh" sh tool/tests/ci-tree-tested-test.sh
  }
  m "不比對 tree" 's/^if \[ "$head_tree" != "$tree" \]/if false/'
  m "不檢查 PR 是否包含當時的 master" 's/^if \[ "$merge_base" != "$base" \]/if false/'
  m "不檢查 parent 數量" 's/^if \[ "$parents" != 2 \]/if false/'
  m "兩邊都查不到 tree 也算相同" 's|// "-"|// "null"|'
  m "不看 CI 結果" 's/^if \[ "$ci" != passed \]/if false/'
  m "任一次通過就算" 's/| all)/| any)/'
  m "不檢查 CI 紀錄是否取全" 's/\.total_count == /0 == 0 * /'
fi

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
