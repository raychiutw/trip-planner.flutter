#!/bin/sh
# 跑 tool/wait-for-testflight.rb 的測試(Ruby)。
set -eu
exec ruby "$(dirname "$0")/wait-for-testflight-test.rb"
