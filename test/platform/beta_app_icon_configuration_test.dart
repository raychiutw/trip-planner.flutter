import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Beta App 的圖示：和正式圖示只差左上角的 BETA 緞帶（照 purrdr ADR-0035）。
/// 圖檔由 tool/make-beta-icon.swift 從正式圖示產生，兩個平台都要有。
void main() {
  String read(String path) => File(path).readAsStringSync();

  /// PNG 的寬高在 IHDR：第 16–23 個位元組。
  (int, int) pngSize(String path) {
    final b = File(path).readAsBytesSync();
    int u32(int o) =>
        (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
    return (u32(16), u32(20));
  }

  /// PNG 色彩型態（IHDR 第 25 個位元組）：2 = RGB、6 = RGBA。App Store 的 1024 圖示不能有 alpha。
  int pngColorType(String path) => File(path).readAsBytesSync()[25];

  bool sameBytes(String a, String b) {
    final x = File(a).readAsBytesSync(), y = File(b).readAsBytesSync();
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  test('iOS：beta 的 build configuration 用 AppIconBeta，正式版用 AppIcon', () {
    final project = read('ios/Runner.xcodeproj/project.pbxproj');
    final configs =
        RegExp(
              r'/\* ([\w-]+) \*/ = \{\s*isa = XCBuildConfiguration;(.*?)\n\t\t\};',
              dotAll: true,
            )
            .allMatches(project)
            .where(
              (m) => m.group(2)!.contains('ASSETCATALOG_COMPILER_APPICON_NAME'),
            );

    final icons = {
      for (final m in configs)
        m.group(1)!: RegExp(
          r'ASSETCATALOG_COMPILER_APPICON_NAME = (\w+);',
        ).firstMatch(m.group(2)!)!.group(1),
    };
    expect(icons.keys.toSet(), {
      for (final mode in ['Debug', 'Release', 'Profile'])
        for (final flavor in ['production', 'beta']) '$mode-$flavor',
    });
    icons.forEach((config, icon) {
      expect(
        icon,
        config.endsWith('-beta') ? 'AppIconBeta' : 'AppIcon',
        reason: config,
      );
    });
  });

  test('iOS：AppIconBeta 和 AppIcon 同樣三個外觀、同尺寸、但圖不同', () {
    const official = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    const beta = 'ios/Runner/Assets.xcassets/AppIconBeta.appiconset';
    expect(read('$beta/Contents.json'), read('$official/Contents.json'));
    for (final name in [
      'Icon-App-1024x1024@1x.png',
      'Icon-App-1024x1024-dark@1x.png',
      'Icon-App-1024x1024-tinted@1x.png',
    ]) {
      expect(pngSize('$beta/$name'), pngSize('$official/$name'), reason: name);
      expect(
        pngColorType('$beta/$name'),
        pngColorType('$official/$name'),
        reason: '$name 的 alpha 通道與正式圖示不同',
      );
      expect(
        sameBytes('$beta/$name', '$official/$name'),
        isFalse,
        reason: '$name 沒有加緞帶',
      );
    }
  });

  test('Android：beta flavor 每個密度都有自己的 launcher 圖，尺寸與 main 相同、圖不同', () {
    final mainRes = Directory('android/app/src/main/res');
    final densities =
        mainRes
            .listSync()
            .whereType<Directory>()
            .map((d) => d.path.split('/').last)
            .where((n) => n.startsWith('mipmap-') && n != 'mipmap-anydpi-v26')
            .toList()
          ..sort();
    expect(densities, hasLength(5));
    for (final density in densities) {
      for (final file in [
        'ic_launcher.png',
        'ic_launcher_foreground.png',
        'ic_launcher_monochrome.png',
      ]) {
        final main = 'android/app/src/main/res/$density/$file';
        final beta = 'android/app/src/beta/res/$density/$file';
        expect(File(beta).existsSync(), isTrue, reason: beta);
        expect(pngSize(beta), pngSize(main), reason: beta);
        expect(
          pngColorType(beta),
          pngColorType(main),
          reason: '$beta 的 alpha 通道與 main 不同',
        );
        expect(sameBytes(beta, main), isFalse, reason: '$beta 沒有加緞帶');
      }
    }
  });

  test('Android：正式版沒有覆寫 launcher 圖', () {
    expect(Directory('android/app/src/production/res').existsSync(), isFalse);
  });
}
