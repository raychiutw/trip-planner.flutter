#!/usr/bin/env ruby
# frozen_string_literal: true

# tool/next-build-number.rb 的測試:以假的商店回應(不呼叫真實 API)驗證
#   新號 = max(App Store Connect 最大 build 號, Play 所有軌道與 bundle 的最大 versionCode, 起點 - 1) + 1,
#   任一邊查詢失敗或回應看不懂就失敗(不得退回猜測值或 run number),超過 2,100,000,000 失敗。
# 以環境變數 NEXT_BUILD_NUMBER_SCRIPT 可換成被 mutation 的腳本(workflow_guard_test 之外的 mutation 在本檔最後)。
require 'json'
require 'open3'
require 'openssl'
require 'tmpdir'

ROOT = File.expand_path('../..', __dir__)
SCRIPT = ENV.fetch('NEXT_BUILD_NUMBER_SCRIPT', File.join(ROOT, 'tool/next-build-number.rb'))
unless File.exist?(SCRIPT)
  puts "FAIL 找不到被測檔案 #{SCRIPT}"
  exit 1
end
load SCRIPT

$fails = 0
def check(name, cond)
  puts "#{cond ? 'ok  ' : 'FAIL'} #{name}"
  $fails += 1 unless cond
end

EC = OpenSSL::PKey::EC.generate('prime256v1')
RSA = OpenSSL::PKey::RSA.new(2048)
SERVICE_ACCOUNT = JSON.generate(client_email: 'ci@example.iam.gserviceaccount.com', private_key: RSA.to_pem,
                                token_uri: 'https://oauth2.googleapis.com/token')

# 假商店。asc:{builds:[[版本,...]頁...], status:}、play:{tracks:[[code..]..], bundles:[..], ...}
class FakeStores
  attr_reader :calls

  def initialize(asc_pages: [%w[10 20]], app_found: true, app_bundle: 'com.raychiu.tripline', apps: nil, asc_status: 200, asc_raw: nil,
                 token_status: 200, edit_status: 200, tracks: [%w[5 7]], bundles: [6], tracks_raw: nil, tracks_status: 200)
    @asc_pages = asc_pages
    @app_bundle = app_bundle
    @apps = apps
    @app_found = app_found
    @asc_status = asc_status
    @asc_raw = asc_raw
    @token_status = token_status
    @edit_status = edit_status
    @tracks = tracks
    @bundles = bundles
    @tracks_raw = tracks_raw
    @tracks_status = tracks_status
    @calls = []
  end

  def call(method, url, _headers, _body)
    @calls << "#{method} #{url}"
    case [method, url]
    in ['GET', %r{/v1/apps\?}]
      return [@asc_status, @asc_raw] if @asc_raw && @asc_status != 200

      return [@asc_status, JSON.generate(data: @apps.map { |id, b| { 'id' => id, 'attributes' => { 'bundleId' => b } } })] if @apps

      [@asc_status, JSON.generate(data: @app_found ? [{ 'id' => 'APP1', 'attributes' => { 'bundleId' => @app_bundle } }] : [])]
    in ['GET', %r{/v1/builds\?}]
      return [@asc_status, @asc_raw] if @asc_raw

      [200, JSON.generate(page(0))]
    in ['GET', %r{/page/(\d+)}]
      [200, JSON.generate(page(Regexp.last_match(1).to_i))]
    in ['POST', %r{oauth2.googleapis.com/token}]
      [@token_status, JSON.generate(access_token: 'tok')]
    in ['POST', %r{/edits\z}]
      [@edit_status, JSON.generate(id: 'EDIT1')]
    in ['GET', %r{/edits/EDIT1/tracks\z}]
      return [@tracks_status, @tracks_raw] if @tracks_raw

      [@tracks_status, JSON.generate(tracks: @tracks.map { |codes| { track: 't', releases: [{ versionCodes: codes }] } })]
    in ['GET', %r{/edits/EDIT1/bundles\z}]
      [200, JSON.generate(bundles: @bundles.map { |c| { versionCode: c } })]
    in ['DELETE', %r{/edits/EDIT1\z}]
      [204, '']
    else
      [404, '{}']
    end
  end

  def page(index)
    nxt = index + 1 < @asc_pages.length ? { next: "https://api.appstoreconnect.apple.com/page/#{index + 1}" } : {}
    { data: @asc_pages[index].map { |v| { 'attributes' => { 'version' => v, 'uploadedDate' => '2026-07-01T00:00:00Z', 'processingState' => 'VALID' } } }, links: nxt }
  end
end

def run(stores, start: 80_000)
  NextBuildNumber.compute(
    start: start, bundle_id: 'com.raychiu.tripline', package_name: 'com.raychiu.tripline',
    asc: { key_pem: EC.to_pem, key_id: 'K', issuer_id: 'I' }, play_service_account: SERVICE_ACCOUNT,
    transport: stores
  )
rescue NextBuildNumber::Error => e
  e
end

def failed?(result) = result.is_a?(NextBuildNumber::Error)

# --- 取大的 ---
check '兩邊最大值不同:取 Play 的較大者 +1', run(FakeStores.new(asc_pages: [%w[90000 90100]], tracks: [%w[95000 95001]], bundles: [94000])) == 95_002
check '兩邊最大值不同:取 ASC 的較大者 +1', run(FakeStores.new(asc_pages: [%w[96000 90100]], tracks: [%w[95000]], bundles: [])) == 96_001
check 'bundle 的 versionCode 也算(不在任何軌道的已上傳 bundle)', run(FakeStores.new(asc_pages: [%w[81000]], tracks: [%w[81001]], bundles: [82_000])) == 82_001
check 'ASC 分頁:跨頁取最大', run(FakeStores.new(asc_pages: [%w[81000 81002], %w[85000], %w[82000]], tracks: [%w[1]], bundles: [])) == 85_001
# --- 起點 ---
check '全部低於起點:取起點(正式 80,000)', run(FakeStores.new(asc_pages: [%w[78650]], tracks: [%w[78000]], bundles: [])) == 80_000
check '剛好等於起點 -1:取起點', run(FakeStores.new(asc_pages: [%w[79999]], tracks: [%w[1]], bundles: [])) == 80_000
check '剛好等於起點:起點 +1', run(FakeStores.new(asc_pages: [%w[80000]], tracks: [%w[1]], bundles: [])) == 80_001
check '兩邊都還沒有任何 build:取起點', run(FakeStores.new(asc_pages: [[]], tracks: [], bundles: [])) == 80_000
check 'Beta 起點 1:兩邊皆空回 1', run(FakeStores.new(asc_pages: [[]], tracks: [], bundles: []), start: 1) == 1
check 'Beta 起點 1:已有 5 回 6', run(FakeStores.new(asc_pages: [%w[5]], tracks: [%w[3]], bundles: []), start: 1) == 6
# --- 失敗:不得退回猜測值 ---
check 'ASC 查詢 500:失敗', failed?(run(FakeStores.new(asc_status: 500, asc_raw: '{}')))
check 'ASC 401:失敗', failed?(run(FakeStores.new(asc_status: 401, asc_raw: '{"errors":[]}')))
check '找不到這顆 App:失敗', failed?(run(FakeStores.new(app_found: false)))
check 'ASC 回應不是 JSON:失敗', failed?(run(FakeStores.new(asc_raw: 'not json')))
check 'ASC 回應缺 data:失敗', failed?(run(FakeStores.new(asc_raw: '{"foo":1}')))
check 'ASC build 版本不是數字:失敗', failed?(run(FakeStores.new(asc_pages: [%w[1.2.3]])))
check 'ASC build 版本是空字串:失敗', failed?(run(FakeStores.new(asc_pages: [['']])))
check 'Play 取 token 失敗:失敗', failed?(run(FakeStores.new(token_status: 401)))
check 'Play 建立 edit 失敗(403):失敗', failed?(run(FakeStores.new(edit_status: 403)))
check 'Play 軌道查詢失敗:失敗', failed?(run(FakeStores.new(tracks_status: 500, tracks_raw: '{}')))
check 'Play 軌道回應不是 JSON:失敗', failed?(run(FakeStores.new(tracks_raw: '<html>')))
check 'Play versionCode 不是數字:失敗', failed?(run(FakeStores.new(tracks: [%w[abc]])))
bad_account = begin
  NextBuildNumber.compute(start: 1, bundle_id: 'a', package_name: 'a', asc: { key_pem: EC.to_pem, key_id: 'K', issuer_id: 'I' },
                          play_service_account: 'not json', transport: FakeStores.new)
rescue NextBuildNumber::Error => e
  e
end
check 'Play 服務帳戶 JSON 壞掉:失敗', failed?(bad_account)
# --- 上限 ---
check '剛好 2,099,999,999 → 2,100,000,000', run(FakeStores.new(asc_pages: [%w[2099999999]])) == 2_100_000_000
check '已是 2,100,000,000 → 超過上限失敗', failed?(run(FakeStores.new(asc_pages: [%w[2100000000]])))
check 'Play 最大值超過上限也失敗', failed?(run(FakeStores.new(tracks: [%w[2100000000]])))
# 2026-12-20 正式版 run 50597642868 算出 29588867494:不猜原因，失敗並列出是哪個 build。
# 查證結果(run 50606309943):是 2026-07-13～17 舊流程用 GitHub run id 當 iOS build 號的 13 個 build,
# 留在舊版本 train;Apple 的 build 號只在同一版本內比較，Android 也不可能有這種號碼 → 不計入，照常 +1。
check 'ASC 有超過上限的舊 build 號:不計入，照常 +1', run(FakeStores.new(asc_pages: [%w[29588867493 80001]], tracks: [%w[80001]], bundles: [80_001])) == 80_002
check 'ASC 只有超過上限的舊 build 號:取起點', run(FakeStores.new(asc_pages: [%w[29588867493]], tracks: [], bundles: [])) == 80_000
over = run(FakeStores.new(asc_pages: [%w[2100000000]], tracks: [%w[80001]], bundles: [80_001]))
check '超過上限的錯誤訊息分別列出 ASC 與 Play 的最大值(才查得出是哪邊)', failed?(over) &&
  over.message.include?('App Store Connect 最大 2100000000') && over.message.include?('Play 最大 80001')
wrong_app = run(FakeStores.new(app_bundle: 'com.raychiu.tripline.beta'))
check '找到的 App 不是這個 bundle id:失敗並列出實際拿到的', failed?(wrong_app) && wrong_app.message.include?('com.raychiu.tripline.beta')
both = FakeStores.new(apps: [%w[BETA com.raychiu.tripline.beta], %w[STABLE com.raychiu.tripline]])
check 'ASC 的 bundle id 篩選連 .beta 也回(Beta 排前面):挑完全相符的正式版', !failed?(run(both)) && both.calls.any? { |c| c.include?('filter%5Bapp%5D=STABLE') }
# --- 查詢的對象 ---
s = FakeStores.new
run(s)
check '查 ASC 用 bundle id、Play 用 package name;用完刪掉 edit', s.calls.any? { |c| c.include?('filter%5BbundleId%5D=com.raychiu.tripline') } && s.calls.any? { |c| c.include?('/applications/com.raychiu.tripline/edits') } && s.calls.last.start_with?('DELETE')
check '查詢只用 GET／POST／DELETE,沒有寫入商店內容', s.calls.none? { |c| c =~ /^(PUT|PATCH)/ } && s.calls.none? { |c| c.include?(':commit') }

# --- validate:給兩個 job 驗證從 needs 取得的號碼 ---
check 'validate:合法正整數原樣輸出', NextBuildNumber.validate('80001') == 80_001
check 'validate:空字串失敗', (NextBuildNumber.validate('') rescue :err) == :err
check 'validate:非數字失敗', (NextBuildNumber.validate('abc') rescue :err) == :err
check 'validate:前導 0 失敗', (NextBuildNumber.validate('0123') rescue :err) == :err
check 'validate:超過上限失敗', (NextBuildNumber.validate('2100000001') rescue :err) == :err

# --- 命令列 ---
def cli(*args, env: {})
  Open3.capture3(env, 'ruby', SCRIPT, *args)
end
_, err, st = cli('compute', '--start', '1', '--bundle-id', 'a', '--package-name', 'a')
check 'CLI:缺機密環境變數失敗且不輸出號碼', !st.success? && err.include?('缺少環境變數')
out, _, st = cli('validate', '80001')
check 'CLI validate 80001 成功', st.success? && out.strip == '80001'
out, _, st = cli('validate', 'x')
check 'CLI validate x 失敗且 stdout 為空', !st.success? && out.empty?
# 腳本本身沒有任何退路:不讀 GITHUB_RUN_NUMBER、不猜值
code = File.read(SCRIPT).lines.reject { |l| l.strip.start_with?('#') }.join
check '腳本不讀 GITHUB_RUN_NUMBER／RUN_ATTEMPT／RUN_ID', code !~ /GITHUB_RUN_/

puts "next-build-number 測試:#{$fails} FAIL"
exit($fails.zero? ? 0 : 1)
