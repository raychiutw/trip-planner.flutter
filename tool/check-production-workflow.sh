#!/bin/sh
# 守住 production workflow 的結構(CI 的 release-guards 與本機都能跑)。兩支一起跑:
#   tool/workflow-guards.rb  共用的不變式(來自 purrdr.ios @ 543036b4)
#   tool/workflow_guard.rb   本 repo 專屬的必要項
# 用法:tool/check-production-workflow.sh [workflow 路徑]
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/mobile-production.yml}"
ruby tool/workflow-guards.rb "$file" --group mobile-production --allowed-if tool/workflow-allowed-if/production.tsv
exec ruby tool/workflow_guard.rb production "$file"
