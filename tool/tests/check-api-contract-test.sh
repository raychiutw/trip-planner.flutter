#!/bin/sh
# tool/check-api-contract.sh 的測試(operations 模式):只提醒,所以每種情況都要以 0 結束,而且「無法確認」不可顯示成最新。
# 來源用 file:// 換掉,不連外網。CHECK_API_CONTRACT_SCRIPT 可換成被 mutation 的腳本(本檔最後自己會用)。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
. tool/tests/mutation-helper.sh
script="${CHECK_API_CONTRACT_SCRIPT:-$PWD/tool/check-api-contract.sh}"
require_file "$script"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 造契約:contract <版號> <jq 改法(可省略)>。基準是 GET /api/a、PUT /api/a、GET /api/b
contract() {
  jq -n --arg v "$1" '{info: {version: $v}, paths: {
    "/api/a": {parameters: [], get: {description: "說明", responses: {"200": {}}}, put: {responses: {"200": {}}}},
    "/api/b": {get: {responses: {"200": {}}}}}} | '"${2:-.}" > "$work/live.json"
}
printf '["GET /api/a","GET /api/b","PUT /api/a"]' > "$work/copy.json"

# check <副本檔>:設定 $out(標準輸出)、$summary(job summary)、$code(結束碼)、$stderr
check() {
  : > "$work/summary.md"
  out="$(GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$work/summary.md" API_CONTRACT_URL="file://$work/live.json" \
    sh "$script" operations "$1" 2> "$work/stderr")"; code=$?
  summary="$(tail -n 1 "$work/summary.md")"; stderr="$(cat "$work/stderr")"
}
latest() { # latest <案例名稱> <版號>
  check "$work/copy.json"
  eq "$1:顯示最新" "$code|$stderr|$out" "0||API 契約的端點清單是最新的(正式版 $2)。"
  eq "$1:寫進 job summary" "$summary" "$out"
}
stale() { # stale <案例名稱> <已退役／新增的內容>
  check "$work/copy.json"
  text="API 契約的端點清單過期(正式版 1.2.3);$2。請更新副本。"
  eq "$1:warning 列出端點" "$code|$stderr|$out" "0||::warning title=API 契約::$text"
  eq "$1:寫進 job summary" "$summary" "$text"
}
unknown() { # unknown <案例名稱> <副本檔>
  check "$2"
  case "$code|$out" in
    "0|::warning title=API 契約::無法確認"*) pass "$1:warning 無法確認" ;;
    *) bad "$1:要以 0 結束並顯示無法確認(實得「$code|$out」)" ;;
  esac
  case "$summary" in 無法確認*) pass "$1:寫進 job summary" ;; *) bad "$1:job summary 沒有「無法確認」(實得「$summary」)" ;; esac
}

contract 1.2.3; latest "完全相同" 1.2.3
contract 9.9.9; latest "只差版號" 9.9.9
contract 1.2.3 '.paths["/api/a"].get.description = "改過"'; latest "只差說明文字" 1.2.3
contract 1.2.3 '.paths["/api/a"].get.responses["409"] = {}'; latest "只改回應(操作清單看不到)" 1.2.3

contract 1.2.3 '.paths["/api/c"] = {get: {}}'; stale "多端點" "新增:GET /api/c"
contract 1.2.3 'del(.paths["/api/b"])'; stale "少端點" "已退役:GET /api/b"
contract 1.2.3 '.paths["/api/a"] |= (.post = .put | del(.put))'; stale "路徑相同、方法改變" "已退役:PUT /api/a;新增:POST /api/a"

printf '<!doctype html><html></html>' > "$work/live.json"; unknown "來源是 HTML" "$work/copy.json"
contract 1.2.3 '.paths = {}'; unknown "來源沒有端點" "$work/copy.json"
rm "$work/live.json"; unknown "來源不存在" "$work/copy.json"
contract 1.2.3; unknown "副本不存在" "$work/none.json"
printf '[]' > "$work/empty.json"; unknown "副本是空陣列" "$work/empty.json"

# repo 內的副本:排序過、不重複,每條都是「方法 路徑」
expect_ok "test/fixtures/api-operations.json 格式正確" jq -e \
  'length > 0 and . == unique and all(test("^(GET|PUT|POST|DELETE|OPTIONS|HEAD|PATCH|TRACE) /"))' test/fixtures/api-operations.json

# mutation:把腳本改壞,上面的案例必須轉紅。
if [ -z "${CHECK_API_CONTRACT_SCRIPT:-}" ]; then
  m() { # m <名稱> <sed 腳本>
    sed_mutation "$1" "$2" "$script" "$work/mutated.sh" || return 0
    expect_fail "mutation:$1" env CHECK_API_CONTRACT_SCRIPT="$work/mutated.sh" sh tool/tests/check-api-contract-test.sh
  }
  m "過期時以 1 結束(會擋合併)" 's/^  exit 0$/  exit 1/'
  m "連不到當作最新" 's/^unknown() {.*/unknown() { report none "API 契約的端點清單是最新的"; }/'
  m "不看方法,只看路徑" 's/"\\(ascii_upcase) \\($p)"/$p/'
  m "不列出已退役的端點" 's/^gone=.*/gone=""/'
  m "不寫 job summary" 's/GITHUB_STEP_SUMMARY/NO_SUMMARY/g'
fi

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
