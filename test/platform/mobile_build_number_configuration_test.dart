import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Beta 與正式 workflow 的 build 號都來自 build-number job 與 tool/next-build-number.rb',
    () {
      for (final file in ['mobile-beta.yml', 'mobile-production.yml']) {
        final workflow = File('.github/workflows/$file').readAsStringSync();

        // iOS 與 Android 各一處，只驗證 build-number job 的輸出，公式只在腳本裡。
        expect(
          'build_number="\$(ruby tool/next-build-number.rb validate "\$BUILD_NUMBER")"'
              .allMatches(workflow),
          hasLength(2),
          reason: file,
        );
        expect(workflow, contains('build-number:'), reason: file);
        expect(workflow, isNot(contains('RUN_ATTEMPT')), reason: file);
        expect(workflow, isNot(contains('GITHUB_RUN_NUMBER')), reason: file);
        expect(workflow, isNot(contains('--build-number="\$GITHUB_RUN_ID"')));
      }
      final beta = File('.github/workflows/mobile-beta.yml').readAsStringSync();
      final production = File(
        '.github/workflows/mobile-production.yml',
      ).readAsStringSync();
      expect(beta, contains('compute --start 1 '));
      expect(production, contains('compute --start 80000 '));
      final script = File('tool/next-build-number.rb').readAsStringSync();
      expect(script, contains('2_100_000_000'));
      expect(File('tool/check-build-number.sh').existsSync(), isFalse);
    },
  );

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
