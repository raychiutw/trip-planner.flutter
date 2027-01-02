#!/bin/sh
# 提醒 repo 內的 API 契約副本有沒有落後正式版。只提醒:一律以 0 結束,不擋合併。
# 用法:check-api-contract.sh openapi|paths|operations <副本檔>
# 契約的網址、版本與雜湊定義:trip-planner-api 的 docs/api-contract.md。API_CONTRACT_URL 可改來源(測試用,可給 file://)。
set -u
mode="$1"; copy="$2"
url="${API_CONTRACT_URL:-https://trip-planner-api-production.lean-lean.workers.dev/openapi.json}"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

# $1:warning、notice 或 none;$2:一行內容
report() {
  if [ "${GITHUB_ACTIONS:-}" = true ] && [ "$1" != none ]; then echo "::$1 title=API 契約::$2"; else echo "$2"; fi
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then printf '### API 契約\n\n%s\n' "$2" >> "$GITHUB_STEP_SUMMARY"; fi
  exit 0
}
unknown() { report warning "無法確認 API 契約有沒有過期:$1。"; }

curl -fsS --connect-timeout 5 --max-time 20 -o "$work/live.json" "$url" 2>/dev/null || unknown "連不到正式環境的 /openapi.json"
version="$(jq -er 'select((.paths | length) > 0) | .info.version | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' "$work/live.json" 2>/dev/null)" || unknown "正式環境的回應不是看得懂的契約"

OPS='[.paths | to_entries[] | .key as $p | .value | keys[] | select(IN("get","put","post","delete","options","head","patch","trace")) | "\(ascii_upcase) \($p)"] | sort'
case "$mode" in
  openapi) mine="$OPS"; live="$OPS" ;;
  paths) mine='if type == "array" and length > 0 then sort else error("") end'; live='.paths | keys' ;;
  operations) mine='if type == "array" and length > 0 then sort else error("") end'; live="$OPS" ;;
  *) unknown "不認得的模式 $mode" ;;
esac
jq -r "($mine)[]" "$copy" > "$work/mine" 2>/dev/null && [ -s "$work/mine" ] || unknown "讀不懂副本 $copy"
jq -r "($live)[]" "$work/live.json" > "$work/live" 2>/dev/null || unknown "正式環境的回應不是看得懂的契約"
LC_ALL=C sort -o "$work/mine" "$work/mine"; LC_ALL=C sort -o "$work/live" "$work/live"
join_lines() { awk '{ s = s (NR > 1 ? "、" : "") $0 } END { print s }'; }
gone="$(LC_ALL=C comm -23 "$work/mine" "$work/live" | join_lines)"
new="$(LC_ALL=C comm -13 "$work/mine" "$work/live" | join_lines)"
detail="${gone:+;已退役:$gone}${new:+;新增:$new}"

if [ "$mode" = openapi ]; then
  FULL='del(.info.version)'
  SHAPE="$FULL"' | walk(if type == "object" then with_entries(select((.key != "description" and .key != "summary") or (.value | type) != "string")) else . end)'
  same() { [ "$(jq -cS "$1" "$copy")" = "$(jq -cS "$1" "$work/live.json")" ]; }
  old="$(jq -r '.info.version' "$copy")"
  if same "$FULL"; then report none "API 契約是最新的:內容與正式版 $version 相同(副本取自 $old)。"
  elif same "$SHAPE"; then report notice "API 契約只有說明文字不同:副本取自 $old,正式版是 ${version}。"
  else report warning "API 契約過期:副本取自 $old,正式版是 $version${detail:-;端點相同,但欄位或回應不同}。請更新副本。"; fi
fi
if [ -z "$detail" ]; then report none "API 契約的端點清單是最新的(正式版 $version)。"; fi
report warning "API 契約的端點清單過期(正式版 $version)${detail}。請更新副本。"
