#!/usr/bin/env ruby
# frozen_string_literal: true

# tool/wait-for-testflight.rb 的測試:以假的 App Store Connect 回應驗證可測、處理失敗、逾時與缺參數。
require 'json'
require 'open3'

ROOT = File.expand_path('../..', __dir__)
SCRIPT = File.join(ROOT, 'tool/wait-for-testflight.rb')
load SCRIPT

$fails = 0
def check(name, cond)
  puts "#{cond ? 'ok  ' : 'FAIL'} #{name}"
  $fails += 1 unless cond
end

# 假的 API:依序回應;sleep 不真的睡。
module Fake
  @responses = []
  class << self
    attr_accessor :responses, :calls
  end
end
module TestFlightStatus
  module_function

  def jwt(**) = 'jwt'

  def request(path, _token)
    Fake.calls << path
    r = Fake.responses.shift or raise 'no more fake responses'
    raise r if r.is_a?(Exception)

    r
  end
end
module Kernel
  def sleep(*) = 0
end

def wait(timeout: 1_000)
  TestFlightStatus.wait(bundle_id: 'com.raychiu.tripline.beta', public_version: '0.49.3', build_number: '1000001',
                        private_key_pem: 'x', key_id: 'k', issuer_id: 'i', timeout: timeout, interval: 1)
  :ready
rescue StandardError => e
  e.message
end

def app = { 'data' => [{ 'id' => 'APP' }] }
def build(state) = { 'data' => [{ 'id' => 'B1', 'attributes' => { 'processingState' => state } }] }
def detail(state) = { 'data' => { 'attributes' => { 'internalBuildState' => state } } }

def scenario(*responses)
  Fake.responses = responses
  Fake.calls = []
  yield
end

scenario(app, { 'data' => [] }, build('PROCESSING'), build('VALID'), detail('READY_FOR_BETA_TESTING')) do
  check '還沒出現、處理中、最後可測:回傳 ready', wait == :ready
end
scenario(app, build('INVALID')) do
  check '處理失敗(INVALID):丟錯', wait =~ /processing failed/ ? true : false
end
scenario(app, build('VALID'), detail('MISSING_EXPORT_COMPLIANCE')) do
  check '出口合規缺失:丟錯', wait =~ /not available/ ? true : false
end
scenario(app, build('VALID'), TestFlightStatus::APIError.new(404, 'nf'), build('VALID'), detail('IN_BETA_TESTING')) do
  check 'beta 詳細資料 404:繼續等', wait == :ready
end
scenario(app, TestFlightStatus::APIError.new(503, 'down'), build('VALID'), detail('READY_FOR_BETA_TESTING')) do
  check '5xx 可重試', wait == :ready
end
scenario(app, TestFlightStatus::APIError.new(401, 'bad')) do
  check '401 不重試、丟錯', wait == 'bad'
end
scenario(app, build('PROCESSING')) do
  check '逾時:timeout 0 直接丟錯', wait(timeout: 0) =~ /Timed out/ ? true : false
end

# 命令列:缺參數失敗、--bundle-id 必填
out, status = Open3.capture2e({ 'ASC_KEY_PATH' => 'x', 'ASC_KEY_ID' => 'k', 'ASC_ISSUER_ID' => 'i' }, 'ruby', SCRIPT, '--version', '1', '--build-number', '2')
check '缺 --bundle-id:結束碼非 0 並說明', !status.success? && out.include?('--bundle-id')
out, status = Open3.capture2e({}, 'ruby', SCRIPT, '--bundle-id', 'a', '--version', '1', '--build-number', '2')
check '缺 ASC_*:結束碼非 0', !status.success? && out.include?('ASC_KEY_ID')

puts "wait-for-testflight 測試:#{$fails} FAIL"
exit($fails.zero? ? 0 : 1)
