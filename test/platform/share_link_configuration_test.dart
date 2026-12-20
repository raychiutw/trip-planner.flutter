import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 旅伴收到的分享連結是 `https://<主站>/s/<token>`；要讓已安裝 App 的人直接
/// 在 App 內開（#454），iOS 與 Android 都要宣告主站網域的 /s/ 路徑。
/// 主站網域要與 `kTriplineWebOrigin` 的預設值一致（API origin 已與網頁分開）。
void main() {
  const host = 'trip-planner-dby.pages.dev';

  for (final file in [
    'ios/Runner/Release.entitlements',
    'ios/Runner/DebugProfile.entitlements',
  ]) {
    test('$file 宣告主站網域的 applinks', () {
      expect(
        File(file).readAsStringSync(),
        contains('<string>applinks:$host</string>'),
      );
    });
  }

  String mainActivity(String path) {
    final manifest = File(path).readAsStringSync();
    return RegExp(
      r'<activity\s+android:name="\.MainActivity".*?</activity>',
      dotAll: true,
    ).firstMatch(manifest)!.group(0)!;
  }

  test(
    '正式版 flavor 的 MainActivity 有 /s/ 的 App Link intent-filter（autoVerify）',
    () {
      final activity = mainActivity(
        'android/app/src/production/AndroidManifest.xml',
      );

      expect(activity, contains('android:autoVerify="true"'));
      expect(activity, contains('android:scheme="https"'));
      expect(activity, contains(r'android:host="${shareLinkHost}"'));
      expect(activity, contains('android:pathPrefix="/s/"'));
    },
  );

  test('Tripline Beta 不認 /s/ 分享連結：共用的 main manifest 與 beta 原始碼集都沒有宣告', () {
    // assetlinks.json 不分路徑，Beta 一旦宣告 /s/ 就會跟正式 App 一起通過驗證，
    // 兩顆都裝時 Android 會跳選擇器（iOS 由 AASA 的 paths 擋掉，Android 只能靠 manifest）。
    expect(
      mainActivity('android/app/src/main/AndroidManifest.xml'),
      isNot(contains('pathPrefix="/s/"')),
    );
    final beta = File('android/app/src/beta/AndroidManifest.xml');
    if (beta.existsSync()) {
      expect(beta.readAsStringSync(), isNot(contains('/s/')));
    }
  });

  test('gradle 的 shareLinkHost 預設為主站網域', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('manifestPlaceholders["shareLinkHost"]'));
    expect(gradle, contains('?: "$host"'));
  });

  test('Dart 端網頁 origin 預設與分享連結網域一致', () {
    expect(
      File('lib/api/api_client.dart').readAsStringSync(),
      contains("'TRIPLINE_WEB_ORIGIN',\n  defaultValue: 'https://$host'"),
    );
  });
}
