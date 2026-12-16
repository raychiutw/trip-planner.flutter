import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Beta 與正式 workflow 的 build 號都來自 tool/check-build-number.sh', () {
    for (final file in ['mobile-beta.yml', 'mobile-production.yml']) {
      final workflow = File('.github/workflows/$file').readAsStringSync();

      // iOS 與 Android 各一處，公式只在腳本裡（Beta = run number、正式 = 80,000 + run number）。
      final environment = file == 'mobile-beta.yml' ? 'beta' : 'production';
      expect(
        'build_number="\$(sh tool/check-build-number.sh $environment)"'
            .allMatches(workflow),
        hasLength(2),
        reason: file,
      );
      expect(workflow, isNot(contains('RUN_ATTEMPT')), reason: file);
      expect(workflow, isNot(contains('--build-number="\$GITHUB_RUN_ID"')));
    }
    final script = File('tool/check-build-number.sh').readAsStringSync();
    expect(script, contains('offset=80000'));
    expect(script, contains('2100000000'));
  });

  test('共用較小 build number 前已離開舊 TestFlight train且版本一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)\+',
      multiLine: true,
    ).firstMatch(pubspec)?.group(1);
    final releaseVersion = File('VERSION').readAsStringSync().trim();
    final changelog = File('CHANGELOG.md').readAsStringSync();

    expect(version, isNot('0.9.0'));
    expect(version, releaseVersion);
    expect(changelog, contains('## [$releaseVersion] - '));
  });
}
