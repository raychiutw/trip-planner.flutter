#!/bin/sh
# tool/run-tests.sh(把測試檔合併成少數入口檔再交給 flutter test)的測試:在暫存專案放假的測試檔,以假的 flutter 記下收到的參數與入口檔內容。
# RUN_TESTS_DIR 可換成被 mutation 的腳本目錄(本檔最後自己會用)。
set -u
cd "$(dirname "$0")/../.."
. tool/tests/lib.sh
. tool/tests/mutation-helper.sh
src="${RUN_TESTS_DIR:-$PWD/tool}"
require_file "$src/run-tests.sh"
require_file "$src/merge-test-entries.rb"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/flutter" <<'F'
#!/bin/sh
printf '%s\n' "$@" > "$SEEN/args"
cat /dev/null $(printf '%s\n' "$@" | grep '^build/') > "$SEEN/entries"
exit "${FLUTTER_EXIT:-0}"
F
chmod +x "$work/bin/flutter"
export SEEN="$work/seen"

put() { mkdir -p "$(dirname "$work/app/$1")"; printf '%s\n' "$2" > "$work/app/$1"; }
plain="void main() {}"
reset() {
  rm -rf "$work/app" "$SEEN"; mkdir -p "$work/app/tool" "$SEEN"
  cp "$src/run-tests.sh" "$src/merge-test-entries.rb" "$work/app/tool/"
  put test/models/a_test.dart "$plain"
  put test/models/deep/b_test.dart "$plain"
  put test/features/trips/c_test.dart "$plain"
  put test/features/map/d_test.dart "$plain"
  put test/support/helper.dart "int x = 1;"
}
run() { (cd "$work" && PATH="$work/bin:$PATH" sh "$work/app/tool/run-tests.sh" "$@") >"$work/out" 2>&1; }
run_shown() { run "$@"; rc=$?; cat "$work/out"; return "$rc"; }
imports() { grep "^import .*$1' as " "$SEEN/entries" | wc -l | tr -d ' '; }
direct() { grep -cx "$1" "$SEEN/args"; }

reset; expect_ok "全部測試檔跑得起來" run -j 4
eq "參數原樣交給 flutter test" "$(head -3 "$SEEN/args" | tr '\n' ' ')" "test -j 4 "
for t in models/a models/deep/b features/trips/c features/map/d; do eq "$t 剛好合併一次" "$(imports "test/${t}_test.dart"):$(direct "test/${t}_test.dart")" "1:0"; done
eq "不是測試的檔案不進入口檔" "$(imports helper.dart)" "0"
eq "同目錄併成一個入口檔,features 依子目錄分開" "$(grep -c '^build/' "$SEEN/args")" "3"
eq "測試名稱帶原始檔路徑" "$(grep -c "group('test/models/a_test.dart', " "$SEEN/entries")" "1"
eq "跑完不留入口檔" "$(ls "$work/app/build/merged_test" 2>/dev/null)" ""

reset; put test/flows/e_test.dart "$plain"; put test/ui/s_test.dart "void main() { FontLoader('X'); }"
put test/theme/big_test.dart "$plain // $(printf '%0200d' 0)"; run
eq "慢的先跑:單獨跑的、flows,再依檔案大小" "$(sed -n '2,4p' "$SEEN/args" | tr '\n' ' ')" "test/ui/s_test.dart build/merged_test/flows_test.dart build/merged_test/theme_test.dart "

reset; export FLUTTER_EXIT=7; run; eq "測試失敗時結束碼照傳" "$?" "7"; unset FLUTTER_EXIT
reset; mkdir -p "$work/app/build/merged_test"; printf '%s\n' "import '../../test/models/a_test.dart' as t0;" "  group('test/models/a_test.dart', t0.main);" > "$work/app/build/merged_test/old_test.dart"
expect_ok "上次留下的入口檔不會混進來" run

# 不能合併的照原樣單獨跑
alone() { # alone <名稱> <內容>
  reset; put test/models/s_test.dart "$2"; run
  eq "$1:單獨跑" "$(imports test/models/s_test.dart):$(direct test/models/s_test.dart)" "0:1"
}
alone "直接載入字型" "void main() { FontLoader('X'); }"
alone "main 是 async" "Future<void> main() async {}"
alone "main 有參數" "void main(List<String> args) {}"
for a in Timeout Tags TestOn Skip Retry OnPlatform; do alone "檔案層級的 @$a" "@$a(x)
library;
void main() {}"; done
reset; put test/support/fonts.dart "void load() => FontLoader('X');"; put test/support/mid.dart "export 'fonts.dart';"
put test/models/s_test.dart "import '../support/mid.dart';
void main() {}"; run
eq "經由兩層 helper 載入字型:單獨跑" "$(imports test/models/s_test.dart):$(direct test/models/s_test.dart)" "0:1"

reset; rm -rf "$work/app/test"; mkdir "$work/app/test"; expect_fail_msg "一個測試檔都找不到:失敗" "沒有測試檔" run_shown

# 漏登記:產生入口檔的程式漏掉任何一個檔案時,run-tests.sh 自己的核對必須擋下,而且不可以開始跑測試
reset; sedi "s#^files = .*#files = Dir.glob('test/**/a_test.dart')#" "$work/app/tool/merge-test-entries.rb"
expect_fail_msg "產生程式漏掉測試檔:失敗" "test/features/map/d_test.dart" run_shown
eq "漏掉時不會開始跑測試" "$(ls "$SEEN")" ""
reset; sedi "s#^files = .*#files = Dir.glob('test/**/*_test.dart') * 2#" "$work/app/tool/merge-test-entries.rb"
expect_fail_msg "產生程式重複登記:失敗" "測試檔與要跑的清單不一致" run_shown
reset; sedi "s#^puts .*#puts alone + entries.first(1)#" "$work/app/tool/merge-test-entries.rb"
expect_fail_msg "入口檔產生了卻沒交給 flutter test:失敗" "測試檔與要跑的清單不一致" run_shown
reset; sedi "s#^  calls = tests\.#  calls = tests.first(1).#" "$work/app/tool/merge-test-entries.rb"
expect_fail_msg "有 import 但沒有呼叫:失敗" "test/models/deep/b_test.dart" run_shown

# mutation:把規則逐條改壞,上面的案例必須轉紅。
if [ -z "${RUN_TESTS_DIR:-}" ]; then
  m() { # m <名稱> <檔名> <sed 腳本>
    rm -rf "$work/mut"; mkdir "$work/mut"; cp tool/run-tests.sh tool/merge-test-entries.rb "$work/mut/"
    sed_mutation "$1" "$3" "tool/$2" "$work/mut/$2" || return 0
    expect_fail "mutation:$1" env RUN_TESTS_DIR="$work/mut" sh tool/tests/run-tests-test.sh
  }
  m "不核對漏登記" run-tests.sh 's/^if \[ "$listed" != "$expected" \]/if false/'
  m "核對時不看 group 呼叫" run-tests.sh 's/^    \/^  group.*/    END { for (a in imported) print imported[a] }/'
  m "不依快慢排序" merge-test-entries.rb 's/^ordered = .*/ordered = groups.sort.reverse/'
  m "不看字型" merge-test-entries.rb 's/FontLoader/NoSuchLoader/'
  m "不追 helper 的 import" merge-test-entries.rb 's/^  deps = .*/  deps = []/'
  m "不看檔案層級註記" merge-test-entries.rb 's/^FILE_ANNOTATION = .*/FILE_ANNOTATION = \/(?!)\//'
  m "不看 main 的形式" merge-test-entries.rb 's/^PLAIN_MAIN = .*/PLAIN_MAIN = \/\//'
  m "核對所有產生的入口檔而不是實際要跑的" run-tests.sh 's#/dev/null $(printf.*#"$entries"/*.dart#'
fi

[ "$fail" = 0 ] || { echo "有測試失敗"; exit 1; }
echo "全部通過"
