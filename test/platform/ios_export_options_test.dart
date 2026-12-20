import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iOS 匯出用手動簽章（2026-12-20 由雲端簽章改回，ADR-0021）：
/// 非 Admin 的 App Store Connect API key 沒有雲端簽章權限，所以 CI 匯入
/// Distribution 憑證（p12）並下載既有描述檔，ExportOptions 以名稱指定描述檔。
/// 正式與 Beta 共用這份，bundle id 由 archive 決定。
void main() {
  final plist = File('ios/ExportOptions.plist').readAsStringSync();

  String valueOf(String key) => RegExp(
    '<key>$key</key>\\s*<string>([^<]*)</string>',
  ).firstMatch(plist)!.group(1)!;

  test('手動簽章、Apple Distribution 憑證、App Store Connect', () {
    expect(valueOf('signingStyle'), 'manual');
    expect(valueOf('signingCertificate'), 'Apple Distribution');
    expect(valueOf('method'), 'app-store-connect');
    expect(valueOf('teamID'), '8Z6WVFJ574');
  });

  test('正式與 Beta 各自對應自己的 App Store 描述檔', () {
    final profiles = RegExp(
      r'<key>provisioningProfiles</key>\s*<dict>(.*?)</dict>',
      dotAll: true,
    ).firstMatch(plist)!.group(1)!;
    final map = {
      for (final m in RegExp(
        r'<key>([^<]+)</key>\s*<string>([^<]+)</string>',
      ).allMatches(profiles))
        m.group(1)!: m.group(2)!,
    };
    expect(map, {
      'com.raychiu.tripline': 'Tripline App Store CI',
      'com.raychiu.tripline.beta': 'Tripline Beta App Store CI',
    });
  });
}
