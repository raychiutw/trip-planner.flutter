#!/usr/bin/env ruby
# frozen_string_literal: true

# 下載並安裝一個既有的 App Store 描述檔，給 iOS 手動簽章匯出用(ADR-0021,2026-12-20 由雲端簽章改回)。
# 只需要 App Store Connect API key 的讀取權限：不建立、不修改描述檔。
#
# 只接受 名稱完全相同、類型 IOS_APP_STORE、狀態 ACTIVE、bundle id 相同、內容的 application-identifier
# 也是這個 bundle id 的描述檔;多個時取到期最晚的。找不到就失敗並說明要在 Apple Developer 建立哪一個。
# 名稱要與 ios/ExportOptions.plist 的 provisioningProfiles 一致。
#
# 用法(環境變數 ASC_KEY_ID、ASC_ISSUER_ID、ASC_PRIVATE_KEY):
#   ruby tool/download-profile.rb --bundle-id com.raychiu.tripline --name "Tripline App Store CI"
require 'base64'
require 'fileutils'
require 'json'
require 'uri'
require_relative 'next-build-number'

module DownloadProfile
  class Error < StandardError; end
  ORIGIN = 'https://api.appstoreconnect.apple.com'
  UUID = /\A[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\z/
  # Xcode 16 起讀前者，舊版讀後者;兩處都放。
  DIRS = [File.join(Dir.home, 'Library/Developer/Xcode/UserData/Provisioning Profiles'),
          File.join(Dir.home, 'Library/MobileDevice/Provisioning Profiles')].freeze

  module_function

  def fetch(bundle_id:, name:, asc:, transport:)
    token = NextBuildNumber.asc_jwt(**asc)
    headers = { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' }
    query = URI.encode_www_form('filter[name]' => name, 'filter[profileType]' => 'IOS_APP_STORE', 'include' => 'bundleId',
                                'fields[bundleIds]' => 'identifier', 'limit' => '200')
    body = NextBuildNumber.json(*transport.call('GET', "#{ORIGIN}/v1/profiles?#{query}", headers, nil), 'App Store Connect(描述檔)')
    data = body['data']
    raise Error, 'App Store Connect(描述檔)回應缺 data' unless data.is_a?(Array)

    bundles = Array(body['included']).select { |i| i['type'] == 'bundleIds' }.to_h { |i| [i['id'], i.dig('attributes', 'identifier')] }
    candidates = data.select do |p|
      a = p['attributes'] || {}
      ref = p.dig('relationships', 'bundleId', 'data', 'id')
      a['name'] == name && a['profileType'] == 'IOS_APP_STORE' && a['profileState'] == 'ACTIVE' && bundles[ref] == bundle_id
    end
    if candidates.empty?
      raise Error, "找不到有效的 App Store 描述檔「#{name}」(#{bundle_id})。請在 Apple Developer › Profiles 建立:" \
                   "類型 App Store Connect、App ID #{bundle_id}、選 Apple Distribution 憑證、名稱「#{name}」"
    end

    chosen = candidates.max_by { |p| p.dig('attributes', 'expirationDate').to_s }
    a = chosen['attributes']
    uuid = a['uuid'].to_s
    raise Error, "描述檔的 uuid 格式不對:#{uuid.inspect}" unless uuid.match?(UUID)

    content = begin
      Base64.strict_decode64(a['profileContent'].to_s)
    rescue ArgumentError
      raise Error, '描述檔內容不是 base64'
    end
    raise Error, "描述檔內容的 application-identifier 不是 #{bundle_id}" unless content.include?(".#{bundle_id}<")

    { uuid: uuid, name: a['name'], expires: a['expirationDate'], content: content }
  rescue NextBuildNumber::Error => e
    raise Error, e.message
  end

  def install(bundle_id:, name:, asc:, dirs: DIRS, transport: NextBuildNumber.method(:http))
    profile = fetch(bundle_id: bundle_id, name: name, asc: asc, transport: transport)
    dirs.each do |dir|
      FileUtils.mkdir_p(dir)
      File.binwrite(File.join(dir, "#{profile[:uuid]}.mobileprovision"), profile[:content])
    end
    profile.reject { |k, _| k == :content }
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    opts = {}
    opts[ARGV.shift] = ARGV.shift until ARGV.empty?
    env = lambda do |n|
      v = ENV[n].to_s
      raise DownloadProfile::Error, "缺少環境變數 #{n}" if v.empty?

      v
    end
    info = DownloadProfile.install(
      bundle_id: opts.fetch('--bundle-id') { raise DownloadProfile::Error, '缺少 --bundle-id' },
      name: opts.fetch('--name') { raise DownloadProfile::Error, '缺少 --name' },
      asc: { key_pem: env.call('ASC_PRIVATE_KEY'), key_id: env.call('ASC_KEY_ID'), issuer_id: env.call('ASC_ISSUER_ID') }
    )
    puts "已安裝描述檔「#{info[:name]}」(#{info[:uuid]},到期 #{info[:expires]})"
  rescue DownloadProfile::Error => e
    warn "::error::download-profile: #{e.message}"
    exit 1
  end
end
