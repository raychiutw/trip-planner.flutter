#!/bin/sh
# 跑 workflow 守門的 mutation 測試(Ruby)。
set -eu
exec ruby "$(dirname "$0")/workflow_guard_test.rb"
