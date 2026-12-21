#!/usr/bin/env ruby
# frozen_string_literal: true

# 算出這次要上傳的 build 號(iOS 的 CFBundleVersion 與 Android 的 versionCode 共用同一個號)。
# 公式只在這裡;workflow 不得自己算號(守門有檢查)。
#
#   新號 = max(App Store Connect 這顆 App 所有 build 的最大號,
#              Play 這個 package 所有軌道與已上傳 bundle 的最大 versionCode,
#              起點 - 1) + 1
#   起點:正式 80,000(承接舊算式在商店留下的最大號約 78,6xx)、Beta 1(新 App)。上限 2,100,000,000(Android versionCode)。
#
# 任一邊查詢失敗、回應看不懂、號碼不是數字、超過上限,一律失敗(結束碼 1、stdout 不輸出任何號碼),
# 沒有任何退路(不退回 run number、不猜值)。這樣號碼只在真的上傳時才增長,兩個商店永遠同號。
# 並行的 run 由 workflow 的 concurrency 排隊,所以查詢到下一次上傳之間不會被別的 run 插隊。
#
# 用法:
#   ruby tool/next-build-number.rb compute --start N --bundle-id ID --package-name PKG
#     需要環境變數 ASC_KEY_ID、ASC_ISSUER_ID、ASC_PRIVATE_KEY(App Store Connect API key)與
#     GOOGLE_PLAY_SERVICE_ACCOUNT_JSON(Play 服務帳戶);都是 CI 上傳本來就用的,不需要新 secret。唯讀查詢。
#   ruby tool/next-build-number.rb validate N     # 驗證上一個 job 傳來的號碼並原樣輸出
require 'base64'
require 'json'
require 'net/http'
require 'openssl'
require 'uri'

module NextBuildNumber
  LIMIT = 2_100_000_000
  MAX_PAGES = 100
  class Error < StandardError; end

  module_function

  # 預設傳輸:回 [狀態碼, 內文字串]。測試注入假的。
  def http(method, url, headers, body)
    uri = URI(url)
    klass = { 'GET' => Net::HTTP::Get, 'POST' => Net::HTTP::Post, 'DELETE' => Net::HTTP::Delete }.fetch(method)
    req = klass.new(uri)
    headers.each { |k, v| req[k] = v }
    req.body = body if body
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) { |h| h.request(req) }
    [res.code.to_i, res.body.to_s]
  rescue StandardError => e
    raise Error, "連線失敗(#{method} #{uri.host}):#{e.class}"
  end

  def parse_number(value, what)
    s = value.to_s
    raise Error, "#{what} 不是正整數:#{s.inspect}" unless s.match?(/\A[1-9][0-9]*\z/)

    s.to_i
  end

  def json(status, body, what)
    raise Error, "#{what} 回應 HTTP #{status}" unless (200..299).cover?(status)

    parsed = JSON.parse(body)
    raise Error, "#{what} 回應不是 JSON 物件" unless parsed.is_a?(Hash)

    parsed
  rescue JSON::ParserError
    raise Error, "#{what} 回應不是 JSON"
  end

  def b64(value) = Base64.urlsafe_encode64(value).delete('=')

  def asc_jwt(key_pem:, key_id:, issuer_id:, now: Time.now)
    header = b64(JSON.generate(alg: 'ES256', kid: key_id, typ: 'JWT'))
    payload = b64(JSON.generate(iss: issuer_id, iat: now.to_i - 5, exp: now.to_i + 600, aud: 'appstoreconnect-v1'))
    input = "#{header}.#{payload}"
    key = OpenSSL::PKey.read(key_pem)
    der = key.dsa_sign_asn1(OpenSSL::Digest::SHA256.digest(input))
    raw = OpenSSL::ASN1.decode(der).value.map { |i| i.value.to_s(2).rjust(32, "\0")[-32, 32] }.join
    "#{input}.#{b64(raw)}"
  rescue OpenSSL::OpenSSLError => e
    raise Error, "App Store Connect 的 API key 讀不懂(#{e.class})"
  end

  # App Store Connect 這顆 App 所有 build 的最大號(沒有任何 build 是 0;不是數字就失敗)。
  def asc_max(bundle_id:, key_pem:, key_id:, issuer_id:, transport:)
    token = asc_jwt(key_pem: key_pem, key_id: key_id, issuer_id: issuer_id)
    headers = { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' }
    origin = 'https://api.appstoreconnect.apple.com'
    # filter[bundleId] 不是完全比對:查 com.raychiu.tripline 也會回 com.raychiu.tripline.beta,而且順序不固定。
    # 全部拿回來,只認 bundle id 完全相符的那一顆。
    apps = json(*transport.call('GET', "#{origin}/v1/apps?#{URI.encode_www_form('filter[bundleId]' => bundle_id, 'limit' => '200')}", headers, nil), 'App Store Connect(找 App)')
    app = apps['data']
    raise Error, 'App Store Connect(找 App)回應缺 data' unless app.is_a?(Array)
    raise Error, "App Store Connect 找不到 #{bundle_id}" if app.empty?

    exact = app.find { |a| a.dig('attributes', 'bundleId').to_s == bundle_id }
    unless exact
      got = app.map { |a| "#{a.dig('attributes', 'bundleId').to_s.inspect}(#{a['id']})" }.join('、')
      raise Error, "App Store Connect 找到的 App 是 #{got},不是 #{bundle_id}"
    end

    app_id = exact['id'].to_s
    raise Error, 'App Store Connect(找 App)沒有 id' if app_id.empty?

    max = 0
    oversized = []
    url = "#{origin}/v1/builds?#{URI.encode_www_form('filter[app]' => app_id, 'fields[builds]' => 'version,uploadedDate,processingState', 'limit' => '200')}"
    pages = 0
    while url
      pages += 1
      raise Error, "App Store Connect build 清單超過 #{MAX_PAGES} 頁" if pages > MAX_PAGES

      body = json(*transport.call('GET', url, headers, nil), 'App Store Connect(build 清單)')
      builds = body['data']
      raise Error, 'App Store Connect(build 清單)回應缺 data' unless builds.is_a?(Array)

      builds.each do |b|
        n = parse_number(b.dig('attributes', 'version'), 'App Store Connect build 號')
        # 超過 Android 上限的號碼不可能是兩邊共用的號碼。查證(run 50606309943):是 2026-07-13～17
        # 舊流程用 GitHub run id 當 iOS build 號的 build,留在舊版本 train;Apple 只在同一版本內比較 build 號，
        # 所以不計入，照常 +1。列在 log 裡，之後若出現新的超大號也看得到。
        if n > LIMIT
          oversized << "#{n}(上傳 #{b.dig('attributes', 'uploadedDate')})"
          next
        end
        max = n if n > max
      end
      url = body.dig('links', 'next')
    end
    warn "next-build-number: 不計入 App Store Connect 超過上限的舊 build 號 #{oversized.uniq.length} 個:#{oversized.uniq.join('；')}" unless oversized.empty?
    max
  end

  def play_token(account, transport)
    now = Time.now.to_i
    claims = { iss: account.fetch('client_email'), scope: 'https://www.googleapis.com/auth/androidpublisher',
               aud: account.fetch('token_uri'), iat: now, exp: now + 600 }
    input = "#{b64(JSON.generate(alg: 'RS256', typ: 'JWT'))}.#{b64(JSON.generate(claims))}"
    sig = OpenSSL::PKey::RSA.new(account.fetch('private_key')).sign(OpenSSL::Digest.new('SHA256'), input)
    form = URI.encode_www_form('grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion' => "#{input}.#{b64(sig)}")
    body = json(*transport.call('POST', account.fetch('token_uri'), { 'Content-Type' => 'application/x-www-form-urlencoded' }, form), 'Google 取得 token')
    token = body['access_token'].to_s
    raise Error, 'Google 取得 token 回應沒有 access_token' if token.empty?

    token
  rescue KeyError, OpenSSL::OpenSSLError
    raise Error, 'Play 服務帳戶 JSON 缺欄位或金鑰讀不懂'
  end

  # Play 這個 package 所有軌道的 versionCode 與已上傳 bundle 的最大 versionCode(都沒有是 0)。
  def play_max(package_name:, service_account:, transport:)
    begin
      account = JSON.parse(service_account)
    rescue JSON::ParserError
      raise Error, 'Play 服務帳戶不是 JSON'
    end
    raise Error, 'Play 服務帳戶不是 JSON 物件' unless account.is_a?(Hash)

    headers = { 'Authorization' => "Bearer #{play_token(account, transport)}", 'Accept' => 'application/json' }
    base = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/#{package_name}/edits"
    edit = json(*transport.call('POST', base, headers.merge('Content-Type' => 'application/json'), '{}'), 'Play 建立 edit')
    edit_id = edit['id'].to_s
    raise Error, 'Play 建立 edit 回應沒有 id' if edit_id.empty?

    begin
      max = 0
      tracks = json(*transport.call('GET', "#{base}/#{edit_id}/tracks", headers, nil), 'Play 軌道清單')
      list = tracks.fetch('tracks', [])
      raise Error, 'Play 軌道清單格式不對' unless list.is_a?(Array)

      list.each do |t|
        (t['releases'] || []).each do |r|
          (r['versionCodes'] || []).each do |code|
            n = parse_number(code, 'Play versionCode')
            max = n if n > max
          end
        end
      end
      bundles = json(*transport.call('GET', "#{base}/#{edit_id}/bundles", headers, nil), 'Play bundle 清單')
      blist = bundles.fetch('bundles', [])
      raise Error, 'Play bundle 清單格式不對' unless blist.is_a?(Array)

      bundles_max = blist.map { |b| parse_number(b['versionCode'], 'Play bundle versionCode') }.max || 0
      [max, bundles_max].max
    ensure
      # 沒有送出的 edit 本來就會自己過期;清掉只是客氣,失敗不影響結果(號碼已經查到或已經失敗)。
      transport.call('DELETE', "#{base}/#{edit_id}", headers, nil)
    end
  end

  def compute(start:, bundle_id:, package_name:, asc:, play_service_account:, transport: method(:http))
    raise Error, "起點必須是正整數:#{start.inspect}" unless start.is_a?(Integer) && start.positive?

    asc_max = asc_max(bundle_id: bundle_id, key_pem: asc.fetch(:key_pem), key_id: asc.fetch(:key_id), issuer_id: asc.fetch(:issuer_id), transport: transport)
    play_max = play_max(package_name: package_name, service_account: play_service_account, transport: transport)
    n = [asc_max, play_max, start - 1].max + 1
    sources = "App Store Connect 最大 #{asc_max}、Play 最大 #{play_max}、起點 #{start}"
    raise Error, "build 號 #{n} 超過上限 #{LIMIT}(Android versionCode;#{sources})" if n > LIMIT

    warn "next-build-number: #{sources} → #{n}"

    n
  end

  def validate(value)
    n = parse_number(value, 'build 號')
    raise Error, "build 號 #{n} 超過上限 #{LIMIT}(Android versionCode)" if n > LIMIT

    n
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    case ARGV.shift
    when 'validate'
      puts NextBuildNumber.validate(ARGV.fetch(0, ''))
    when 'compute'
      opts = {}
      until ARGV.empty?
        flag = ARGV.shift
        opts[flag] = ARGV.shift
      end
      env = lambda do |name|
        v = ENV[name].to_s
        raise NextBuildNumber::Error, "缺少環境變數 #{name}" if v.empty?

        v
      end
      puts NextBuildNumber.compute(
        start: NextBuildNumber.parse_number(opts['--start'], '--start'),
        bundle_id: opts.fetch('--bundle-id') { raise NextBuildNumber::Error, '缺少 --bundle-id' },
        package_name: opts.fetch('--package-name') { raise NextBuildNumber::Error, '缺少 --package-name' },
        asc: { key_pem: env.call('ASC_PRIVATE_KEY'), key_id: env.call('ASC_KEY_ID'), issuer_id: env.call('ASC_ISSUER_ID') },
        play_service_account: env.call('GOOGLE_PLAY_SERVICE_ACCOUNT_JSON')
      )
    else
      raise NextBuildNumber::Error, '用法:next-build-number.rb <compute|validate> ...'
    end
  rescue NextBuildNumber::Error => e
    warn "next-build-number: #{e.message}"
    exit 1
  end
end
