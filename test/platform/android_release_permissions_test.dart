import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../workflows/posix_test_support.dart';

void main() {
  const unwantedPermissions = [
    'android.permission.ACCESS_BACKGROUND_LOCATION',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_LOCATION',
    'android.permission.WRITE_EXTERNAL_STORAGE',
    'android.permission.RECEIVE_BOOT_COMPLETED',
  ];

  String mergedManifest(Iterable<String> permissions) => [
    '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
        'package="com.raychiu.tripline">',
    for (final permission in permissions)
      '  <uses-permission android:name="$permission"/>',
    '  <application/>',
    '</manifest>',
  ].join('\n');

  ProcessResult check(String manifest) {
    final dir = Directory.systemTemp.createTempSync('tripline-manifest-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/AndroidManifest.xml')
      ..writeAsStringSync(manifest);
    return Process.runSync(testBashExecutable, [
      'tool/check_android_release_permissions.sh',
      bashPath(file.path),
    ]);
  }

  const appPermissions = [
    'android.permission.USE_BIOMETRIC',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.INTERNET',
  ];

  group('release manifest 權限檢查', () {
    test('只有 App 需要的權限時通過', () {
      final result = check(mergedManifest(appPermissions));

      expect(result.exitCode, 0, reason: '${result.stderr}');
    });

    for (final permission in [
      ...unwantedPermissions,
      'com.google.android.gms.permission.AD_ID',
    ]) {
      test('含 $permission 時失敗並指出權限', () {
        final result = check(mergedManifest([...appPermissions, permission]));

        expect(result.exitCode, isNot(0));
        expect('${result.stderr}', contains(permission));
      });
    }

    test('以 uses-permission-sdk-23 帶入也會被擋', () {
      final manifest = mergedManifest(appPermissions).replaceFirst(
        '  <application/>',
        '  <uses-permission-sdk-23 android:name='
            '"android.permission.WRITE_EXTERNAL_STORAGE"/>\n  <application/>',
      );

      expect(check(manifest).exitCode, isNot(0));
    });

    test('地圖「目前位置」需要的前景定位權限不見時失敗', () {
      final result = check(
        mergedManifest(
          appPermissions.where(
            (p) => p != 'android.permission.ACCESS_FINE_LOCATION',
          ),
        ),
      );

      expect(result.exitCode, isNot(0));
      expect('${result.stderr}', contains('ACCESS_FINE_LOCATION'));
    });
  });

  group('App manifest 移除導航 SDK 帶入的權限', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    test('宣告 tools 命名空間', () {
      expect(
        manifest,
        contains('xmlns:tools="http://schemas.android.com/tools"'),
      );
    });

    for (final permission in unwantedPermissions) {
      test('以 tools:node="remove" 移除 $permission', () {
        expect(
          RegExp(
            '<uses-permission\\s+android:name="${RegExp.escape(permission)}"'
            '\\s+tools:node="remove"\\s*/>',
          ).hasMatch(manifest),
          isTrue,
        );
      });
    }

    test('保留地圖需要的前景定位權限', () {
      for (final permission in [
        'android.permission.ACCESS_COARSE_LOCATION',
        'android.permission.ACCESS_FINE_LOCATION',
      ]) {
        expect(
          manifest,
          contains('<uses-permission android:name="$permission"/>'),
        );
      }
    });
  });

  group('Google Play 發版流程', () {
    for (final file in ['mobile-beta.yml', 'mobile-production.yml']) {
      final workflow = File('.github/workflows/$file').readAsStringSync();

      test('$file 上傳前用 bundletool 讀 release AAB 的 manifest 並檢查權限', () {
        final build = workflow.indexOf('flutter build appbundle');
        final dump = workflow.indexOf('dump manifest');
        final checkStep = workflow.indexOf(
          'tool/check_android_release_permissions.sh',
        );
        final upload = workflow.indexOf('upload-google-play@');

        expect(build, greaterThan(0));
        expect(dump, greaterThan(build));
        expect(checkStep, greaterThan(dump));
        expect(upload, greaterThan(checkStep));
        expect(workflow, contains('build/app/outputs/bundle/'));
      });

      test('$file 的 bundletool 下載後驗證 SHA-256', () {
        expect(workflow, contains('BUNDLETOOL_SHA256'));
        expect(workflow, contains('sha256sum --check'));
      });
    }
  });
}
