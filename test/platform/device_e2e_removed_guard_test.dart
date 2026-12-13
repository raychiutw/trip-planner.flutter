import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Test Lab、Patrol 與整合測試的檔案都已移除', () {
    const removed = [
      'patrol_test',
      'integration_test',
      'ios/RunnerUITests',
      'ios/Flutter/TestLabSigning.xcconfig',
      'ios/Flutter/RunnerUITests-Debug.xcconfig',
      'ios/Flutter/RunnerUITests-Profile.xcconfig',
      'ios/Flutter/RunnerUITests-Release.xcconfig',
      'android/app/src/androidTest',
      'android/app/src/standardIntegrationAndroidTest',
      '.github/workflows/mobile-e2e.yml',
      'docs/mobile-e2e.md',
      'tool/sanitize_test_lab_evidence.sh',
    ];
    final remaining = removed
        .where(
          (p) => FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound,
        )
        .toList();
    expect(remaining, isEmpty);
  });

  test('pubspec 不再依賴 patrol 與 integration_test', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(matches(RegExp(r'^\s*patrol\s*:', multiLine: true))));
    expect(
      pubspec,
      isNot(matches(RegExp(r'^\s*integration_test\s*:', multiLine: true))),
    );
  });

  test('程式、原生專案與 CI 設定不再提到 Patrol、Test Lab 或 UI 測試 target', () {
    final pattern = RegExp(
      r'patrol|(?<![a-z])test ?lab|RunnerUITests|integration_test|mobile-e2e|PatrolJUnitRunner|standardIntegrationTest',
      caseSensitive: false,
    );
    final hits = <String>[];
    for (final root in ['lib', 'ios', 'android', '.github', 'tool']) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (RegExp(
          r'/(build|Pods|\.gradle|\.dart_tool|\.symlinks)/',
        ).hasMatch(f.path)) {
          continue;
        }
        if (f.path.endsWith('device_e2e_removed_guard_test.dart') ||
            f.path.endsWith('Podfile.lock')) {
          continue;
        }
        String text;
        try {
          text = f.readAsStringSync();
        } on FileSystemException {
          continue;
        }
        if (pattern.hasMatch(text)) hits.add(f.path);
      }
    }
    for (final file in [
      'ios/Podfile',
      '.gitignore',
      'README.md',
      'CONTRIBUTING.md',
      'CLAUDE.md',
      'AGENTS.md',
      'CODING_STANDARDS.md',
      'DESIGN.md',
    ]) {
      if (File(file).existsSync() &&
          pattern.hasMatch(File(file).readAsStringSync())) {
        hits.add(file);
      }
    }
    expect(hits, isEmpty);
  });

  test('測試不再引用 Patrol、integration_test 或已刪除的裝置測試目錄', () {
    final pattern = RegExp(
      r'package:patrol|package:integration_test|integration_test/|patrol_test/|mobile-e2e',
    );
    final hits = [
      for (final f in Directory(
        'test',
      ).listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            !f.path.endsWith('device_e2e_removed_guard_test.dart') &&
            pattern.hasMatch(f.readAsStringSync()))
          f.path,
    ];
    expect(hits, isEmpty);
  });
}
