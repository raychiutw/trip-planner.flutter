#!/bin/sh
# 這次 CI 要不要跑發版相關腳本與 workflow 的守門(tool/tests/*-test.sh)。
# 用法:tool/release-guards-needed.sh <事件名稱>(在 checkout 的根目錄執行;PR 需要 fetch-depth: 2)
# 標準輸出只有一行 needed=true 或 needed=false(給 GITHUB_OUTPUT),理由寫到標準錯誤。
#
# 只有「pull_request 的試合併(兩個 parent)與它的 master 相比,確定沒動 tool/ 與 .github/」才是 needed=false;
# 其他事件(push、被 Beta／正式版呼叫)、歷史不足或 git 失敗一律 needed=true。
set -eu
event="${1-}"

needed() { echo "跑發版守門:$1" >&2; echo "needed=true"; exit 0; }

if [ "$event" != pull_request ]; then needed "不是 PR(${event:-沒有事件名稱})"; fi
if ! commits="$(git rev-list --no-walk --parents HEAD)"; then needed "讀不到 HEAD"; fi
parents="$(printf '%s' "$commits" | awk '{print NF - 1}')"
if [ "$parents" != 2 ]; then needed "HEAD 不是 PR 的試合併"; fi
if ! changed="$(git diff --name-only --no-renames HEAD^1 HEAD -- tool .github)"; then needed "無法與 master 比對"; fi
if [ -n "$changed" ]; then needed "有變更 $(printf '%s' "$changed" | head -1)"; fi

echo "PR 沒有動 tool/ 與 .github/,不必跑發版守門" >&2
echo "needed=false"
