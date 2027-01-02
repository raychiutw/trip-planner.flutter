#!/usr/bin/env ruby
# frozen_string_literal: true

# GitHub Actions workflow 的專屬結構守門(YAML 解析後斷言 job／step,不 grep 整份檔,註解不算)。
# 用法:ruby tool/workflow_guard.rb <ci|beta|production> <workflow 路徑>
# 通用的四條不變式(不容錯、鎖 commit、機密位置、concurrency)在共用的 tool/workflow-guards.rb,
# check-*-workflow.sh 會兩支一起跑;這支負責本 repo 的必要項(觸發條件、環境、版本與 build 號、重試與產物沿用、掃描順序…)。

require 'yaml'

# secret 名稱 => 允許出現的步驟名稱(同名步驟在 beta 與正式各一)。
SECRET_STEPS = {
  'GOOGLE_MAPS_IOS_API_KEY' => ['寫入 iOS 建置機密'],
  'APPSTORE_ISSUER_ID' => ['匯出並上傳到 TestFlight', '查商店並算出 build 號', '下載 App Store 描述檔'],
  'APPSTORE_API_KEY_ID' => ['匯出並上傳到 TestFlight', '查商店並算出 build 號', '下載 App Store 描述檔'],
  'APPSTORE_API_PRIVATE_KEY' => ['匯出並上傳到 TestFlight', '查商店並算出 build 號', '下載 App Store 描述檔'],
  'APPLE_DISTRIBUTION_CERTIFICATE_P12' => ['匯入 Distribution 憑證'],
  'APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD' => ['匯入 Distribution 憑證'],
  'GOOGLE_MAPS_ANDROID_API_KEY' => ['建置簽章的 aab(Beta)', '建置簽章的 aab(正式)'],
  'ANDROID_KEYSTORE_BASE64' => ['建置簽章的 aab(Beta)', '建置簽章的 aab(正式)'],
  'ANDROID_KEYSTORE_PASSWORD' => ['建置簽章的 aab(Beta)', '建置簽章的 aab(正式)'],
  'ANDROID_KEY_ALIAS' => ['建置簽章的 aab(Beta)', '建置簽章的 aab(正式)'],
  'ANDROID_KEY_PASSWORD' => ['建置簽章的 aab(Beta)', '建置簽章的 aab(正式)'],
  'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON' => ['寫入 Play 服務帳戶', '查商店並算出 build 號']
}.freeze

kind, file = ARGV
abort "用法:#{$PROGRAM_NAME} <ci|beta|production> <workflow 路徑>" unless %w[ci beta production].include?(kind) && file

$errors = []

def err(message)
  $errors << message
end

def need(cond, message)
  err(message) unless cond
end

wf = begin
  YAML.safe_load(File.read(file), aliases: false)
rescue StandardError => e
  abort "#{file} 不是合法的 YAML:#{e.message}"
end
abort "#{file} 不是 mapping" unless wf.is_a?(Hash)
on = wf['on'] || wf[true] # YAML 1.1:未加引號的 on 會被解析成 true
jobs = wf['jobs'] || {}

# 「去掉 shell 註解後實際會執行的指令」只由共用守門 tool/workflow-guards.rb 的 --print-commands-json 提供
# (由語法樹直接產生:{"jobs":{"<job>":[{"index","name","if","commands"}]}},不插任何字串標記,run 內容無法偽造步驟邊界)。
# 必要項檢查只讀它,所以只出現在註解裡的指令不算數。依 job id 與步驟序號對回步驟。
require 'json'
require 'open3'

def build_command_table(doc, file)
  guards = File.expand_path('workflow-guards.rb', __dir__)
  out, err, status = Open3.capture3('ruby', guards, file, '--print-commands-json')
  abort "#{file}: workflow-guards.rb --print-commands-json 失敗:#{err}" unless status.success?
  table = {}.compare_by_identity
  JSON.parse(out).fetch('jobs').each do |jid, entries|
    entries.each do |entry|
      step = doc.dig('jobs', jid, 'steps', entry.fetch('index'))
      table[step] = entry['commands'].to_s if step
    end
  end
  table
end

COMMAND_TABLE = build_command_table(wf, file)

def cmd(step) = step['run'] ? COMMAND_TABLE.fetch(step) : ''

def steps_of(job)
  job['steps'].is_a?(Array) ? job['steps'] : []
end

def runs_of(job)
  steps_of(job).map { |s| cmd(s) }.reject(&:empty?)
end

# 行尾 `\` 接續的行併成一行
def logical_lines(text)
  text.gsub(/\\\n\s*/, ' ').split("\n")
end

def as_list(value)
  value.is_a?(Array) ? value : [value].compact
end

# ---------- 通用規則 ----------
# 容錯、`||`、set、切換 commit、secrets 的位置與格式、concurrency 由共用的 tool/workflow-guards.rb 檢查(兩支腳本由 check-*-workflow.sh 一起跑)。
# 這裡只做本 repo 專屬的:secret 與步驟的對應、action 釘版、timeout、寫入權限,以及各 workflow 的必要項。

jobs.each do |jid, job|
  steps_of(job).each_with_index do |s, idx|
    # secret 只能出現在登記的步驟(共用守門已確認它只在步驟層 env、值剛好是 ${{ secrets.NAME }})
    (s['env'].is_a?(Hash) ? s['env'] : {}).each do |k, v|
      m = v.to_s.match(/\A\$\{\{\s*secrets\.([A-Za-z0-9_]+)\s*\}\}\z/)
      next unless m

      allowed = SECRET_STEPS[m[1]]
      if allowed.nil?
        err("jobs.#{jid}.steps[#{idx}].env.#{k}:不認得的 secret #{m[1]}(要先登記在 SECRET_STEPS)")
      elsif !allowed.include?(s['name'])
        err("secret #{m[1]} 只能出現在步驟「#{allowed.join('」或「')}」,卻出現在「#{s['name']}」")
      end
    end
    uses = s['uses'].to_s
    next if uses.empty? || uses.start_with?('./')

    err("jobs.#{jid}:#{uses} 沒有釘 40 碼 SHA") unless uses =~ /@[0-9a-f]{40}(\s|\z)/
  end
  need(job['uses'] || job['timeout-minutes'], "jobs.#{jid}:缺少 timeout-minutes")
end

perm = wf['permissions']
need(perm.is_a?(Hash) && perm['contents'] == 'read', '頂層 permissions 必須是 contents: read')
jobs.each do |jid, job|
  next unless job['permissions'].is_a?(Hash)

  job['permissions'].each do |k, v|
    next unless v.to_s == 'write'

    err("jobs.#{jid}:不可有寫入權限 #{k}: write") unless kind == 'production' && jid == 'github-release' && k == 'contents'
  end
end

# ---------- 共用的子檢查 ----------

# mobile.yml 的 job 要讀 commit 與 CI 紀錄(tool/ci-tree-tested.sh)
CI_PERMISSIONS = { 'contents' => 'read', 'actions' => 'read' }.freeze

def check_pr_ci_reuse(jobs, err_prefix)
  check = jobs['check'] || {}
  text = runs_of(check).join("\n")
  need(text.include?('.parents[1].sha'), "#{err_prefix}check 要以 merge commit 的第二個 parent(PR head)查 CI")
  need(text.include?('workflows/mobile.yml/runs?head_sha=$head&event=pull_request&status=success'), "#{err_prefix}check 要查 pull_request 事件的 mobile.yml 成功 run")
  err("#{err_prefix}check 不可用合併 commit 的 SHA 查 CI") if text.include?('head_sha=$SHA')
  test = jobs['test'] || {}
  need(test['uses'] == './.github/workflows/mobile.yml', "#{err_prefix}test 要重用 ./.github/workflows/mobile.yml")
  need(test['if'].to_s.include?("needs.check.outputs.tested != 'true'"), "#{err_prefix}CI 未通過時才跑 test")
  need(test['permissions'] == CI_PERMISSIONS, "#{err_prefix}test 的 permissions 必須剛好是 contents: read 與 actions: read(被呼叫的 mobile.yml 需要,少給會讓整個 workflow 啟動失敗)")
end

def check_flutter_builds(job, jid, flavor, name_var)
  lines = runs_of(job).flat_map { |r| logical_lines(r) }
  builds = lines.select { |l| l =~ /\bflutter\s+build\s+(ipa|appbundle|apk|ios|aab)\b/ }
  need(!builds.empty?, "jobs.#{jid}:找不到 flutter build")
  builds.each do |l|
    need(l.include?("--flavor #{flavor}"), "jobs.#{jid}:flutter build 必須明確帶 --flavor #{flavor}:#{l.strip}")
    need(l.include?('--build-number="$build_number"'), "jobs.#{jid}:--build-number 必須是 \"$build_number\"(來自 build-number job 的輸出):#{l.strip}")
    need(l.include?(%(--build-name="$#{name_var}")), "jobs.#{jid}:--build-name 必須是 \"$#{name_var}\":#{l.strip}")
  end
  text = runs_of(job).join("\n")
  validate_line = 'build_number="$(ruby tool/next-build-number.rb validate "$BUILD_NUMBER")"'
  need(text.include?(validate_line), "jobs.#{jid}:build 號必須是 #{validate_line}(號碼來自 build-number job,不在這裡算)")
  steps_of(job).each do |st|
    next unless cmd(st).include?(validate_line)

    need(st.dig('env', 'BUILD_NUMBER') == '${{ needs.build-number.outputs.number }}', "jobs.#{jid}:步驟「#{st['name']}」的 BUILD_NUMBER 必須是 ${{ needs.build-number.outputs.number }}")
  end
  err("jobs.#{jid}:workflow 不可自行計算 build 號(不可出現 GITHUB_RUN_NUMBER,公式只在 tool/next-build-number.rb)") if text.include?('GITHUB_RUN_NUMBER')
  err("jobs.#{jid}:build_number 只能來自 next-build-number.rb validate 或沿用產物的 build-number.txt") if text.scan(/^\s*build_number=.*$/).any? { |l| l !~ /next-build-number\.rb validate|build-number\.txt/ }
  err("jobs.#{jid}:build 號不可含 RUN_ATTEMPT") if text.include?('RUN_ATTEMPT')
end

def check_reuse_and_retry(job, jid, prefix, kind_name)
  steps = steps_of(job)
  names = steps.to_h { |s| [s['name'], s] }
  find = steps.find { |s| s['id'] == 'find' }
  need(find && find['if'].to_s.include?("github.run_attempt != '1'"), "jobs.#{jid}:找先前產物的步驟只在重跑時執行")
  down = steps.find { |s| s['uses'].to_s.start_with?('actions/download-artifact@') }
  need(down && down['if'].to_s.include?("steps.find.outputs.found == 'true'"), "jobs.#{jid}:重跑時取回先前的產物")
  need(down && down.dig('with', 'name').to_s == "#{prefix}-#{kind_name}-${{ github.run_id }}", "jobs.#{jid}:取回的產物名稱必須是 #{prefix}-#{kind_name}-${{ github.run_id }}")
  up = steps.find { |s| s['uses'].to_s.start_with?('actions/upload-artifact@') && s.dig('with', 'name').to_s == "#{prefix}-#{kind_name}-${{ github.run_id }}" }
  need(up, "jobs.#{jid}:保存產物 #{prefix}-#{kind_name}-${{ github.run_id }}")
  need(up && up.dig('with', 'retention-days').to_s == '2', "jobs.#{jid}:產物保留 2 天")
  build = steps.find { |s| s['id'] == (kind_name == 'archive' ? 'archive' : 'build') }
  need(build && build['if'].to_s.include?("steps.reuse.outputs.reused != 'true'"), "jobs.#{jid}:沿用產物時略過編譯")
  names
end

# macOS runner 的 /bin/bash 是 3.2:沒有 mapfile／readarray(flutter#688 第一次 Beta run 因此 exit 127)。
# 讀 beta-defines 一律用這行(bash 3.2 與 5 都能跑)。
READ_BETA_DEFINES = 'while IFS= read -r define; do defines+=("$define"); done < <(sh tool/app_environment.sh beta-defines)'

def check_ios(job, jid, flavor_label, bundle_id, bundle_value)
  text = runs_of(job).join("\n")
  need(text !~ /\b(mapfile|readarray)\b/, "jobs.#{jid}:macOS 的 /bin/bash 是 3.2,不能用 mapfile／readarray")
  exports = logical_lines(text).select { |l| l.include?('xcodebuild -exportArchive') }
  need(exports.length == 2 && exports.all? { |l| l.include?('sh tool/upload-with-retry.sh') }, "jobs.#{jid}:xcodebuild -exportArchive 只能經 tool/upload-with-retry.sh(檢查匯出與上傳各一次),實際 #{exports.length} 次")
  need(text.include?('upload-with-retry.sh upload -- xcodebuild'), "jobs.#{jid}:上傳必須經逾時重試(upload-with-retry.sh upload)")
  need(text.include?('upload-with-retry.sh check -- xcodebuild'), "jobs.#{jid}:簽章檢查匯出必須經逾時重試(upload-with-retry.sh check)")
  steps_of(job).each do |st|
    run = cmd(st)
    next unless run.include?("$#{bundle_id}")

    need(run.include?(%(#{bundle_id}="#{bundle_value}")), "jobs.#{jid}:步驟「#{st['name']}」用到 $#{bundle_id},它必須在同一步驟賦值為 #{bundle_value}")
  end
  need(text.include?(%(CFBundleIdentifier "$#{bundle_id}")), "jobs.#{jid}:archive 後必須核對 CFBundleIdentifier 是 #{flavor_label} 的 bundle id")
  need(text.include?('-authenticationKeyPath'), "jobs.#{jid}:匯出與上傳以 App Store Connect API key 認證")
  # 手動簽章(2026-12-20 由雲端簽章改回):非 Admin 的 API key 沒有雲端簽章權限(Cloud signing permission error),
  # 所以匯出前先匯入 Distribution 憑證(p12,secret 只經步驟層 env),再以 tool/download-profile.rb 下載這個 bundle id 既有的 App Store 描述檔(只需讀取權限)。
  steps = steps_of(job)
  export_i = steps.index { |s| cmd(s).include?('xcodebuild -exportArchive') }
  cert_i = steps.index { |s| cmd(s).include?('security import') }
  prof_i = steps.index { |s| cmd(s).include?('ruby tool/download-profile.rb') }
  need(cert_i && steps[cert_i].dig('env', 'P12_BASE64') == '${{ secrets.APPLE_DISTRIBUTION_CERTIFICATE_P12 }}', "jobs.#{jid}:匯出前要匯入 Distribution 憑證(APPLE_DISTRIBUTION_CERTIFICATE_P12)")
  need(prof_i && cmd(steps[prof_i]).include?("--bundle-id #{bundle_value} "), "jobs.#{jid}:匯出前要以 tool/download-profile.rb 下載 #{bundle_value} 的 App Store 描述檔")
  need(export_i && cert_i && prof_i && cert_i < export_i && prof_i < export_i, "jobs.#{jid}:憑證與描述檔要在 xcodebuild -exportArchive 之前就緒")
  need(text.include?('ios/ExportOptions.plist'), "jobs.#{jid}:匯出設定是 ios/ExportOptions.plist")
  need(text.include?("grep -q 'applinks:trip-planner-dby.pages.dev'"), "jobs.#{jid}:上傳前核對 Associated Domains entitlements")
  need(text.include?('--no-codesign'), "jobs.#{jid}:archive 不簽章(--no-codesign)")
end

# share_links:正式 App 的 aab 必須宣告 /s/ 分享連結;Beta 必須核對沒有宣告(assetlinks.json 不分路徑，兩顆都宣告會跳選擇器)。
def check_android(job, jid, package_id, share_links:, promote_closed:)
  text = runs_of(job).join("\n")
  need(text.include?('bundletool'), "jobs.#{jid}:aab 要用 bundletool 核對 Manifest")
  need(text.include?(%(package="#{package_id}")), "jobs.#{jid}:Manifest 核對 package 是 #{package_id}")
  forbid_share = text.include?(%(if grep -qF -- 'android:pathPrefix="/s/"' "$RUNNER_TEMP/AndroidManifest.xml"; then))
  if share_links
    need(text.include?(%('android:pathPrefix="/s/"' \\)) && !forbid_share, "jobs.#{jid}:Manifest 核對有 /s/ 分享連結(正式 App 才有)")
  else
    need(forbid_share, "jobs.#{jid}:Manifest 核對沒有 /s/ 分享連結(只屬於正式 App)")
  end
  need(text.include?('check_android_release_permissions.sh'), "jobs.#{jid}:核對 release 權限")
  # 正式版上傳到 internal 後，同一個 build 推到封閉測試(alpha,外部測試人員;owner 2026-12-20 決定)。
  # Beta 只留在 internal。
  promote = steps_of(job).find { |s| cmd(s).include?('--track_promote_to') }
  if promote_closed
    prun = promote ? cmd(promote) : ''
    need(promote && prun.include?('sh tool/upload-with-retry.sh upload -- fastlane supply') && prun.include?('--track internal') &&
         prun.include?('--track_promote_to alpha') && prun.include?('--track_promote_release_status completed') &&
         prun.include?('--version_code "$build_number"') && prun.include?('--skip_upload_aab'),
         "jobs.#{jid}:上傳後把同一個 build 從 internal 推到封閉測試(alpha)")
    upload_i = steps_of(job).index { |s| cmd(s).include?('fastlane supply') && !cmd(s).include?('--track_promote_to') }
    promote_i = steps_of(job).index(promote)
    need(upload_i && promote_i && upload_i < promote_i, "jobs.#{jid}:先上傳到 internal 才推到封閉測試")
  else
    need(promote.nil?, "jobs.#{jid}:只留在 internal,不推到其他軌道")
  end
  up = steps_of(job).find { |s| cmd(s).include?('fastlane supply') && !cmd(s).include?('--track_promote_to') }
  run = up ? cmd(up) : ''
  need(up, "jobs.#{jid}:上傳到 Google Play(fastlane supply)")
  need(run.include?('sh tool/upload-with-retry.sh upload -- fastlane supply'), "jobs.#{jid}:Play 上傳必須經 tool/upload-with-retry.sh")
  need(run =~ /--package_name #{Regexp.escape(package_id)}(\s|\\|$)/, "jobs.#{jid}:Play 的 package_name 必須是 #{package_id}")
  need(run.include?('--track internal') && !run.include?('--track production'), "jobs.#{jid}:只上傳到 internal 軌道")
  need(run.include?('--json_key "$RUNNER_TEMP/play-service-account.json"'), "jobs.#{jid}:服務帳戶以檔案傳入(不經 secrets)")
  need(steps_of(job).any? { |s| cmd(s).include?('gem install fastlane --version') }, "jobs.#{jid}:fastlane 要釘版本")
  # runner 內建 Ruby 是 3.2,fastlane 2.243 要 3.3 以上(flutter#688 第一次 Beta run 因此安裝失敗)。
  steps = steps_of(job)
  ruby_i = steps.index { |s| s['uses'].to_s.start_with?('ruby/setup-ruby@') }
  gem_i = steps.index { |s| cmd(s).include?('gem install fastlane') }
  ruby_v = ruby_i && steps[ruby_i].dig('with', 'ruby-version').to_s
  need(ruby_i && gem_i && ruby_i < gem_i, "jobs.#{jid}:安裝 fastlane 前要先以 ruby/setup-ruby 指定 Ruby")
  need(ruby_v.to_s.match?(/\A\d+(\.\d+)*\z/) && Gem::Version.new(ruby_v) >= Gem::Version.new('3.3'), "jobs.#{jid}:Ruby 要 3.3 以上(fastlane 2.243),實際 #{ruby_v.inspect}")
  java_i = steps.index { |s| s['uses'].to_s.start_with?('actions/setup-java@') }
  build_i = steps.index { |s| cmd(s).include?('flutter build appbundle') }
  java_v = java_i && steps[java_i].dig('with', 'java-version').to_s
  need(java_i && build_i && java_i < build_i, "jobs.#{jid}:建置 aab 前要先以 actions/setup-java 指定 Java")
  need(java_v.to_s.match?(/\A\d+\z/) && java_v.to_i >= 21, "jobs.#{jid}:Java 要 21 以上(AGP 9.3 的 lint),實際 #{java_v.inspect}")
end

# build 號只在 build-number job 查詢商店算一次(tool/next-build-number.rb),iOS 與 Android 共用;任何一邊查不到就失敗,沒有退路。
def check_build_number_job(jobs, environment, start, bundle_id, artifact_prefix)
  job = jobs['build-number'] || {}
  need(!job.empty?, '缺少 build-number job')
  need(job['environment'] == environment, "jobs.build-number:environment 必須是 #{environment}(與上傳 job 相同,取得商店機密)")
  need(job['if'].to_s.include?("github.ref == 'refs/heads/master'"), 'jobs.build-number:只在 master 執行')
  need(job.dig('outputs', 'number') == '${{ steps.emit.outputs.number }}', 'jobs.build-number:outputs.number 必須是 ${{ steps.emit.outputs.number }}')
  steps = steps_of(job)
  compute = steps.find { |st| st['name'] == '查商店並算出 build 號' }
  need(compute, 'jobs.build-number:缺少步驟「查商店並算出 build 號」')
  if compute
    run = cmd(compute)
    need(run =~ /ruby tool\/next-build-number\.rb compute --start #{start}(\s|\\)/, "jobs.build-number:--start 必須是 #{start}")
    need(run =~ /--bundle-id #{Regexp.escape(bundle_id)}(\s|\\)/, "jobs.build-number:--bundle-id 必須是 #{bundle_id}")
    need(run =~ /--package-name #{Regexp.escape(bundle_id)}(\s|\\)/, "jobs.build-number:--package-name 必須是 #{bundle_id}")
    need(compute['if'].to_s == "steps.restore.outcome != 'success'", 'jobs.build-number:重跑沿用先前號碼時才略過查詢')
    %w[APPSTORE_ISSUER_ID APPSTORE_API_KEY_ID APPSTORE_API_PRIVATE_KEY GOOGLE_PLAY_SERVICE_ACCOUNT_JSON].each do |sec|
      need((compute['env'] || {}).values.include?("${{ secrets.#{sec} }}"), "jobs.build-number:查詢步驟的 env 要有 secrets.#{sec}(只在這一步)")
    end
  end
  text = runs_of(job).join("\n")
  err('jobs.build-number:不可自行計算或退回 GITHUB_RUN_NUMBER／RUN_ATTEMPT') if text =~ /GITHUB_RUN_(NUMBER|ATTEMPT)/
  need(text.include?('ruby tool/next-build-number.rb validate'), 'jobs.build-number:輸出前必須經 next-build-number.rb validate')
  emit = steps.find { |st| st['id'] == 'emit' }
  need(emit && cmd(emit).include?('echo "number=$number" >> "$GITHUB_OUTPUT"') && !emit.key?('if'), 'jobs.build-number:emit 步驟輸出號碼且不可被 if 略過')
  need(emit && steps.index(emit) == steps.length - 1, 'jobs.build-number:emit 必須是最後一個步驟')
  down = steps.find { |st| st['uses'].to_s.start_with?('actions/download-artifact@') }
  need(down && down.dig('with', 'name').to_s == "#{artifact_prefix}-${{ github.run_id }}", "jobs.build-number:重跑取回的產物是 #{artifact_prefix}-${{ github.run_id }}")
  up = steps.find { |st| st['uses'].to_s.start_with?('actions/upload-artifact@') }
  need(up && up.dig('with', 'name').to_s == "#{artifact_prefix}-${{ github.run_id }}" && up.dig('with', 'retention-days').to_s == '2', 'jobs.build-number:保存號碼產物保留 2 天')
end

# ---------- ci ----------

# 合併後不重跑相同 tree:job 本身一定會跑(必要檢查的名稱不會消失),只在步驟層略過。
# 判斷步驟只在 master 的 push 執行;PR 與被 Beta／正式版呼叫(github.workflow 是呼叫端的名稱)時不判斷,一律完整跑。
# 其餘步驟的條件是「不等於 true」,所以判斷沒執行或沒有輸出都會照常跑。
def check_ci_reuse(job, jid)
  need(!job.key?('if') && !job.key?('needs'), "jobs.#{jid}:job 不可有 if 或 needs(必要檢查不能被略過)")
  need(job['permissions'] == CI_PERMISSIONS, "jobs.#{jid}:permissions 必須剛好是 contents: read 與 actions: read")
  checkout, reuse, *rest = steps_of(job)
  need(checkout.to_h['uses'].to_s.start_with?('actions/checkout@') && !checkout.to_h.key?('if'), "jobs.#{jid}:第一步必須是沒有條件的 checkout")
  reuse = reuse.to_h
  need(reuse['id'] == 'reuse', "jobs.#{jid}:第二步必須是 id: reuse 的判斷步驟")
  need(reuse['if'] == "github.event_name == 'push' && github.workflow == 'Mobile CI'", "jobs.#{jid}:只有 master 的 push 才可判斷是否略過")
  need(reuse['run'] && cmd(reuse).strip == 'sh tool/ci-tree-tested.sh "$REPO" "$SHA" >> "$GITHUB_OUTPUT"', "jobs.#{jid}:是否略過只能由 tool/ci-tree-tested.sh 決定")
  need(reuse['env'] == { 'GH_TOKEN' => '${{ github.token }}', 'REPO' => '${{ github.repository }}', 'SHA' => '${{ github.sha }}' }, "jobs.#{jid}:判斷的必須是這次 push 的 commit(github.sha)")
  rest.each do |s|
    expected = CI_SKIP_IF
    expected += " && steps.guards.outputs.needed != 'false'" if release_guards?(s)
    need(s['if'] == expected, "jobs.#{jid}:步驟「#{s['name']}」的條件必須是 #{expected}")
    need(s['id'] != 'reuse', "jobs.#{jid}:判斷步驟只能有一個")
  end
end

CI_SKIP_IF = "steps.reuse.outputs.tested != 'true'"

def release_guards?(step) = cmd(step).include?('tool/tests/*-test.sh')

# 發版守門與測試同一個 job 依序跑;PR 沒動 tool/ 與 .github/ 才略過,判斷沒執行或沒有輸出都會照常跑。
# app 環境檢查讀的是 lib/、ios/、android/,不在上面的判斷範圍內,所以每次都要跑。
def check_release_guards(job)
  steps = steps_of(job)
  need(steps.first.to_h.dig('with', 'fetch-depth') == 2, 'ci 的 checkout 要 fetch-depth: 2(release-guards-needed.sh 要與 master 比對)')
  guards = steps.select { |s| release_guards?(s) }
  need(guards.length == 1, 'ci 要跑 tool/tests/*-test.sh(剛好一個步驟)')
  judges = steps.select { |s| s['id'] == 'guards' }
  judge = judges.first.to_h
  need(judges.length == 1, 'ci 要剛好有一個 id: guards 的判斷步驟')
  need(judge['run'] && cmd(judge).strip == 'sh tool/release-guards-needed.sh "$EVENT" >> "$GITHUB_OUTPUT"', '要不要跑發版守門只能由 tool/release-guards-needed.sh 決定')
  need(judge['env'] == { 'EVENT' => '${{ github.event_name }}' }, '發版守門的判斷必須用這次的事件名稱')
  need(judges.any? && guards.any? && steps.index(judge) < steps.index(guards.first), '發版守門的判斷要排在守門之前')
  need(steps.any? { |s| cmd(s).strip == 'sh tool/tests/app-environment-test.sh' }, 'ci 每次都要跑 tool/tests/app-environment-test.sh')
end

# API 契約副本的過期提醒:只發 warning、不擋合併,所以步驟被拿掉或改壞時不會有人發現,由這裡守住。
API_CONTRACT_CHECK = 'sh tool/check-api-contract.sh operations test/fixtures/api-operations.json'

def check_api_contract(job)
  found = steps_of(job).select { |s| cmd(s).strip == API_CONTRACT_CHECK }
  need(found.length == 1, "ci 要剛好有一個步驟執行 #{API_CONTRACT_CHECK}")
  need(found.all? { |s| s['timeout-minutes'] == 1 }, 'API 契約的過期提醒要有 timeout-minutes: 1')
end

def check_ci(on, jobs)
  need(on.is_a?(Hash) && on.keys.sort == %w[pull_request push workflow_call], 'CI 的觸發必須剛好是 pull_request、push、workflow_call')
  need(on.dig('pull_request', 'branches') == ['master'], 'CI 的 pull_request 只看 master')
  need(on.dig('push', 'branches') == ['master'], 'CI 的 push 只看 master')
  need(jobs.keys == %w[ci], 'CI 的 job 必須剛好是 ci(不另佔 runner)')
  jobs.each { |jid, job| err("jobs.#{jid}:CI 不可使用 environment") if job.key?('environment') }
  need((jobs.dig('ci', 'name')) == 'Analyze and test', 'ci job 名稱必須維持 Analyze and test(repo ruleset 的必要檢查)')
  check_ci_reuse(jobs['ci'] || {}, 'ci')
  check_release_guards(jobs['ci'] || {})
  check_api_contract(jobs['ci'] || {})
  text = runs_of(jobs['ci'] || {}).join("\n")
  need(text.include?('flutter analyze'), 'ci 要跑 flutter analyze')
  need(steps_of(jobs['ci'] || {}).any? { |s| cmd(s).strip.match?(/\Ash tool\/run-tests\.sh -j \d+\z/) }, 'ci 要以 tool/run-tests.sh 跑整套測試(只能帶 -j)')
  need(text.include?('tool/app_environment.sh beta-defines'), 'ci 要以 beta-defines 再跑一次環境設定測試')
end

# ---------- beta ----------

def check_beta(on, jobs, wf)
  need(on.is_a?(Hash) && on.keys == ['push'], 'beta 只能由 push 觸發(沒有 workflow_dispatch、pull_request、schedule)')
  push = on.is_a?(Hash) ? on['push'] : nil
  push = {} unless push.is_a?(Hash)
  need(push['branches'] == ['master'], 'beta 只在 push master 觸發')
  need(!push.key?('paths'), 'beta 不可用 paths 白名單篩選')
  need(push['paths-ignore'] == ['**/*.md', 'docs/**'], "beta 的 paths-ignore 必須剛好是 ['**/*.md', 'docs/**'](不多不少)")
  need(push.keys.sort == %w[branches paths-ignore], 'beta 的 push 只能有 branches 與 paths-ignore')
  need(wf.dig('concurrency', 'group') == 'mobile-beta' && wf.dig('concurrency', 'cancel-in-progress') == false, 'beta 要有自己的 concurrency group mobile-beta,且 cancel-in-progress: false')
  need(jobs.keys.sort == %w[android build-number check ios test], 'beta 的 job 必須剛好是 check、test、build-number、ios、android')
  check_build_number_job(jobs, 'mobile-beta', 1, 'com.raychiu.tripline.beta', 'TriplineBeta-build-number')
  check_pr_ci_reuse(jobs, 'beta:')

  %w[ios android].each do |jid|
    job = jobs[jid] || {}
    need(job['environment'] == 'mobile-beta', "jobs.#{jid}:environment 必須是 mobile-beta")
    need(job['if'].to_s.include?("github.ref == 'refs/heads/master'"), "jobs.#{jid}:只在 master 上傳")
    need(as_list(job['needs']).sort == %w[build-number check test], "jobs.#{jid}:needs 必須是 check、test、build-number")
    need(job['if'].to_s.include?("needs.build-number.result == 'success'"), "jobs.#{jid}:build-number 沒成功就不可上傳")
    steps = steps_of(job)
    need(steps.any? { |s| s['uses'].to_s.start_with?('actions/checkout@') }, "jobs.#{jid}:要 checkout")
    co = steps.find { |s| s['uses'].to_s.start_with?('actions/checkout@') }
    need(co && co.dig('with', 'fetch-depth') == 0 && co.dig('with', 'fetch-tags') == true, "jobs.#{jid}:checkout 要完整歷史與 tag(beta 版本號)")
    text = runs_of(job).join("\n")
    need(text.include?('beta_version="$(sh tool/beta-version.sh HEAD)"'), "jobs.#{jid}:beta 版本號由 tool/beta-version.sh 在建置時算出")
    need(text.include?(READ_BETA_DEFINES) && text.include?('"${defines[@]}"'), "jobs.#{jid}:以 beta-defines 覆寫環境與 api 網址(#{READ_BETA_DEFINES})")
    check_flutter_builds(job, jid, 'beta', 'beta_version')
    need(text.include?('com.raychiu.tripline.beta'), "jobs.#{jid}:要核對 Beta 身分")
    %w[gh\ release\ create scan-artifact-for-stage production-preflight --flavor\ production mobile-release].each do |bad|
      err("jobs.#{jid}:beta 不可有 #{bad}") if text.include?(bad)
    end
    err("jobs.#{jid}:beta 不可修改專案檔的版本號") if text =~ /pubspec\.yaml|VERSION['"]?\s*>|sed -i/
  end
  check_ios(jobs['ios'] || {}, 'ios', 'Beta', 'beta_bundle_id', 'com.raychiu.tripline.beta')
  check_reuse_and_retry(jobs['ios'] || {}, 'ios', 'TriplineBeta', 'archive')
  check_android(jobs['android'] || {}, 'android', 'com.raychiu.tripline.beta', share_links: false, promote_closed: false)
  check_reuse_and_retry(jobs['android'] || {}, 'android', 'TriplineBeta', 'aab')
end

# ---------- production ----------

def reaches?(jobs, from, target, seen = [])
  return false if seen.include?(from)

  as_list(jobs.dig(from, 'needs')).any? { |n| n == target || reaches?(jobs, n, target, seen + [from]) }
end

def check_production(on, jobs, wf, file)
  need(on.is_a?(Hash) && on.keys == ['workflow_dispatch'], '正式版只能由 workflow_dispatch 手動觸發(不可 push、pull_request、schedule、workflow_run、workflow_call)')
  inputs = on.is_a?(Hash) ? on.dig('workflow_dispatch', 'inputs') : nil
  need(inputs.is_a?(Hash) && inputs.keys == %w[release_target skip_beta_check] && inputs.dig('release_target', 'options') == %w[both ios android], 'inputs 必須只有 release_target(both、ios、android)與 skip_beta_check')
  need(inputs.is_a?(Hash) && inputs.dig('skip_beta_check', 'type') == 'boolean' && inputs.dig('skip_beta_check', 'default') == false, 'skip_beta_check 必須是 boolean、預設 false')
  need(wf.dig('concurrency', 'group') == 'mobile-production' && wf.dig('concurrency', 'cancel-in-progress') == false, '正式要有自己的 concurrency group mobile-production,且 cancel-in-progress: false')
  need(jobs.keys == %w[preflight check test build-number ios android github-release], '正式的 job 必須依序是 preflight、check、test、build-number、ios、android、github-release')
  check_build_number_job(jobs, 'mobile-release', 80_000, 'com.raychiu.tripline', 'Tripline-build-number')
  err('舊的 auto-release.yml 不能留著(兩條自動路徑不可並存)') if File.exist?(File.join(File.dirname(file), 'auto-release.yml'))

  pre = jobs['preflight'] || {}
  first = steps_of(pre).first || {}
  need(cmd(first).include?('refs/heads/master') && cmd(first).include?('exit 1'), 'preflight 的第一個步驟必須在非 master 時明確失敗')
  need(runs_of(pre).join("\n").include?('sh tool/production-preflight.sh'), 'preflight 要跑 tool/production-preflight.sh')
  pre_env = (pre['steps'] || []).map { |st| st['env'] || {} }.reduce({}, :merge)
  need(pre_env['TRIPLINE_SKIP_BETA_CHECK'] == "${{ inputs.skip_beta_check && '1' || '' }}", 'preflight 只在勾選 skip_beta_check 時帶 TRIPLINE_SKIP_BETA_CHECK')
  (jobs.keys - ['preflight']).each do |jid|
    need(reaches?(jobs, jid, 'preflight'), "jobs.#{jid}:必須(直接或間接)需要 preflight")
  end
  check_pr_ci_reuse(jobs, '正式:')

  %w[ios android].each do |jid|
    job = jobs[jid] || {}
    need(job['environment'] == 'mobile-release', "jobs.#{jid}:environment 必須是 mobile-release(審核人把關)")
    need(job['if'].to_s.include?("github.ref == 'refs/heads/master'") && job['if'].to_s.include?('inputs.release_target'), "jobs.#{jid}:只在 master、依 release_target 執行")
    need(as_list(job['needs']).sort == %w[build-number check preflight test], "jobs.#{jid}:needs 必須是 preflight、check、test、build-number")
    need(job['if'].to_s.include?("needs.build-number.result == 'success'"), "jobs.#{jid}:build-number 沒成功就不可上傳")
    text = runs_of(job).join("\n")
    check_flutter_builds(job, jid, 'production', 'version')
    need(text.include?('version="$(sh tool/marketing-version.sh HEAD)"'), "jobs.#{jid}:正式版本號是 VERSION(tool/marketing-version.sh)")
    err("jobs.#{jid}:正式不可帶 beta-defines") if text.include?('beta-defines')
  end
  check_ios(jobs['ios'] || {}, 'ios', '正式', 'prod_bundle_id', 'com.raychiu.tripline')
  check_reuse_and_retry(jobs['ios'] || {}, 'ios', 'Tripline', 'archive')
  check_android(jobs['android'] || {}, 'android', 'com.raychiu.tripline', share_links: true, promote_closed: true)
  check_reuse_and_retry(jobs['android'] || {}, 'android', 'Tripline', 'aab')

  # 掃描一定在匯出與上傳之前,且不可被 if 略過
  ios_steps = steps_of(jobs['ios'] || {})
  scan = ios_steps.index { |s| cmd(s).include?('tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/Tripline.xcarchive"') }
  export = ios_steps.index { |s| cmd(s).include?('xcodebuild -exportArchive') }
  need(scan && export && scan < export, 'ios:stage 與 Beta 識別的掃描要排在匯出與上傳之前')
  need(scan && !ios_steps[scan].key?('if'), 'ios:掃描步驟不可有 if(不可被略過)')
  and_steps = steps_of(jobs['android'] || {})
  scan = and_steps.index { |s| cmd(s).include?('tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/aab/Tripline.aab"') }
  upload = and_steps.index { |s| cmd(s).include?('fastlane supply') }
  need(scan && upload && scan < upload, 'android:掃描要排在上傳之前')
  need(scan && !and_steps[scan].key?('if'), 'android:掃描步驟不可有 if(不可被略過)')

  rel = jobs['github-release'] || {}
  rtext = runs_of(rel).join("\n")
  need(rtext.include?('gh release create'), 'github-release 要建立 Release')
  need(rtext.include?('sh tool/changelog-section.sh'), 'Release 的說明取自 CHANGELOG')
  need(as_list(rel['needs']).sort == %w[android ios preflight], 'github-release 要等 ios 與 android(與 preflight)')
  need(rel['if'].to_s.include?("inputs.release_target == 'both'") && rel['if'].to_s.include?("needs.ios.result == 'success'") && rel['if'].to_s.include?("needs.android.result == 'success'"), 'github-release 只在兩端都成功時建立')
  need(rel.dig('permissions', 'contents') == 'write', 'github-release 需要 contents: write')

  # 正式不得含 Beta 識別(掃描所有字串)
  walker = lambda do |node, path|
    case node
    when String
      if node =~ /beta-defines|--flavor beta|\.beta\b|Tripline Beta|mobile-beta|TriplineBeta|beta-version/
        err("#{path.join('.')}:正式 workflow 不可含 Beta 識別:#{node.lines.first.to_s.strip}")
      end
    when Hash then node.each { |k, v| walker.call(v, path + [k]) }
    when Array then node.each_with_index { |v, i| walker.call(v, path + [i]) }
    end
  end
  walker.call(wf.reject { |k, _| k == 'name' }, [])
end

case kind
when 'ci' then check_ci(on, jobs)
when 'beta' then check_beta(on, jobs, wf)
when 'production' then check_production(on, jobs, wf, file)
end

if $errors.empty?
  puts "OK:#{file} 通過 #{kind} 守門"
else
  warn "#{file} 守門失敗(#{kind}):"
  $errors.each { |e| warn "  - #{e}" }
  exit 1
end
