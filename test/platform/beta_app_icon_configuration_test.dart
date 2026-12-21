import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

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

  group('產物幾何（trip-planner#1875）：緞帶對齊 purrdr、圖形不被壓到', () {
    // 緞帶量測的基準：圖示「可見方形」的邊長。iOS／舊版 launcher 圖整張可見；
    // adaptive 圖 108dp 畫布只露出中間 72dp。
    const iosDir = 'ios/Runner/Assets.xcassets/AppIconBeta.appiconset';
    const betaRes = 'android/app/src/beta/res';

    final cases = <_IconCase>[
      for (final f in [
        'Icon-App-1024x1024@1x.png',
        'Icon-App-1024x1024-dark@1x.png',
        'Icon-App-1024x1024-tinted@1x.png',
      ])
        _IconCase('$iosDir/$f', adaptive: false),
      for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) ...[
        _IconCase('$betaRes/mipmap-$d/ic_launcher.png', adaptive: false),
        _IconCase(
          '$betaRes/mipmap-$d/ic_launcher_foreground.png',
          adaptive: true,
        ),
        _IconCase(
          '$betaRes/mipmap-$d/ic_launcher_monochrome.png',
          adaptive: true,
        ),
      ],
    ];

    for (final c in cases) {
      test(c.path, () async {
        final img = await _Img.load(c.path);
        final g = img.ribbon(adaptive: c.adaptive);
        // 小尺寸密度的邊緣有 1–2px 的抗鋸齒，容許度依像素換算。
        final tol = 0.008 + 2 / g.visible;

        // 緞帶中線離（可見）角落沿對角線的距離：方形對齊 purrdr 的 0.29；
        // adaptive 為了讓 BETA 字留在 66dp 安全區內，略收進到 0.34。
        expect(
          g.midFromCorner,
          closeTo(c.adaptive ? 0.34 : 0.29, tol),
          reason: '緞帶中線位置（以可見邊長為單位）',
        );
        expect(g.thickness, closeTo(0.121, tol), reason: '緞帶寬度');
        expect(g.textHeight, closeTo(0.082, tol + 0.004), reason: 'BETA 字高');

        // 緞帶內緣往內 20px（1024 畫布）的帶狀區域內只有底色。
        final gapPx = 20 / 1024 * g.visible - 1.5;
        if (gapPx > 0) {
          expect(
            img.nonBackgroundIn(g.innerSum, g.innerSum + gapPx * math.sqrt2),
            0,
            reason: '緞帶內緣與圖形之間不足 20px（以 1024 畫布計）',
          );
        }

        // 圖形沒有被縮到消失：緞帶以外的右下半部仍有足夠的非底色像素。
        expect(
          img.nonBackgroundIn(img.w.toDouble(), 2.0 * img.w),
          greaterThan(img.w * img.w * 0.02),
          reason: '圖釘不見了',
        );

        if (c.adaptive) {
          // BETA 字全部落在 66dp 圓形安全區內（圓心＝畫布中心，直徑 66／108 畫布）。
          expect(
            g.textMaxRadius,
            lessThanOrEqualTo(img.w * 33 / 108),
            reason: 'BETA 字超出 adaptive 安全區',
          );
        }
      });
    }

    test('正式版圖示一個位元組都沒變（雜湊比對）', () {
      final files = [
        for (final f in Directory(
          'ios/Runner/Assets.xcassets/AppIcon.appiconset',
        ).listSync().whereType<File>().where((f) => f.path.endsWith('.png')))
          f.path,
        for (final f
            in Directory('android/app/src/main/res')
                .listSync(recursive: true)
                .whereType<File>()
                .where(
                  (f) => f.path.contains('mipmap-') && f.path.endsWith('.png'),
                ))
          f.path,
      ]..sort();
      var hash = 0xcbf29ce484222325;
      for (final f in files) {
        for (final b in File(f).readAsBytesSync()) {
          hash = ((hash ^ b) * 0x100000001b3) & 0x7fffffffffffffff;
        }
      }
      expect(files, hasLength(18));
      expect(hash, _officialIconsHash, reason: '正式版圖示被改動了');
    });
  });
}

/// 正式版圖示（iOS 3 張＋Android 15 張）的 FNV-1a 雜湊；正式圖示有意更換時才更新。
const _officialIconsHash = 5287148987142957630;

class _IconCase {
  const _IconCase(this.path, {required this.adaptive});
  final String path;
  final bool adaptive;
}

class _Ribbon {
  const _Ribbon({
    required this.visible,
    required this.midFromCorner,
    required this.thickness,
    required this.textHeight,
    required this.innerSum,
    required this.textMaxRadius,
  });
  final double visible;
  final double midFromCorner;
  final double thickness;
  final double textHeight;
  final double innerSum;
  final double textMaxRadius;
}

/// 只驗產物像素的小工具：解碼 PNG，從左邊緣那一欄量緞帶。
class _Img {
  _Img(this.w, this.h, this.px);
  final int w, h;
  final Uint8List px;

  static Future<_Img> load(String path) async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    return _Img(image.width, image.height, data.buffer.asUint8List());
  }

  int _o(int x, int y) => (y * w + x) * 4;

  /// 底色：不透明圖取右下角像素；有透明的圖（adaptive）則是 alpha＝0。
  bool isBackground(int x, int y) {
    final o = _o(x, y), c = _o(w - 1, h - 1);
    if (px[c + 3] == 0) return px[o + 3] < 16;
    return (px[o] - px[c]).abs() < 14 &&
        (px[o + 1] - px[c + 1]).abs() < 14 &&
        (px[o + 2] - px[c + 2]).abs() < 14 &&
        (px[o + 3] - px[c + 3]).abs() < 14;
  }

  bool _sameAs(int x, int y, int ref) {
    final o = _o(x, y);
    return (px[o] - px[ref]).abs() < 60 &&
        (px[o + 1] - px[ref + 1]).abs() < 60 &&
        (px[o + 2] - px[ref + 2]).abs() < 60 &&
        (px[o + 3] - px[ref + 3]).abs() < 60;
  }

  /// x+y 落在 [lo, hi] 的非底色像素數。
  int nonBackgroundIn(double lo, double hi) {
    var n = 0;
    for (var y = 0; y < h; y++) {
      final x0 = math.max(0, (lo - y).ceil()),
          x1 = math.min(w - 1, (hi - y).floor());
      for (var x = x0; x <= x1; x++) {
        if (!isBackground(x, y)) n++;
      }
    }
    return n;
  }

  _Ribbon ribbon({required bool adaptive}) {
    final visible = adaptive ? w * 72 / 108 : w.toDouble();
    // 圖釘碰不到最左邊一欄，那一欄的非底色像素就是緞帶；斜 45° 時 y 即 x+y。
    int? a, b;
    for (var y = 0; y < h; y++) {
      if (!isBackground(0, y)) {
        a ??= y;
        b = y + 1;
      }
    }
    expect(a, isNotNull, reason: '左邊緣找不到緞帶');
    final lo = a!.toDouble(), hi = b!.toDouble();
    final midSum = (lo + hi) / 2;
    final bandRef = _o(0, midSum.floor());
    // 緞帶範圍內「不是緞帶色」的像素＝BETA 字。
    double tMin = double.infinity, tMax = -double.infinity, rMax = 0;
    for (var y = 0; y < h; y++) {
      final x0 = math.max(0, (lo + 3 - y).ceil()),
          x1 = math.min(w - 1, (hi - 3 - y).floor());
      for (var x = x0; x <= x1; x++) {
        if (_sameAs(x, y, bandRef)) continue;
        tMin = math.min(tMin, (x + y).toDouble());
        tMax = math.max(tMax, (x + y).toDouble());
        rMax = math.max(
          rMax,
          math.sqrt(math.pow(x + .5 - w / 2, 2) + math.pow(y + .5 - h / 2, 2)),
        );
      }
    }
    return _Ribbon(
      visible: visible,
      midFromCorner: (midSum - (w - visible)) / math.sqrt2 / visible,
      thickness: (hi - lo) / math.sqrt2 / visible,
      textHeight: (tMax - tMin) / math.sqrt2 / visible,
      innerSum: hi,
      textMaxRadius: rMax,
    );
  }
}
