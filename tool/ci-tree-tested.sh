#!/bin/sh
# 合併進 master 的 commit,內容(git tree)是否與「CI 已全部通過的 PR」完全相同;相同就不必在 master 再跑一次同樣的 CI。
# 用法:tool/ci-tree-tested.sh <owner/repo> <commit>(需要 gh 與 GH_TOKEN:contents: read、actions: read)
# 標準輸出只有一行 tested=true 或 tested=false(給 GITHUB_OUTPUT),理由寫到標準錯誤。
#
# tested=true 要以下全部成立,任何一項不成立、查不到或 API 失敗都是 tested=false(照常跑完整驗證):
#   1. commit 剛好有兩個 parent(merge commit;squash 與直接 push 的一般 commit 都不是)
#   2. commit 的 tree 與第二個 parent(PR head)的 tree 相同
#   3. 第一個 parent(合併前的 master)已包含在 PR head 裡。pull_request 的 CI 測的是「PR 與當時 master 的試合併」,
#      不是 PR head;PR 已包含合併前的 master 時,試合併的內容才必定等於 PR head。
#   4. PR head 的 mobile.yml(pull_request 事件)至少一次,而且每一次都成功
# 這支只決定 master 的 push 要不要重跑 CI;Beta 與正式版部署前的「PR 的 CI 已通過」是各自 workflow 的 check job,兩者互不影響。
set -eu
repo="${1:?用法:$0 <owner/repo> <commit>}"
commit="${2:?用法:$0 <owner/repo> <commit>}"

full() { echo "照常跑完整驗證:$1" >&2; echo "tested=false"; exit 0; }

if ! line="$(gh api "repos/$repo/commits/$commit" --jq '[.commit.tree.sha, (.parents | length), .parents[0].sha, .parents[1].sha] | map(. // "-") | join(" ")')"; then
  full "查不到 commit $commit"
fi
read -r tree parents base head <<EOF
$line
EOF
if [ "$parents" != 2 ]; then full "不是兩個 parent 的 merge commit"; fi

if ! head_tree="$(gh api "repos/$repo/commits/$head" --jq '.commit.tree.sha')"; then full "查不到 PR head $head"; fi
if [ "$head_tree" != "$tree" ]; then full "內容與 PR head 不同"; fi

if ! merge_base="$(gh api "repos/$repo/compare/$base...$head?per_page=1" --jq '.merge_base_commit.sha')"; then full "無法比對 PR 與合併前的 master"; fi
if [ "$merge_base" != "$base" ]; then full "PR 沒有包含合併前的 master"; fi

if ! ci="$(gh api "repos/$repo/actions/workflows/mobile.yml/runs?head_sha=$head&event=pull_request&per_page=100" \
  --jq 'if (.workflow_runs | length) > 0 and .total_count == (.workflow_runs | length) and ([.workflow_runs[] | .status == "completed" and .conclusion == "success"] | all) then "passed" else "no" end')"; then
  full "查不到 PR 的 CI 紀錄"
fi
if [ "$ci" != passed ]; then full "PR 的 CI 沒有全部通過"; fi

echo "內容與 PR head $head 相同,而且 PR 的 CI 已通過" >&2
echo "tested=true"
