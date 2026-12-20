#!/bin/sh
# 共用守門(tool/workflow-guards.rb,來自 purrdr.ios @ 543036b4)新規則的 mutation:
# with 必須是 mapping、機密不得碰 GITHUB_ENV 等、if 只能列在允許清單、註解不算必要指令。
# 每個 mutation 先確認「真的改到東西」(mutation-helper.sh),再要求對應的 check 腳本轉紅。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
. tool/tests/mutation-helper.sh
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

for k in beta production; do
  wf=".github/workflows/mobile-$k.yml"
  check="tool/check-$k-workflow.sh"
  expect_ok "$k 原檔通過" sh "$check" "$wf"
  m() { # m <名稱> <sed 腳本>
    name="$1"; script="$2"
    sed_mutation "$k:$name" "$script" "$wf" "$work/m.yml" || return 0
    expect_fail "$k mutation:$name" sh "$check" "$work/m.yml"
  }
  m "with 是運算式字串" '/name: Get dependencies/a\
        with: "x"'
  m "步驟 if: false" '/name: Get dependencies/a\
        if: false'
  m "允許清單的條件被改掉" "s/github.run_attempt != '1'/github.run_attempt != '2'/"
  m "新增沒列入允許清單的 if" '/name: Get dependencies/a\
        if: github.event_name == '"'"'push'"'"
  m "機密流進 GITHUB_ENV" '/name: 寫入 iOS 建置機密/,/set -euo pipefail/{/set -euo pipefail/a\
          echo "K=$GOOGLE_MAPS_IOS_API_KEY" >> "$GITHUB_ENV"
}'
  m "機密流進 GITHUB_OUTPUT" '/name: 寫入 iOS 建置機密/,/set -euo pipefail/{/set -euo pipefail/a\
          echo "k=$GOOGLE_MAPS_IOS_API_KEY" >> "$GITHUB_OUTPUT"
}'
  m "機密衍生變數用在沒宣告它的步驟" '/name: Get dependencies/,/run: flutter pub get/{s/run: flutter pub get/run: echo "$GOOGLE_MAPS_IOS_API_KEY"/
}'
done

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
