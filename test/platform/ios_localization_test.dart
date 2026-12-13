import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) => File(path).readAsStringSync();

  test('Info.plist 宣告 App 語言只有繁體中文', () {
    final plist = read('ios/Runner/Info.plist');

    final match = RegExp(
      r'<key>CFBundleLocalizations</key>\s*<array>([\s\S]*?)</array>',
    ).firstMatch(plist);
    expect(match, isNotNull, reason: 'Info.plist 缺 CFBundleLocalizations');

    final languages = RegExp(r'<string>([^<]*)</string>')
        .allMatches(match!.group(1)!)
        .map((m) => m.group(1))
        .toList();
    expect(languages, ['zh-Hant']);
  });

  test('Xcode 專案的開發語言是繁體中文', () {
    final project = read('ios/Runner.xcodeproj/project.pbxproj');

    expect(project, contains('developmentRegion = "zh-Hant";'));
    expect(project, isNot(contains('developmentRegion = en;')));

    final knownRegions = RegExp(
      r'knownRegions = \(([\s\S]*?)\);',
    ).firstMatch(project);
    expect(knownRegions, isNotNull);
    expect(knownRegions!.group(1), contains('"zh-Hant",'));
    expect(knownRegions.group(1), contains('Base,'));
  });
}
