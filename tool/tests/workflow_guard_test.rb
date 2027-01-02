#!/usr/bin/env ruby
# frozen_string_literal: true

# tool/check-*-workflow.sh(共用的 tool/workflow-guards.rb 加專屬的 tool/workflow_guard.rb)的 mutation 測試:真正的 workflow 要通過,每一種「改壞」都要讓守門轉紅。
# 用法:ruby tool/tests/workflow_guard_test.rb(在 repo 任一處執行)
require 'fileutils'
require 'open3'
require 'tmpdir'

ROOT = File.expand_path('../..', __dir__)
WF = {
  'ci' => '.github/workflows/mobile.yml',
  'beta' => '.github/workflows/mobile-beta.yml',
  'production' => '.github/workflows/mobile-production.yml'
}.freeze
FILE_NAME = { 'ci' => 'mobile.yml', 'beta' => 'mobile-beta.yml', 'production' => 'mobile-production.yml' }.freeze

$failed = false
$fails = 0
def pass(msg) = puts("ok   #{msg}")

def bad(msg)
  puts("FAIL #{msg}")
  $failed = true
  $fails += 1
end

def guard(kind, text, extra_files: [])
  Dir.mktmpdir do |dir|
    path = File.join(dir, FILE_NAME[kind])
    File.write(path, text)
    extra_files.each { |f| File.write(File.join(dir, f), 'name: x') }
    out, status = Open3.capture2e('sh', File.join(ROOT, "tool/check-#{kind}-workflow.sh"), path, chdir: ROOT)
    [status.success?, out]
  end
end

def original(kind) = File.read(File.join(ROOT, WF[kind]))

# 沒改壞的原檔必須通過
WF.each_key do |kind|
  ok, out = guard(kind, original(kind))
  ok ? pass("原檔通過 #{kind} 守門") : bad("原檔沒通過 #{kind} 守門:#{out}")
end

# 縮排兩倍(仍是合法 YAML)也必須通過:解析不靠固定縮排
# Psych 重新輸出成 4 格縮排(註解會被丟掉,內容等價):驗證守門不依賴縮排風格
require 'yaml'
def reindent(text) = YAML.dump(YAML.safe_load(text), indentation: 4)
WF.each_key do |kind|
  ok, out = guard(kind, reindent(original(kind)))
  ok ? pass("4 格縮排的 #{kind} 通過(解析不靠縮排)") : bad("4 格縮排的 #{kind} 被誤判:#{out}")
end

# mutation:name、kind、改法(字串 => 字串,或 lambda),必須真的改到東西、而且守門必須紅。
def mutate(kind, name, from = nil, to = nil, reindented: false, extra_files: [], &blk)
  text = original(kind)
  mutated = blk ? blk.call(text) : text.sub(from, to)
  if mutated == text
    bad("#{kind} mutation 沒有改到任何東西:#{name}")
    return
  end
  mutated = reindent(mutated) if reindented
  ok, = guard(kind, mutated, extra_files: extra_files)
  ok ? bad("#{kind} mutation 沒有被擋下:#{name}") : pass("#{kind} mutation 轉紅:#{name}")
end

%w[beta production].each do |k|
  # --- 容錯 ---
  mutate(k, '步驟加 continue-on-error: true', "        id: archive\n", "        id: archive\n        continue-on-error: true\n")
  mutate(k, '步驟加 continue-on-error: false(任何值都禁止)', "        id: archive\n", "        id: archive\n        continue-on-error: false\n")
  mutate(k, 'job 層 continue-on-error(4 格縮排的寫法)', "    timeout-minutes: 75\n", "    timeout-minutes: 75\n    continue-on-error: true\n", reindented: true)
  mutate(k, '4 格縮排的 || true', 'set -euo pipefail', 'set -euo pipefail || true', reindented: true)
  mutate(k, '4 格縮排的 secrets 放 job 層', "    timeout-minutes: 75\n", "    timeout-minutes: 75\n    env:\n      LEAK: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n", reindented: true)
  mutate(k, '4 格縮排的 checkout ref', "          fetch-tags: true\n", "          fetch-tags: true\n          ref: main\n", reindented: true)
  mutate(k, 'flow 寫法的 continue-on-error', "      - name: 保存 archive(重跑時可略過編譯)\n", "      - { name: x, run: echo, continue-on-error: true }\n      - name: 保存 archive(重跑時可略過編譯)\n")
  mutate(k, '|| true', 'set -euo pipefail', 'set -euo pipefail || true')
  mutate(k, '|| echo', 'set -euo pipefail', 'set -euo pipefail || echo ignore')
  mutate(k, '|| /bin/true', 'set -euo pipefail', 'set -euo pipefail || /bin/true')
  mutate(k, '|| :', 'set -euo pipefail', 'set -euo pipefail || :')
  mutate(k, '行首的 ||(續行)', "set -euo pipefail\n", "set -euo pipefail \\\n            || true\n")
  mutate(k, 'set +e', "          xcodebuild -version\n", "          set +e\n          xcodebuild -version\n")
  mutate(k, 'set +eu', "          xcodebuild -version\n", "          set +eu\n          xcodebuild -version\n")
  # --- checkout 與 git ---
  mutate(k, 'checkout 的 with 加 ref(block)', "          fetch-tags: true\n", "          fetch-tags: true\n          ref: main\n")
  mutate(k, 'checkout 的 with 用 flow 寫法加 ref', "        with:\n          fetch-depth: 0\n          fetch-tags: true\n", "        with: { fetch-depth: 0, fetch-tags: true, ref: main }\n")
  mutate(k, 'checkout 的 with 加 repository', "          fetch-tags: true\n", "          fetch-tags: true\n          repository: other/repo\n")
  mutate(k, 'run 內 git checkout', "          xcodebuild -version\n", "          git checkout main\n          xcodebuild -version\n")
  mutate(k, 'run 內 git switch', "          xcodebuild -version\n", "          git switch main\n          xcodebuild -version\n")
  mutate(k, 'run 內 git reset', "          xcodebuild -version\n", "          git reset --hard origin/main\n          xcodebuild -version\n")
  # --- secrets ---
  mutate(k, 'job 層 env 放 secret', "    timeout-minutes: 75\n", "    timeout-minutes: 75\n    env:\n      LEAK: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n")
  mutate(k, 'workflow 層 env 放 secret', "env:\n  FLUTTER_VERSION: '3.50.4'\n", "env:\n  FLUTTER_VERSION: '3.44.7'\n  LEAK: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n")
  mutate(k, 'secret 用 bracket 寫法', '${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}', '${{ secrets["GOOGLE_MAPS_IOS_API_KEY"] }}')
  mutate(k, 'secret 用單引號 bracket 寫法', '${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}', "${{ secrets['GOOGLE_MAPS_IOS_API_KEY'] }}")
  mutate(k, 'secret 放到 flutter pub get 的步驟', "      - name: Get dependencies\n        run: flutter pub get\n", "      - name: Get dependencies\n        env:\n          LEAK: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n        run: flutter pub get\n")
  mutate(k, 'secret 放進 with', "          fetch-tags: true\n", "          fetch-tags: true\n          token: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n")
  mutate(k, 'secret 直接寫在 run 裡', "          xcodebuild -version\n", "          echo ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n          xcodebuild -version\n")
  mutate(k, 'toJSON(secrets)', "          GH_TOKEN: ${{ github.token }}\n          REPO", "          GH_TOKEN: ${{ toJSON(secrets) }}\n          REPO") if k == 'beta'
  mutate(k, '步驟層 env 用組合字串', '${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}', 'x${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}')
  mutate(k, 'secret 搬到不該用它的步驟', "      - name: 寫入 iOS 建置機密\n        if: steps.reuse.outputs.reused != 'true'\n        env:\n          GOOGLE_MAPS_IOS_API_KEY: ${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}\n", "      - name: 寫入 iOS 建置機密\n        if: steps.reuse.outputs.reused != 'true'\n        env:\n          GOOGLE_MAPS_IOS_API_KEY: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n")
  mutate(k, 'secrets: inherit', "  test:\n    needs", "  test:\n    secrets: inherit\n    needs") if k == 'beta'
  # --- 其他通用 ---
  mutate(k, 'action 沒有釘 SHA', 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1', 'actions/checkout@v7')
  mutate(k, '拿掉 job 的 timeout', "    timeout-minutes: 75\n", '')
  mutate(k, '頂層 permissions 寫入', "permissions:\n  contents: read\n\nenv:", "permissions:\n  contents: write\n\nenv:")
  mutate(k, '上傳不經重試腳本', 'sh tool/upload-with-retry.sh upload -- xcodebuild', 'xcodebuild')
  mutate(k, '簽章檢查匯出不經重試腳本', 'sh tool/upload-with-retry.sh check -- xcodebuild', 'xcodebuild')
  mutate(k, 'Play 上傳不經重試腳本', 'sh tool/upload-with-retry.sh upload -- fastlane supply', 'fastlane supply')
  mutate(k, 'fastlane 不釘版本', 'gem install fastlane --version 2.243.0', 'gem install fastlane')
  mutate(k, '沒有匯入 Distribution 憑證', 'secrets.APPLE_DISTRIBUTION_CERTIFICATE_P12', 'secrets.APPLE_DEVELOPMENT_CERTIFICATE_P12')
  mutate(k, '沒有把憑證匯入 keychain', 'security import "$p12"', 'true "$p12"')
  mutate(k, '拿掉下載描述檔') { |t| t.sub(/      - name: 下載 App Store 描述檔\n.*?\n\n/m, '') }
  mutate(k, 'macOS job 用 mapfile(bash 3.2 沒有)', "          xcodebuild -version\n", "          mapfile -t x < /dev/null\n          xcodebuild -version\n")
  mutate(k, '安裝 fastlane 前沒有 setup-ruby') { |t| t.sub(/      - name: 安裝 Ruby[^\n]*\n        uses: ruby\/setup-ruby@[^\n]*\n        with:\n          ruby-version: '[^']*'\n/, '') }
  mutate(k, 'Ruby 版本低於 3.3', "ruby-version: '3.4'", "ruby-version: '3.2'")
  mutate(k, 'Android 建置前沒有 setup-java') { |t| t.sub(/      - name: 安裝 Java[^\n]*\n        uses: actions\/setup-java@[^\n]*\n        with:\n          distribution: '[^']*'\n          java-version: '[^']*'\n\n/, '') }
  mutate(k, 'Java 版本低於 21', "java-version: '21'", "java-version: '17'")
  validate = 'build_number="$(ruby tool/next-build-number.rb validate "$BUILD_NUMBER")"'
  start = k == 'beta' ? '--start 1' : '--start 80000'
  other_start = k == 'beta' ? '--start 80000' : '--start 1'
  bundle = k == 'beta' ? 'com.raychiu.tripline.beta' : 'com.raychiu.tripline'
  mutate(k, 'iOS 的 build 號改成寫死', validate, 'build_number="123"')
  mutate(k, '所有 build 號都改成寫死') { |t| t.gsub(validate, 'build_number="123"') }
  mutate(k, 'workflow 自行用 GITHUB_RUN_NUMBER 算 build 號', validate, 'build_number="$((80000 + GITHUB_RUN_NUMBER))"')
  mutate(k, 'Android 自行用 GITHUB_RUN_NUMBER 算 build 號') { |t| t.sub(/(#{Regexp.escape(validate)})(?!.*#{Regexp.escape(validate)})/m, 'build_number="$GITHUB_RUN_NUMBER"') }
  mutate(k, 'build 號含 RUN_ATTEMPT', validate, 'build_number="$((GITHUB_RUN_NUMBER * 100 + GITHUB_RUN_ATTEMPT))"')
  mutate(k, 'build 號用 RUN_ID', '--build-number="$build_number"', '--build-number="$GITHUB_RUN_ID"')
  mutate(k, 'build 號不經 validate', validate, 'build_number="$BUILD_NUMBER"')
  mutate(k, 'build 號的 env 換成別的來源') { |t| t.gsub('BUILD_NUMBER: ${{ needs.build-number.outputs.number }}', 'BUILD_NUMBER: ${{ github.run_number }}') }
  mutate(k, '只有 iOS 的 env 換成別的來源', 'BUILD_NUMBER: ${{ needs.build-number.outputs.number }}', 'BUILD_NUMBER: ${{ github.run_number }}')
  mutate(k, 'build-number job 失敗時退回 run number', "build-number.txt\"\n\n      - name: 保存 build 號", "build-number.txt\" || echo \"$GITHUB_RUN_NUMBER\" > \"$RUNNER_TEMP/build-number/build-number.txt\"\n\n      - name: 保存 build 號")
  mutate(k, 'build-number job 失敗時退回 run number(if-then 寫法)', "          ruby tool/next-build-number.rb compute", "          if ! ruby tool/next-build-number.rb compute --start 1 --bundle-id x --package-name x > \"$RUNNER_TEMP/build-number/build-number.txt\"; then echo \"$GITHUB_RUN_NUMBER\" > \"$RUNNER_TEMP/build-number/build-number.txt\"; fi\n          ruby tool/next-build-number.rb compute")
  mutate(k, 'build-number job 起點錯', start, other_start)
  mutate(k, 'build-number job 查錯 App', "--bundle-id #{bundle}", '--bundle-id com.example.other')
  mutate(k, 'build-number job 查錯 package', "--package-name #{bundle}", '--package-name com.example.other')
  mutate(k, 'build-number job 的 environment 拿掉', "    environment: mobile-#{k == 'beta' ? 'beta' : 'release'}\n", '')
  mutate(k, 'ios 不等 build-number') { |t| t.sub(/needs: \[(preflight, )?check, test, build-number\]\n    # test/) { |m| m.sub(', build-number', '') } }
  mutate(k, 'android 不等 build-number') { |t| t.sub(/(android:.*?needs: \[(?:preflight, )?check, test), build-number\]/m, '\1]') }
  mutate(k, 'build-number 沒成功仍上傳', " && needs.build-number.result == 'success'", '')
  mutate(k, '重跑時仍重新查詢商店(號碼可能往後推)', "if: steps.restore.outcome != 'success'\n", '')
  mutate(k, '號碼輸出步驟被 if 略過', "      - name: 輸出 build 號\n        id: emit\n", "      - name: 輸出 build 號\n        id: emit\n        if: always()\n")
  mutate(k, '機密放到別的步驟', "      - name: 輸出 build 號\n        id: emit\n", "      - name: 輸出 build 號\n        id: emit\n        env:\n          LEAK: ${{ secrets.APPSTORE_API_PRIVATE_KEY }}\n")
  mutate(k, '查商店步驟少了 Play 機密', "          GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: ${{ secrets.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON }}\n        run: |\n          set -euo pipefail\n          : \"${ASC_ISSUER_ID", "        run: |\n          set -euo pipefail\n          : \"${ASC_ISSUER_ID")
  mutate(k, '號碼產物保存天數過長', "name: #{k == 'beta' ? 'TriplineBeta' : 'Tripline'}-build-number-${{ github.run_id }}\n          path: ${{ runner.temp }}/build-number/build-number.txt\n          retention-days: 2", "name: #{k == 'beta' ? 'TriplineBeta' : 'Tripline'}-build-number-${{ github.run_id }}\n          path: ${{ runner.temp }}/build-number/build-number.txt\n          retention-days: 30")
  mutate(k, '重跑不取回產物', "if: steps.find.outputs.found == 'true'\n        uses: actions/download-artifact", "if: github.run_attempt == '99'\n        uses: actions/download-artifact")
  mutate(k, '沿用產物時仍重編', "        if: steps.reuse.outputs.reused != 'true'\n        env:\n          BUILD_NUMBER: ${{ needs.build-number.outputs.number }}\n        run: |\n          set -euo pipefail\n          beta_bundle_id", "        env:\n          BUILD_NUMBER: ${{ needs.build-number.outputs.number }}\n        run: |\n          set -euo pipefail\n          beta_bundle_id") if k == 'beta'
  mutate(k, '產物保留太久', "retention-days: 2\n", "retention-days: 30\n")
  mutate(k, '只在 master 上傳的條件拿掉', "github.ref == 'refs/heads/master' && needs.", 'needs.')
  mutate(k, 'Play 上傳不是 internal 軌道', '--track internal', '--track production')
  mutate(k, 'Play 服務帳戶改走 secrets', '--json_key "$RUNNER_TEMP/play-service-account.json"', '--json_key "${{ secrets.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON }}"')
  mutate(k, 'flutter build 沒帶 flavor', ' --flavor beta', '') if k == 'beta'
  mutate(k, 'flutter build 沒帶 flavor', 'flutter build ipa --release --no-codesign --flavor production', 'flutter build ipa --release --no-codesign') if k == 'production'
  mutate(k, 'concurrency 取消進行中的上傳', 'cancel-in-progress: false', 'cancel-in-progress: true')
  mutate(k, 'concurrency 換成 CI 的取消寫法', 'cancel-in-progress: false', "cancel-in-progress: ${{ github.event_name == 'pull_request' }}")
  mutate(k, 'concurrency group 與別的 workflow 共用', "group: mobile-#{k}", 'group: mobile')
  mutate(k, 'iOS 改用 p12 簽章步驟', "      - name: Get dependencies\n        run: flutter pub get\n", "      - name: Get dependencies\n        run: flutter pub get\n") { |t| t } if false
end

# --- Beta 專屬 ---
mutate('beta', '加 workflow_dispatch', "on:\n  push:", "on:\n  workflow_dispatch:\n  push:")
mutate('beta', '加 pull_request 觸發', "on:\n  push:", "on:\n  pull_request:\n  push:")
mutate('beta', '改成不在 master 觸發', 'branches: [master]', 'branches: [develop]')
mutate('beta', 'paths-ignore 拿掉', "    paths-ignore:\n      - '**/*.md'\n      - 'docs/**'\n", '')
mutate('beta', 'paths-ignore 少一項', "      - 'docs/**'\n", '')
mutate('beta', 'paths-ignore 多一項', "      - 'docs/**'\n", "      - 'docs/**'\n      - 'lib/**'\n")
mutate('beta', 'paths-ignore 換成別的項目', "'docs/**'", "'tool/**'")
mutate('beta', 'paths-ignore 改成 paths 白名單', 'paths-ignore:', 'paths:')
mutate('beta', 'paths-ignore 改 flow 寫法多一項', "    paths-ignore:\n      - '**/*.md'\n      - 'docs/**'\n", "    paths-ignore: ['**/*.md', 'docs/**', 'lib/**']\n")
mutate('beta', 'environment 改成正式的', 'environment: mobile-beta', 'environment: mobile-release')
mutate('beta', '加上 GitHub Release', "          xcodebuild -version\n", "          gh release create v1\n          xcodebuild -version\n")
mutate('beta', '混進正式 build 的掃描', "          xcodebuild -version\n", "          sh tool/scan-artifact-for-stage.sh x\n          xcodebuild -version\n")
mutate('beta', '拿掉 beta-defines', 'while IFS= read -r define; do defines+=("$define"); done < <(sh tool/app_environment.sh beta-defines)', 'true')
mutate('beta', '拿掉 beta 版本號計算', 'beta_version="$(sh tool/beta-version.sh HEAD)"', 'beta_version="1.0.0"')
mutate('beta', 'checkout 沒取完整歷史', "          fetch-depth: 0\n          fetch-tags: true\n", "          fetch-tags: true\n")
mutate('beta', 'checkout 沒取 tag', "          fetch-tags: true\n", '')
mutate('beta', '--build-name 寫死', '--build-name="$beta_version"', '--build-name="0.49.3"')
mutate('beta', 'Beta bundle id 改成正式 id(第一處)', 'beta_bundle_id="com.raychiu.tripline.beta"', 'beta_bundle_id="com.raychiu.tripline"')
mutate('beta', '拿掉 bundle id 核對', 'check "bundle id" CFBundleIdentifier "$beta_bundle_id"', 'true')
mutate('beta', 'Play package_name 改成正式', '--package_name com.raychiu.tripline.beta', '--package_name com.raychiu.tripline')
mutate('beta', '拿掉 Manifest 核對', "'package=\"com.raychiu.tripline.beta\"'", "'x'")
mutate('beta', '拿掉「沒有 /s/ 分享連結」核對', %(if grep -qF -- 'android:pathPrefix="/s/"'), 'if false')
mutate('beta', 'PR 的 CI 用合併 commit 的 SHA 查', 'head_sha=$head&event=pull_request&status=success', 'head_sha=$SHA&event=pull_request&status=success')
mutate('beta', '不看 PR head', '.parents[1].sha', '.sha')
mutate('beta', 'ios 不等 test', "    needs: [check, test, build-number]\n    # test", "    needs: [check, build-number]\n    # test")
mutate('beta', 'beta 加上專案檔改寫', "          xcodebuild -version\n", "          sed -i '' s/0.49.0/0.49.7/ pubspec.yaml\n          xcodebuild -version\n")
mutate('beta', '描述檔下載成正式 App 的', '--bundle-id com.raychiu.tripline.beta ', '--bundle-id com.raychiu.tripline ')
mutate('production', '描述檔下載成 Beta 的', '--bundle-id com.raychiu.tripline ', '--bundle-id com.raychiu.tripline.beta ')
mutate('production', '沒有推到封閉測試') { |t| t.sub(/      - name: 推到封閉測試\n.*?\n\n/m, '') }
mutate('production', '推到別的軌道', '--track_promote_to alpha', '--track_promote_to production')
mutate('production', '推到封閉測試沒指定 build 號', '--version_code "$build_number"', '')
mutate('production', '推到封閉測試只建草稿', '--track_promote_release_status completed', '--track_promote_release_status draft')
mutate('beta', 'Beta 也推到封閉測試') { |t| t.rstrip + "\n\n      - name: 推到封閉測試\n        run: fastlane supply --track internal --track_promote_to alpha\n" }
mutate('beta', 'ios 缺 Associated Domains 核對', "grep -q 'applinks:trip-planner-dby.pages.dev'", "grep -q 'applinks:x'")

# --- 正式專屬 ---
prod = 'production'
mutate(prod, '加 push 觸發', "on:\n  workflow_dispatch:", "on:\n  push:\n    branches: [master]\n  workflow_dispatch:")
mutate(prod, '加 schedule 觸發', "on:\n  workflow_dispatch:", "on:\n  schedule:\n    - cron: '0 0 * * *'\n  workflow_dispatch:")
mutate(prod, '加 workflow_call', "on:\n  workflow_dispatch:", "on:\n  workflow_call:\n  workflow_dispatch:")
mutate(prod, '略過 Beta 檢查預設開啟', "      skip_beta_check:\n        description: 略過「這個 commit 的 Beta 已上傳」檢查(Beta 流程還沒通時才用)\n        required: false\n        default: false", "      skip_beta_check:\n        description: 略過「這個 commit 的 Beta 已上傳」檢查(Beta 流程還沒通時才用)\n        required: false\n        default: true")
mutate(prod, '略過 Beta 檢查不是 boolean', "        default: false\n        type: boolean", "        default: false\n        type: string")
mutate(prod, 'preflight 沒有依選項帶略過旗標', "TRIPLINE_SKIP_BETA_CHECK: ${{ inputs.skip_beta_check && '1' || '' }}", "TRIPLINE_SKIP_BETA_CHECK: '1'")
mutate(prod, '多一個 input', "    inputs:\n", "    inputs:\n      extra:\n        type: string\n")
mutate(prod, '非 master 不會失敗', '[ "$REF" != "refs/heads/master" ]', '[ "$REF" != "refs/heads/main" ]')
mutate(prod, '非 master 只警告不失敗', "            exit 1\n          fi\n\n      - name: Check out source", "          fi\n\n      - name: Check out source")
mutate(prod, 'ios 不需要 preflight', "    needs: [preflight, check, test, build-number]\n    # test 被略過", "    needs: [check, test, build-number]\n    # test 被略過")
mutate(prod, 'github-release 不需要 preflight', "    needs: [preflight, ios, android]", "    needs: [ios, android]")
mutate(prod, 'environment 改成 beta', 'environment: mobile-release', 'environment: mobile-beta')
mutate(prod, '拿掉 environment(沒有審核人)', "    environment: mobile-release\n", '')
mutate(prod, '混進 beta-defines', "          xcodebuild -version\n", "          sh tool/app_environment.sh beta-defines\n          xcodebuild -version\n")
mutate(prod, '混進 --flavor beta', 'flutter build ipa --release --no-codesign --flavor production', 'flutter build ipa --release --no-codesign --flavor beta')
mutate(prod, 'ios 掃描被改成空操作', 'sh tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/Tripline.xcarchive"', 'true')
mutate(prod, 'ios 掃描可被略過', "      - name: 掃描 archive 不含 stage 網址與 Beta 識別\n", "      - name: 掃描 archive 不含 stage 網址與 Beta 識別\n        if: always()\n")
mutate(prod, 'android 掃描被改成空操作', 'sh tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/aab/Tripline.aab"', 'true')
mutate(prod, 'android 掃描排到上傳之後') do |t|
  scan = t[/      # 掃描一定在上傳之前\(沿用的 aab 也掃\)。\n      - name: 掃描 aab.*?\n\n/m]
  t.sub(scan, '').sub(/(          status: completed\n)/, "\\1\n#{scan.sub(/\n\n\z/, "\n")}")
end
mutate(prod, 'Manifest 不核對 /s/ 分享連結', %(            'android:pathPrefix="/s/"' \\\n), '')
mutate(prod, 'github-release 只看 ios', " && needs.android.result == 'success'", '')
mutate(prod, 'github-release 任何 target 都建', "inputs.release_target == 'both' && needs.ios", 'needs.ios')
mutate(prod, 'github-release 不用 CHANGELOG', 'sh tool/changelog-section.sh', 'echo')
mutate(prod, 'Release 說明取不到 contents 寫入權限', 'contents: write', 'contents: read')
mutate(prod, '正式用 Beta 的 bundle id', 'prod_bundle_id="com.raychiu.tripline"', 'prod_bundle_id="com.raychiu.tripline.beta"')
mutate(prod, '正式 Play package_name 是 Beta', '--package_name com.raychiu.tripline ', '--package_name com.raychiu.tripline.beta ')
mutate(prod, '產物名稱帶 Beta', 'Tripline-aab-${{ github.run_id }}', 'TriplineBeta-aab-${{ github.run_id }}')
mutate(prod, '拿掉 preflight 檢查', 'sh tool/production-preflight.sh', 'true')
mutate(prod, '版本號不是 VERSION', 'version="$(sh tool/marketing-version.sh HEAD)"', 'version="1.0.0"')
mutate(prod, '縮排兩倍加上 ref', "          fetch-tags: true\n", "          fetch-tags: true\n          ref: main\n", reindented: true)
mutate(prod, '舊的 auto-release.yml 還在', 'name: Mobile Production', 'name: Mobile Production', extra_files: ['auto-release.yml']) { |t| t.sub('name: Mobile Production', 'name: Mobile Production ') }

# --- CI 專屬 ---
mutate('ci', '加 workflow_dispatch', "  workflow_call:\n", "  workflow_call:\n  workflow_dispatch:\n")
mutate('ci', '拿掉 workflow_call', "  workflow_call:\n", '')
mutate('ci', '守門拆回另一個 job(多佔一台 runner)') { |t| t + "\n  release-guards:\n    name: Release guards\n    runs-on: ubuntu-24.04\n    timeout-minutes: 15\n    steps:\n      - run: true\n" }
mutate('ci', '拿掉 beta-defines 測試', 'sh tool/app_environment.sh beta-defines', 'true')
mutate('ci', '不跑整套測試(只剩 beta-defines 那兩個檔)', "run: sh tool/run-tests.sh -j 4\n", "run: true\n")
mutate('ci', '整套測試只跑一部分', "run: sh tool/run-tests.sh -j 4\n", "run: sh tool/run-tests.sh -j 4 --name x\n")
mutate('ci', 'job 名稱改掉(repo ruleset 的必要檢查)', 'name: Analyze and test', 'name: Test')
mutate('ci', 'CI 加 environment', "    timeout-minutes: 25\n", "    timeout-minutes: 25\n    environment: mobile-beta\n")
mutate('ci', 'CI 不跑 guard 測試', 'tool/tests/*-test.sh', 'x')
# --- 取消過期執行:只取消同一個 PR 被新推送蓋過的 run;master 與被 Beta／正式版呼叫時每次執行各自一組、不取消 ---
CI_GROUP = '  group: mobile-ci-${{ github.event.pull_request.number || github.run_id }}'
CI_CANCEL = "  cancel-in-progress: ${{ github.event_name == 'pull_request' }}"
mutate('ci', '拿掉 concurrency(過期的 run 不會取消)', "concurrency:\n#{CI_GROUP}\n#{CI_CANCEL}\n", '')
mutate('ci', '一律取消(master 與發版呼叫的 CI 也會被取消)', CI_CANCEL, '  cancel-in-progress: true')
mutate('ci', '不取消過期的 run', CI_CANCEL, '  cancel-in-progress: false')
mutate('ci', 'push 也取消', CI_CANCEL, "  cancel-in-progress: ${{ github.event_name != 'workflow_dispatch' }}")
mutate('ci', '以分支分組(master 排隊中的 run 會被後一次蓋掉)', CI_GROUP, '  group: mobile-ci-${{ github.ref }}')
mutate('ci', '固定分組(不同 PR 互相取消)', CI_GROUP, '  group: mobile-ci')
mutate('ci', '以 workflow 名稱分組(被呼叫時與呼叫端同組而互相取消)', CI_GROUP, '  group: ${{ github.workflow }}')
mutate('ci', '與 Beta 同組', CI_GROUP, '  group: mobile-beta')
mutate('ci', 'job 層另設 concurrency', "    timeout-minutes: 25\n", "    timeout-minutes: 25\n    concurrency: mobile-beta\n")
# --- 合併後不重跑相同 tree:只有 push 到 master 才判斷,判斷錯或查不到都要完整跑 ---
REUSE_IF = "        if: github.event_name == 'push' && github.workflow == 'Mobile CI'\n"
SKIP_IF = "        if: steps.reuse.outputs.tested != 'true'\n"
mutate('ci', "ci 在 PR 也判斷是否略過") { |t| t.sub(REUSE_IF, "        if: github.workflow == 'Mobile CI'\n") }
mutate('ci', "ci 被 Beta 與正式版呼叫時也判斷是否略過") { |t| t.sub(REUSE_IF, "        if: github.event_name == 'push'\n") }
mutate('ci', "ci 判斷步驟沒有條件") { |t| t.sub(REUSE_IF, '') }
mutate('ci', "ci 判斷不經腳本,一律當作已驗證") { |t| t.sub('sh tool/ci-tree-tested.sh "$REPO" "$SHA"', 'echo tested=true') }
mutate('ci', "ci 判斷腳本之後再補寫 tested=true") { |t| t.sub('"$SHA" >> "$GITHUB_OUTPUT"', %("$SHA" >> "$GITHUB_OUTPUT"; echo tested=true >> "$GITHUB_OUTPUT")) }
mutate('ci', "ci 判斷的不是這次的 commit") { |t| t.sub('SHA: ${{ github.sha }}', 'SHA: ${{ github.event.before }}') }
mutate('ci', "ci 的步驟沒有接上判斷結果") { |t| t.sub(SKIP_IF, '') }
mutate('ci', "ci 的步驟在查不到結果時略過") { |t| t.sub(SKIP_IF, "        if: steps.reuse.outputs.tested == 'false'\n") }
mutate('ci', "ci 缺少讀 CI 紀錄的權限") { |t| t.sub("      actions: read\n", '') }
mutate('ci', "ci 整個 job 加條件(必要檢查會變成略過)") { |t| t.sub("    runs-on: ubuntu-24.04\n", "    if: github.event_name != 'push'\n    runs-on: ubuntu-24.04\n") }
mutate('ci', '判斷結果被後面的同名輸出步驟蓋掉', "      - name: Get dependencies\n", "      - name: 蓋掉\n        id: reuse\n#{SKIP_IF}        run: echo tested=true >> \"$GITHUB_OUTPUT\"\n\n      - name: Get dependencies\n")
# --- 發版守門只在 tool/ 或 .github/ 有變更時跑,判斷不出來就跑 ---
GUARD_IF = "        if: steps.reuse.outputs.tested != 'true' && steps.guards.outputs.needed != 'false'\n"
mutate('ci', '守門判斷沒有輸出時略過', GUARD_IF, GUARD_IF.sub("!= 'false'", "== 'true'"))
mutate('ci', '守門永遠不跑', GUARD_IF, GUARD_IF.sub("!= 'false'", "!= 'false' && false"))
mutate('ci', '守門判斷不經腳本,一律不跑', 'sh tool/release-guards-needed.sh "$EVENT"', 'echo needed=false')
mutate('ci', '守門判斷腳本之後再補寫 needed=false', '"$EVENT" >> "$GITHUB_OUTPUT"', %("$EVENT" >> "$GITHUB_OUTPUT"; echo needed=false >> "$GITHUB_OUTPUT"))
mutate('ci', '守門判斷的事件名稱寫死成 PR', 'EVENT: ${{ github.event_name }}', 'EVENT: pull_request')
mutate('ci', '守門判斷被後面的同名輸出步驟蓋掉', "      - name: Get dependencies\n", "      - name: 蓋掉\n        id: guards\n#{SKIP_IF}        run: echo needed=false >> \"$GITHUB_OUTPUT\"\n\n      - name: Get dependencies\n")
mutate('ci', '守門判斷排在守門之後(沒有輸出)') do |t|
  step = t[/      - name: tool\/ 或 \.github\/ 有變更嗎\n.*?\n\n/m]
  step ? t.sub(step, '').sub("      - name: Get dependencies\n", "#{step}      - name: Get dependencies\n") : t
end
mutate('ci', 'checkout 只取一層(看不到 master,每次都會跑守門)', "          fetch-depth: 2\n", "          fetch-depth: 1\n")
mutate('ci', '別的步驟也跟著守門一起略過', "#{SKIP_IF}        run: flutter pub get\n", "#{GUARD_IF}        run: flutter pub get\n")
mutate('ci', '拿掉每次都跑的 app 環境檢查', 'run: sh tool/tests/app-environment-test.sh', 'run: true')
mutate('ci', 'app 環境檢查也跟著守門一起略過', "#{SKIP_IF}        run: sh tool/tests/app-environment-test.sh\n", "#{GUARD_IF}        run: sh tool/tests/app-environment-test.sh\n")

# API 契約副本的過期提醒:不擋合併,但步驟本身不可消失、不可改成別的比對方式
CONTRACT_RUN = "run: sh tool/check-api-contract.sh operations test/fixtures/api-operations.json\n"
mutate('ci', '拿掉 API 契約的過期提醒', CONTRACT_RUN, "run: true\n")
mutate('ci', 'API 契約改用看不到方法的比對', CONTRACT_RUN, CONTRACT_RUN.sub('operations', 'paths'))
mutate('ci', 'API 契約比對別的副本', CONTRACT_RUN, CONTRACT_RUN.sub('api-operations.json', 'other.json'))
mutate('ci', 'API 契約的提醒沒有時限', "        timeout-minutes: 1\n        #{CONTRACT_RUN}", "        #{CONTRACT_RUN}")
mutate('ci', 'API 契約的提醒跟著守門一起略過') { |t| t.sub(/(      - name: API 契約[^\n]*\n)#{Regexp.escape(SKIP_IF)}/) { "#{$1}#{GUARD_IF}" } }
# 被呼叫的 CI 要求 actions: read,呼叫端沒給的話整個 workflow 啟動就失敗
%w[beta production].each do |k|
  mutate(k, 'test 沒把 actions: read 給 CI', "      actions: read\n    uses: ./.github/workflows/mobile.yml\n", "    uses: ./.github/workflows/mobile.yml\n")
end


# --- 共用守門必須擋的繞過寫法(beta 與正式都測) ---
%w[beta production].each do |k|
  mutate(k, 'set -e +e', "          xcodebuild -version\n", "          set -e +e\n          xcodebuild -version\n")
  mutate(k, 'set -eu +e -o pipefail', "          xcodebuild -version\n", "          set -eu +e -o pipefail\n          xcodebuild -version\n")
  mutate(k, 'then 後面的 set +e', "          xcodebuild -version\n", "          if true; then set +e; fi\n          xcodebuild -version\n")
  mutate(k, '; true 收尾', "          xcodebuild -version\n", "          xcodebuild -version; true\n")
  mutate(k, '&& : 收尾', "          xcodebuild -version\n", "          xcodebuild -version && :\n")
  mutate(k, '檔尾多一份 --- 文件', 'name: Mobile', '') { |t| t.rstrip + "\n---\nname: extra\n" }
  mutate(k, '檔頭前多一份 --- 文件', 'name: Mobile', '') { |t| "name: extra\n---\n" + t }
  mutate(k, 'toJSON(secrets) 放步驟層 env', "          GH_TOKEN: ${{ github.token }}\n          REPO", "          GH_TOKEN: ${{ toJSON(secrets) }}\n          REPO") if k == 'beta'
  mutate(k, 'toJSON(secrets) 取代 secret 值', '${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}', '${{ toJSON(secrets) }}')
  mutate(k, 'git -C dir checkout', "          xcodebuild -version\n", "          git -C . checkout main\n          xcodebuild -version\n")
  mutate(k, 'git --git-dir switch', "          xcodebuild -version\n", "          git --git-dir=.git switch main\n          xcodebuild -version\n")
  mutate(k, 'checkout 的 with 是運算式字串', "        with:\n          fetch-depth: 0\n          fetch-tags: true\n", "        with: ${{ fromJSON('{\"ref\":\"main\"}') }}\n")
  mutate(k, '步驟指定 shell: bash {0}', 'x', 'x') { |t| t.sub("      - name: Get dependencies\n        run: flutter pub get\n", "      - name: Get dependencies\n        shell: bash {0}\n        run: flutter pub get\n") }
  mutate(k, '步驟指定 shell: sh', 'x', 'x') { |t| t.sub("      - name: Get dependencies\n        run: flutter pub get\n", "      - name: Get dependencies\n        shell: sh\n        run: flutter pub get\n") }
  mutate(k, 'git -c k=v reset', "          xcodebuild -version\n", "          git -c a=b reset --hard x\n          xcodebuild -version\n")
  mutate(k, 'git restore --source', "          xcodebuild -version\n", "          git restore --source=main .\n          xcodebuild -version\n")
  mutate(k, 'job 層 defaults.run.shell', "    timeout-minutes: 75\n", "    timeout-minutes: 75\n    defaults:\n      run:\n        shell: bash {0}\n")
  mutate(k, '最上層 defaults.run.shell', "permissions:\n  contents: read\n\nenv:", "permissions:\n  contents: read\n\ndefaults:\n  run:\n    shell: bash {0}\n\nenv:")
  mutate(k, 'secret 放進沒用到它的步驟 env', "      - name: Get dependencies\n        run: flutter pub get\n", "      - name: Get dependencies\n        env:\n          UNUSED: ${{ secrets.GOOGLE_MAPS_IOS_API_KEY }}\n        run: flutter pub get\n")
end

# 共用守門的 ci 版本也要擋最基本的繞過
mutate('ci', 'CI 的 set -e +e', "        run: flutter pub get\n", "        run: |\n          set -e +e\n          flutter pub get\n")
mutate('ci', 'CI 的 continue-on-error', "        run: flutter analyze --no-fatal-infos\n", "        run: flutter analyze --no-fatal-infos\n        continue-on-error: true\n")
# --- 發版 workflow 的守門呼叫一定帶 --group(只有 CI 可用 --ci) ---
def run_check(kind, script_text)
  Dir.mktmpdir do |dir|
    path = File.join(ROOT, "tool/.tmp-check-#{kind}-#{Process.pid}.sh")
    File.write(path, script_text)
    ok = system('sh', path, out: File::NULL, err: File::NULL)
    File.delete(path)
    ok
  end
end

%w[beta production].each do |k|
  script = File.read(File.join(ROOT, "tool/check-#{k}-workflow.sh"))
  if run_check(k, script) then pass("check-#{k}-workflow.sh 原樣通過") else bad("check-#{k}-workflow.sh 原樣沒通過") end
  nogroup = script.sub(" --group mobile-#{k}", '')
  if nogroup == script then bad("#{k} 沒有可移除的 --group") elsif run_check(k, nogroup) then bad("#{k} 守門呼叫漏 --group 沒被擋下") else pass("#{k} 守門呼叫漏 --group 轉紅") end
  ci_flag = script.sub(" --group mobile-#{k}", ' --ci')
  if run_check(k, ci_flag) then bad("#{k} 用 --ci 代替 --group 沒被擋下") else pass("#{k} 用 --ci 代替 --group 轉紅(--ci 只給 CI 的 workflow)") end
end

# --- 必要項只讀「去註解後的實際指令」:只出現在註解裡不算數 ---
%w[beta production].each do |k|
  bid = k == 'beta' ? 'beta_bundle_id' : 'prod_bundle_id'
  mutate(k, '--no-codesign 只剩註解', 'flutter build ipa --release --no-codesign', "# --no-codesign\n          flutter build ipa --release") { |t| t.sub('flutter build ipa --release --no-codesign', "true # --no-codesign\n          flutter build ipa --release") }
  mutate(k, 'bundle id 核對整行被註解掉', %(check "bundle id" CFBundleIdentifier "$#{bid}"), %(# check "bundle id" CFBundleIdentifier "$#{bid}"))
  mutate(k, 'bundle id 核對改成行尾註解', %(check "bundle id" CFBundleIdentifier "$#{bid}"), %(true # CFBundleIdentifier "$#{bid}"))
  mutate(k, '上傳重試只出現在註解', 'sh tool/upload-with-retry.sh upload -- xcodebuild', 'xcodebuild') { |t| t.sub('sh tool/upload-with-retry.sh upload -- xcodebuild', "xcodebuild") .sub("          upload_options=", "          # sh tool/upload-with-retry.sh upload -- xcodebuild\n          upload_options=") }
  mutate(k, 'Play 上傳重試只出現在註解', 'sh tool/upload-with-retry.sh upload -- fastlane supply', 'fastlane supply') { |t| t.sub('sh tool/upload-with-retry.sh upload -- fastlane supply', "# sh tool/upload-with-retry.sh upload -- fastlane supply\n          fastlane supply") }
end
mutate('production', 'ios 掃描只剩註解', 'sh tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/Tripline.xcarchive"', '# sh tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/Tripline.xcarchive"')

# --- 偽造步驟標記:把掃描步驟清空,改在更晚的步驟(dSYM,已在匯出之後)用 echo @@STEP:ios:9@@ 冒充它。
# 標記切分的舊實作會把後面的掃描指令算到第 9 步(位置在匯出前),守門誤判通過;
# 改讀語法樹產生的 JSON 後,掃描指令實際在第 11 步、排在匯出之後,必須轉紅。
mutate('production', '用偽造標記讓匯出後的掃描冒充掃描步驟', '', '') { |t|
  scan = 'sh tool/scan-artifact-for-stage.sh "$RUNNER_TEMP/Tripline.xcarchive"'
  dsyms = 'dsyms="$RUNNER_TEMP/Tripline.xcarchive/dSYMs"'
  t.sub(scan, 'true').sub(dsyms, "echo @@STEP:ios:9@@\n          #{scan}\n          #{dsyms}")
}

puts "mutation 總結:#{$fails} FAIL"
exit($failed ? 1 : 0)
