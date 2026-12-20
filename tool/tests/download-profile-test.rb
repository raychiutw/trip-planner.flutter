#!/usr/bin/env ruby
# frozen_string_literal: true

# tool/download-profile.rb 的測試:以假的 App Store Connect 回應(不呼叫真實 API)驗證
# 只安裝「名稱、類型 IOS_APP_STORE、狀態 ACTIVE、bundle id」都對的描述檔,找不到或內容不對就失敗。
# 以環境變數 DOWNLOAD_PROFILE_SCRIPT 可換成被 mutation 的腳本(見 download-profile-test.sh)。
require 'base64'
require 'json'
require 'openssl'
require 'tmpdir'

ROOT = File.expand_path('../..', __dir__)
SCRIPT = ENV.fetch('DOWNLOAD_PROFILE_SCRIPT', File.join(ROOT, 'tool/download-profile.rb'))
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
ASC = { key_pem: EC.to_pem, key_id: 'KEY1234567', issuer_id: '00000000-0000-0000-0000-000000000000' }.freeze
BUNDLE = 'com.raychiu.tripline'
NAME = 'Tripline App Store CI'

def content_for(bundle) = "CMS...<plist><key>application-identifier</key><string>8Z6WVFJ574.#{bundle}</string></plist>..."

def profile(id:, uuid:, bundle_ref: 'B1', name: NAME, type: 'IOS_APP_STORE', state: 'ACTIVE', expires: '2027-06-01T00:00:00.000+0000', content: content_for(BUNDLE))
  { 'type' => 'profiles', 'id' => id,
    'attributes' => { 'name' => name, 'profileType' => type, 'profileState' => state, 'uuid' => uuid,
                      'expirationDate' => expires, 'profileContent' => Base64.strict_encode64(content) },
    'relationships' => { 'bundleId' => { 'data' => { 'type' => 'bundleIds', 'id' => bundle_ref } } } }
end

INCLUDED = [{ 'type' => 'bundleIds', 'id' => 'B1', 'attributes' => { 'identifier' => BUNDLE } },
            { 'type' => 'bundleIds', 'id' => 'B2', 'attributes' => { 'identifier' => 'com.raychiu.tripline.beta' } }].freeze

class Fake
  attr_reader :calls

  def initialize(data, status: 200, raw: nil)
    @data = data
    @status = status
    @raw = raw
    @calls = []
  end

  def call(method, url, headers, _body)
    @calls << [method, url, headers]
    [@status, @raw || JSON.generate('data' => @data, 'included' => INCLUDED)]
  end
end

def run(data, **opts)
  fake = Fake.new(data, **opts)
  Dir.mktmpdir do |dir|
    dirs = [File.join(dir, 'a'), File.join(dir, 'b')]
    result = DownloadProfile.install(bundle_id: BUNDLE, name: NAME, asc: ASC, dirs: dirs, transport: fake.method(:call))
    files = dirs.map { |d| Dir[File.join(d, '*.mobileprovision')] }
    contents = files.flatten.map { |f| File.binread(f) }
    return [:ok, result, files, contents, fake]
  end
rescue DownloadProfile::Error => e
  [:error, e.message, nil, nil, fake]
end

U1 = '11111111-1111-1111-1111-111111111111'
U2 = '22222222-2222-2222-2222-222222222222'

status, result, files, contents, fake = run([profile(id: 'P1', uuid: U1)])
check '正常:安裝成功', status == :ok
check '正常:兩個描述檔目錄都寫入 <uuid>.mobileprovision', files&.map { |f| f.map { |x| File.basename(x) } } == [["#{U1}.mobileprovision"], ["#{U1}.mobileprovision"]]
check '正常:寫入的是解碼後的內容', contents&.all? { |c| c == content_for(BUNDLE) }
check '正常:回傳 uuid', result.is_a?(Hash) && result[:uuid] == U1
url = fake.calls.first&.at(1).to_s
check '查詢帶名稱與類型篩選', url.include?('filter%5Bname%5D=Tripline+App+Store+CI') && url.include?('filter%5BprofileType%5D=IOS_APP_STORE')
check '以 JWT 認證', fake.calls.first&.at(2)&.fetch('Authorization', '').to_s.start_with?('Bearer ')

status, result, = run([profile(id: 'P1', uuid: U1, expires: '2027-01-01T00:00:00.000+0000'),
                       profile(id: 'P2', uuid: U2, expires: '2027-09-01T00:00:00.000+0000')])
check '多個有效描述檔:取到期最晚的', status == :ok && result[:uuid] == U2

status, msg, = run([])
check '找不到:失敗且提示要建立的名稱與 bundle id', status == :error && msg.include?(NAME) && msg.include?(BUNDLE)

status, = run([profile(id: 'P1', uuid: U1, state: 'INVALID')])
check '只有失效的描述檔:失敗', status == :error

status, = run([profile(id: 'P1', uuid: U1, bundle_ref: 'B2')])
check '描述檔屬於別的 bundle id:失敗', status == :error

status, = run([profile(id: 'P1', uuid: U1, type: 'IOS_APP_DEVELOPMENT')])
check '類型不是 App Store:失敗', status == :error

status, = run([profile(id: 'P1', uuid: U1, name: 'Tripline App Store CI old')])
check '名稱不完全相同:失敗', status == :error

status, = run([profile(id: 'P1', uuid: U1, content: content_for('com.example.other'))])
check '內容的 application-identifier 不是這個 bundle id:失敗', status == :error

status, = run([profile(id: 'P1', uuid: '../../evil')])
check 'uuid 不是 UUID(避免寫出目錄外):失敗', status == :error

status, = run([], status: 401)
check 'HTTP 401:失敗', status == :error

status, = run([], raw: 'not json')
check '回應不是 JSON:失敗', status == :error

puts "download-profile 總結:#{$fails} FAIL"
exit($fails.zero? ? 0 : 1)
