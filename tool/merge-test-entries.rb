#!/usr/bin/env ruby
# frozen_string_literal: true

# 把 test/ 的測試檔合併成少數入口檔:flutter test 每個檔案都要編譯一次並開一個行程,合併後只剩幾次。
# 用法:ruby tool/merge-test-entries.rb <輸出目錄>(在專案根目錄執行;由 tool/run-tests.sh 呼叫)
# 標準輸出每行一個要交給 flutter test 的路徑:產生的入口檔,或不能合併、照原樣單獨跑的測試檔。
#
# 同一個入口檔的測試共用一個行程,所以下列檔案單獨跑:
#   - 直接或經由 test/ 的 helper 使用 FontLoader:載入的字型在整個行程有效、無法卸載,會改變別的測試的文字寬度
#   - 有檔案層級註記(@Timeout、@Tags、@TestOn…):合併後註記不會生效
#   - main 不是 `void main() {`(async 或有參數):不能放進 group
require 'fileutils'
require 'pathname'

Encoding.default_external = Encoding::UTF_8 # 測試檔含中文,不受執行環境的 locale 影響

FILE_ANNOTATION = /^@(Timeout|Tags|TestOn|Skip|Retry|OnPlatform)\b/
PLAIN_MAIN = /^void main\(\) (\{|=>)/

out = ARGV.fetch(0) { abort "用法:#{$PROGRAM_NAME} <輸出目錄>" }
files = Dir.glob('test/**/*_test.dart').sort
abort '沒有測試檔(要在專案根目錄執行)' if files.empty?

# 這個檔案與它 import／export 的 test/ 檔案(相對路徑,遞迴)有沒有用到 FontLoader。
def loads_font?(file, seen = {})
  return false if seen[file] || !File.file?(file)

  seen[file] = true
  text = File.read(file)
  return true if text.include?('FontLoader')

  deps = text.scan(/^(?:import|export|part)\s+'([^':]+\.dart)'/).flatten
  deps.any? { |d| loads_font?(Pathname(file).dirname.join(d).cleanpath.to_s, seen) }
end

def standalone?(file)
  text = File.read(file)
  text.match?(FILE_ANNOTATION) || !text.match?(PLAIN_MAIN) || loads_font?(file)
end

alone, merged = files.partition { |f| standalone?(f) }

# test/<目錄> 一個入口檔;features 最大,依子目錄再分。
groups = merged.group_by do |f|
  parts = f.split('/')[1..-2]
  parts.first(parts.first == 'features' ? 2 : 1).join('_')
end

# 慢的先跑,不然最後會只剩一兩個行程在跑。flows 檔案不大但每個測試都走完整流程,排最前;其餘以檔案大小估計。
ordered = groups.sort_by { |name, tests| [name == 'flows' ? 0 : 1, -tests.sum { |f| File.size(f) }, name] }

FileUtils.mkdir_p(out)
entries = ordered.map do |name, tests|
  path = File.join(out, "#{name.empty? ? 'root' : name}_test.dart")
  imports = tests.each_with_index.map { |f, i| "import '#{Pathname(f).relative_path_from(Pathname(out))}' as t#{i};" }
  calls = tests.each_with_index.map { |f, i| "  group('#{f}', t#{i}.main);" }
  File.write(path, <<~DART)
    // 由 tool/merge-test-entries.rb 產生,不要編輯、不要提交。
    import 'package:flutter_test/flutter_test.dart';
    #{imports.join("\n")}

    void main() {
    #{calls.join("\n")}
    }
  DART
  path
end
# 單獨跑的排最前:最慢的 flows/hig_scene_look* 都在裡面。
puts alone + entries
