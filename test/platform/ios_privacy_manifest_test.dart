import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const manifestPath = 'ios/Runner/PrivacyInfo.xcprivacy';

  String read(String path) => File(path).readAsStringSync();

  String valueAfterKey(String plist, String key) {
    final match = RegExp(
      '<key>${RegExp.escape(key)}</key>\\s*(<[^>]+/>|<(\\w+)>[\\s\\S]*?</\\2>)',
    ).firstMatch(plist);
    expect(match, isNotNull, reason: '$manifestPath 缺 $key');
    return match!.group(1)!;
  }

  test('Runner 有 PrivacyInfo.xcprivacy，格式為 XML plist', () {
    final plist = read(manifestPath);

    expect(plist, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    expect(plist, contains('<!DOCTYPE plist PUBLIC'));
    expect(plist, contains('<plist version="1.0">'));
    expect(plist.trimRight(), endsWith('</plist>'));
    expect(
      '<dict>'.allMatches(plist).length,
      '</dict>'.allMatches(plist).length,
    );
    expect(
      '<array>'.allMatches(plist).length,
      '</array>'.allMatches(plist).length,
    );
  });

  test('申報不追蹤、沒有追蹤網域', () {
    final plist = read(manifestPath);

    expect(valueAfterKey(plist, 'NSPrivacyTracking'), '<false/>');
    expect(
      valueAfterKey(plist, 'NSPrivacyTrackingDomains'),
      matches(RegExp(r'^(<array/>|<array>\s*</array>)$')),
    );
  });

  test('申報打包的 SQLite 用到的檔案時間戳 API（C617.1）', () {
    final plist = read(manifestPath);
    final apiTypes = valueAfterKey(plist, 'NSPrivacyAccessedAPITypes');

    expect(
      RegExp(
        r'<key>NSPrivacyAccessedAPIType</key>\s*'
        r'<string>NSPrivacyAccessedAPICategoryFileTimestamp</string>\s*'
        r'<key>NSPrivacyAccessedAPITypeReasons</key>\s*'
        r'<array>\s*<string>C617\.1</string>\s*</array>',
      ).hasMatch(apiTypes),
      isTrue,
    );
  });

  test('加進 Runner target 的 Copy Bundle Resources', () {
    final project = read('ios/Runner.xcodeproj/project.pbxproj');

    final fileRef = RegExp(
      r'(\w{24}) /\* PrivacyInfo\.xcprivacy \*/ = \{isa = PBXFileReference;'
      r'[^}]*path = PrivacyInfo\.xcprivacy;',
    ).firstMatch(project);
    expect(fileRef, isNotNull);

    final buildFile = RegExp(
      r'(\w{24}) /\* PrivacyInfo\.xcprivacy in Resources \*/ = '
      '\\{isa = PBXBuildFile; fileRef = ${fileRef!.group(1)} ',
    ).firstMatch(project);
    expect(buildFile, isNotNull);

    final runnerGroup = RegExp(
      r'97C146F01CF9000F007C117D /\* Runner \*/ = \{[\s\S]*?children = \(([\s\S]*?)\);',
    ).firstMatch(project)!;
    expect(runnerGroup.group(1), contains(fileRef.group(1)));

    final runnerResources = RegExp(
      r'97C146EC1CF9000F007C117D /\* Resources \*/ = \{[\s\S]*?files = \(([\s\S]*?)\);',
    ).firstMatch(project)!;
    expect(runnerResources.group(1), contains(buildFile!.group(1)));
  });
}
