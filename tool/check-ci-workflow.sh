#!/bin/sh
# 守住 CI workflow(mobile.yml)的結構:共用的不變式(concurrency 只能取消同一個 PR 的過期執行)加本 repo 專屬的必要項。
# 用法:tool/check-ci-workflow.sh [workflow 路徑]
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/mobile.yml}"
ruby tool/workflow-guards.rb "$file" --ci --allowed-if tool/workflow-allowed-if/ci.tsv
exec ruby tool/workflow_guard.rb ci "$file"
