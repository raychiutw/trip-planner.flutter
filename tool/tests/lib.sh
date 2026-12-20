#!/bin/sh
# tool/tests 共用的小工具(被各測試 source)。
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
eq() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1(預期「$3」,實得「$2」)"; fi; }
expect_ok() { name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name(預期通過卻失敗)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }
# 預期失敗,且輸出含指定字串(確認失敗原因與提示,不是別的錯)
expect_fail_msg() { name="$1"; needle="$2"; shift 2; if out="$("$@" 2>&1)"; then bad "$name(預期失敗卻通過)"; elif printf '%s' "$out" | grep -qF -- "$needle"; then pass "$name"; else bad "$name(失敗訊息沒有「${needle}」:${out})"; fi; }
# 被測腳本不存在時直接紅燈(否則 expect_fail 會因為「找不到檔案」而恆真)。
require_file() { [ -f "$1" ] || { bad "找不到被測檔案 $1"; exit 1; }; }
# 可攜的 sed -i(BSD 與 GNU 的 -i 語法不同):sedi <sed 表達式> <檔案>
sedi() { sed "$1" "$2" > "$2.sedi.tmp" && mv "$2.sedi.tmp" "$2"; }
