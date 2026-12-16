import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) => File(path).readAsStringSync();

  test('iOS 從 ignored xcconfig 注入獨立 Google Maps key', () {
    final appDelegate = read('ios/Runner/AppDelegate.swift');
    final infoPlist = read('ios/Runner/Info.plist');
    final configs = [
      for (final mode in ['Debug', 'Release', 'Profile'])
        for (final flavor in ['production', 'beta'])
          read('ios/Flutter/$mode-$flavor.xcconfig'),
    ];
    final example = read('ios/Flutter/Secrets.xcconfig.example');

    expect(appDelegate, contains('import GoogleMaps'));
    expect(appDelegate, contains('GMSServices.provideAPIKey'));
    expect(appDelegate, contains('GMSApiKey'));
    expect(infoPlist, contains(r'$(GOOGLE_MAPS_IOS_API_KEY)'));
    for (final config in configs) {
      expect(config, contains('Secrets.xcconfig'));
    }
    expect(example, contains('GOOGLE_MAPS_IOS_API_KEY='));
  });

  test('iOS deployment target 符合 Google Navigation 外掛最低版本', () {
    final podfile = read('ios/Podfile');
    final project = read('ios/Runner.xcodeproj/project.pbxproj');

    expect(podfile, contains("platform :ios, '16.0'"));
    expect(project, isNot(contains('IPHONEOS_DEPLOYMENT_TARGET = 14.0;')));
    expect(
      'IPHONEOS_DEPLOYMENT_TARGET = 16.0;'.allMatches(project).length,
      greaterThanOrEqualTo(3),
    );
  });

  test('iOS 定位權限包含 Apple 要求的完整用途說明', () {
    final infoPlist = read('ios/Runner/Info.plist');

    expect(infoPlist, contains('NSLocationWhenInUseUsageDescription'));
    expect(infoPlist, contains('NSLocationAlwaysAndWhenInUseUsageDescription'));
    expect(infoPlist, contains('不會在背景持續追蹤'));
  });

  test('iOS 透過 EventChannel 提供 Reduce Transparency current value 與變更事件', () {
    final appDelegate = read('ios/Runner/AppDelegate.swift');

    expect(appDelegate, contains('tripline/accessibility/reduce-transparency'));
    expect(appDelegate, contains('FlutterEventChannel'));
    expect(
      appDelegate,
      contains('UIAccessibility.isReduceTransparencyEnabled'),
    );
    expect(
      appDelegate,
      contains('UIAccessibility.reduceTransparencyStatusDidChangeNotification'),
    );
    expect(appDelegate, contains('NotificationCenter.default.addObserver'));
    expect(appDelegate, contains('guard\n      let registrar ='));
    expect(appDelegate, contains('else { return }'));
    expect(appDelegate, contains('ReduceTransparencyPlugin.register'));
  });

  test('Android manifest placeholder 從 ignored properties 或環境變數注入', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    final gradle = read('android/app/build.gradle.kts');
    final example = read('android/maps.properties.example');

    expect(manifest, contains('com.google.android.geo.API_KEY'));
    expect(manifest, contains(r'${googleMapsApiKey}'));
    expect(gradle, contains('GOOGLE_MAPS_ANDROID_API_KEY'));
    expect(gradle, contains('maps.properties'));
    expect(example.trim(), 'GOOGLE_MAPS_ANDROID_API_KEY=');
  });

  test('Android release 不得使用 debug signing key', () {
    final gradle = read('android/app/build.gradle.kts');
    final example = read('android/key.properties.example');
    final gitignore = read('.gitignore');

    expect(gradle, contains('ANDROID_KEYSTORE_PATH'));
    expect(gradle, contains('ANDROID_KEY_ALIAS'));
    expect(gradle, isNot(contains('signingConfigs.getByName("debug")')));
    expect(example, contains('storeFile='));
    expect(gitignore, contains('android/key.properties'));
    expect(gitignore, contains('android/upload-keystore.jks'));
  });

  test('Beta 與正式 workflow 使用 iOS/Android scoped secrets，不再使用泛用 key', () {
    final infoPlist = read('ios/Runner/Info.plist');

    for (final file in ['mobile-beta.yml', 'mobile-production.yml']) {
      final workflow = read('.github/workflows/$file');
      expect(workflow, contains('GOOGLE_MAPS_IOS_API_KEY'), reason: file);
      expect(workflow, contains('secrets.GOOGLE_MAPS_ANDROID_API_KEY'));
      expect(workflow, isNot(contains('secrets.MAPS_API_KEY')));
      expect(workflow, contains('GOOGLE_MAPS_IOS_API_KEY=%s'));
      expect(workflow, isNot(contains('uses-non-exempt-encryption')));
    }
    expect(infoPlist, contains('ITSAppUsesNonExemptEncryption'));
  });

  test('商店上傳只經 Beta（merge 自動）或正式（手動、審核人）兩條路', () {
    final beta = read('.github/workflows/mobile-beta.yml');
    final production = read('.github/workflows/mobile-production.yml');

    // 正式版只能手動、且走 mobile-release 審核；舊的自動發版 workflow 不得復活。
    expect(File('.github/workflows/auto-release.yml').existsSync(), isFalse);
    expect(production, contains('environment: mobile-release'));
    expect(production, isNot(contains('push:')));
    expect(beta, contains('environment: mobile-beta'));
    expect(beta, isNot(contains('workflow_dispatch')));
    for (final workflow in [beta, production]) {
      expect(workflow, contains(r"github.ref == 'refs/heads/master'"));
    }
    // 結構規則（不容錯、鎖 commit、機密位置…）由 tool/check-*-workflow.sh 守門。
  });

  test('workflow 上傳 Android internal testing 且沒有 production 權限', () {
    for (final file in ['mobile-beta.yml', 'mobile-production.yml']) {
      final workflow = read('.github/workflows/$file');

      expect(workflow, contains('secrets.ANDROID_KEYSTORE_BASE64'));
      expect(workflow, contains('secrets.ANDROID_KEYSTORE_PASSWORD'));
      expect(workflow, contains('secrets.ANDROID_KEY_ALIAS'));
      expect(workflow, contains('secrets.ANDROID_KEY_PASSWORD'));
      expect(workflow, contains('secrets.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON'));
      expect(workflow, contains('flutter build appbundle'));
      expect(
        workflow,
        contains(
          'r0adkll/upload-google-play@'
          'e738b9dd8f2476ea806d921b64aacd24f34515a5',
        ),
      );
      expect(workflow, contains('tracks: internal'));
      expect(workflow, contains('status: completed'));
      expect(workflow, isNot(contains('track: production')));
      expect(workflow, isNot(contains('tracks: production')));
    }
  });
}
