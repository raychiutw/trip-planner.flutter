/// 以 mock 場景逐畫面檢查 App 與 Web 共用的外觀（`DESIGN.md` §4.3「色彩」「按鈕」）
/// 與 44pt 點擊區。
///
/// 產生截圖：
/// `flutter test test/flows/hig_scene_look*_test.dart --dart-define=HIG_SHOTS=<資料夾>`
/// 可再加 `--dart-define=HIG_SCENES=trips-list,trip-timeline`（省略＝全部）、
/// `--dart-define=HIG_MODES=淺色,深色`（省略＝全部顯示設定）與 `--dart-define=HIG_PAD=true`。
/// `pad-` 開頭的場景固定出 iPad 直向與橫向。截圖模式只輸出圖檔與違規，不下斷言。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassMenu;
import 'package:tripline/theme/app_theme.dart';

import 'hig_screenshot_scenes.dart';
import 'look_audit.dart';
import 'tap_target_audit.dart';

const _shotsDir = String.fromEnvironment('HIG_SHOTS');
const _sceneNames = String.fromEnvironment('HIG_SCENES');
const _modeNames = String.fromEnvironment('HIG_MODES');
const _pad = bool.fromEnvironment('HIG_PAD');

/// iOS 最大的輔助使用字級約為預設的 3.2 倍。
const _maxTextScale = 3.2;

typedef _Mode = ({
  String name,
  ThemeMode theme,
  bool highContrast,
  bool reduceTransparency,
  double? textScale,
});

const _modes = <_Mode>[
  (
    name: '淺色',
    theme: ThemeMode.light,
    highContrast: false,
    reduceTransparency: false,
    textScale: null,
  ),
  (
    name: '深色',
    theme: ThemeMode.dark,
    highContrast: false,
    reduceTransparency: false,
    textScale: null,
  ),
  (
    name: '淺色提高對比',
    theme: ThemeMode.light,
    highContrast: true,
    reduceTransparency: false,
    textScale: null,
  ),
  (
    name: '深色提高對比',
    theme: ThemeMode.dark,
    highContrast: true,
    reduceTransparency: false,
    textScale: null,
  ),
  (
    name: '淺色降低透明度',
    theme: ThemeMode.light,
    highContrast: false,
    reduceTransparency: true,
    textScale: null,
  ),
  (
    name: '深色降低透明度',
    theme: ThemeMode.dark,
    highContrast: false,
    reduceTransparency: true,
    textScale: null,
  ),
  (
    name: '淺色最大字級',
    theme: ThemeMode.light,
    highContrast: false,
    reduceTransparency: false,
    textScale: _maxTextScale,
  ),
  (
    name: '深色最大字級',
    theme: ThemeMode.dark,
    highContrast: false,
    reduceTransparency: false,
    textScale: _maxTextScale,
  ),
];

/// 紅字只能是錯誤、刪除類動作、緊急聯絡與健檢的高優先。
final _redAllowed = RegExp(
  r'^高優先$|^建議  |刪除|移除|捨棄|撤銷|登出|停用|放棄|失敗|已加入 \d+ 個，|無法|無效|過期|緊急|衝突|不正確|未分配|請填 1 到 1440|結束時間[要需]晚於開始時間|協作者也修改了|這個停留點已換成|沒有存到|已載入最新|資料缺漏|切換帳號|最多只能|保留我的版本|駐外館處',
);

const _emergencyCount = {
  'trip-notes': '1',
  'ax-trip-notes-2x': '1',
  'pad-notes': '1',
};

ColorScheme _schemeOf(_Mode mode) =>
    (mode.theme == ThemeMode.dark
            ? AppTheme.dark(highContrast: mode.highContrast)
            : AppTheme.light(highContrast: mode.highContrast))
        .colorScheme;

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async =>
      ByteData.sublistView(File(path).readAsBytesSync());
  for (final family in [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    'FlutterTest',
  ]) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Bold']) {
      loader.addFont(
        file('test/fixtures/fonts/noto-sans-tc/NotoSansTC-$weight.ttf'),
      );
    }
    await loader.load();
  }
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      ))
      .load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

Future<void> _shoot(WidgetTester tester, String name) async {
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_shotsDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

enum HigLookPart { phoneFirst, phoneRest, pad }

void runHigLookTests(HigLookPart part) {
  setUpAll(_loadFonts);

  final phone = higScenes();
  final half = phone.length ~/ 2;
  final pads = part == HigLookPart.pad ? higPadSizes : const [null];
  final scenes = [
    for (final scene in switch (part) {
      HigLookPart.phoneFirst => phone.take(half),
      HigLookPart.phoneRest => phone.skip(half),
      HigLookPart.pad => higPadScenes(),
    })
      if (_sceneNames.isEmpty || _sceneNames.split(',').contains(scene.name))
        scene,
  ];
  final modes = [
    for (final mode in _modes)
      if (_modeNames.isEmpty || _modeNames.split(',').contains(mode.name)) mode,
  ];

  void check(HigScene scene, Size? padSize) {
    final device = padSize == null
        ? (_pad ? 'pad' : 'phone')
        : '${padSize.width.round()}x${padSize.height.round()}';
    testWidgets('${scene.name}（$device）符合共用外觀', (tester) async {
      tester.view.physicalSize = padSize != null
          ? padSize * 3
          : _pad
          ? const Size(3072, 2304)
          : const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final violations = <String>[];
      Future<void> open(_Mode mode, HigCapture capture) => runHigScene(
        tester,
        scene,
        mode.theme,
        capture,
        textScale: mode.textScale,
        highContrast: mode.highContrast,
        reduceTransparency: mode.reduceTransparency,
      );
      await open(modes.first, (_) async {
        final menuOpen = find.byType(GlassMenu).evaluate().isNotEmpty;
        for (final mode in modes) {
          if (mode != modes.first) {
            if (menuOpen) {
              await tester.pumpWidget(const SizedBox.shrink());
              await open(mode, (_) async {});
            } else {
              await showHigDisplay(
                tester,
                scene,
                theme: mode.theme,
                textScale: mode.textScale,
                highContrast: mode.highContrast,
                reduceTransparency: mode.reduceTransparency,
              );
            }
          }
          final overflow = tester.takeException();
          final scheme = _schemeOf(mode);
          final found = [
            if (overflow != null) '$overflow'.split('\n').first,
            ...lookViolations(
              tester,
              scheme: scheme,
              checkButtonHeights: (mode.textScale ?? scene.textScale) == 1,
            ),
            ...chromeViolations(tester, scheme: scheme),
            if (mode == _modes.first && _shotsDir.isEmpty)
              ...tapTargetViolations(
                tester,
                padSize == null
                    ? scene.name
                    : '${scene.name}-${padSize.width.round()}',
              ),
            for (final red in redTexts(tester, scheme))
              if (!_redAllowed.hasMatch(red) &&
                  red != _emergencyCount[scene.name])
                '紅字不是錯誤、刪除或緊急聯絡：$red',
          ];
          violations.addAll([for (final v in found) '${mode.name}　$v']);
          if (_shotsDir.isNotEmpty) {
            await _shoot(tester, '${scene.name}-$device-${mode.name}');
          }
        }
        if (_shotsDir.isEmpty) {
          violations.addAll(await tabBarCoveredTexts(tester));
        }
      });
      await tester.pumpWidget(const SizedBox.shrink());
      if (_shotsDir.isNotEmpty) {
        debugPrint('LOOK\t${scene.name}\t$device\t$violations');
        return;
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    }, timeout: const Timeout(Duration(seconds: 90)));
  }

  for (final scene in scenes) {
    for (final size in pads) {
      check(scene, size);
    }
  }
}
