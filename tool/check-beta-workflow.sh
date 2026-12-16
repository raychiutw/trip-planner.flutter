#!/bin/sh
# 守住 beta workflow 的結構(CI 的 release-guards 與本機都能跑)。兩支一起跑:
#   tool/workflow-guards.rb  共用的四條不變式(不容錯、鎖 commit、機密只在步驟層 env、concurrency)
#   tool/workflow_guard.rb   本 repo 專屬的必要項
# 用法:tool/check-beta-workflow.sh [workflow 路徑]
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/mobile-beta.yml}"
ruby tool/workflow-guards.rb "$file" --group mobile-beta
exec ruby tool/workflow_guard.rb beta "$file"
