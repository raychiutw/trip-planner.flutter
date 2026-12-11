// PROTOTYPE（#1767，丟棄式）：把各變體畫成 PNG，給 owner 不開模擬器也能比較。
//
// 預設 skip，不影響 `flutter test`。要產生截圖：
//
//   flutter test test/prototype_1767/prototype_1767_screenshots_test.dart \
//     --dart-define=PROTO_SHOTS=true \
//     --dart-define=PROTO_SHOTS_DIR=build/prototype_1767
//
// 中文字型用 macOS 內建的 Arial Unicode（找不到就退回測試字型，中文會變方塊）。
// 手法沿用 test/flows/app_owned_release_flow_artifacts_test.dart 的 layer.toImage。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/account/prototype_1767/prototype_1767_app.dart';

const _enabled = bool.fromEnvironment('PROTO_SHOTS');
const _outDir = String.fromEnvironment(
  'PROTO_SHOTS_DIR',
  defaultValue: 'build/prototype_1767',
);
const _cjkFont = '/Library/Fonts/Arial Unicode.ttf';

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final file = File(_cjkFont);
    if (file.existsSync()) {
      final bytes = ByteData.sublistView(file.readAsBytesSync());
      for (final family in [
        'Roboto',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
        '.SF Pro Text',
        'Menlo',
        'Courier',
        'monospace',
      ]) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
}

Future<void> _settle(WidgetTester tester) async {
  // 玻璃與轉場動畫不一定會 settle，固定推幾幀。
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await _settle(tester);
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final layer = boundary.debugLayer! as OffsetLayer;
    final image = await layer.toImage(boundary.paintBounds, pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_outDir).createSync(recursive: true);
      await File(
        '$_outDir/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List(), flush: true);
    } finally {
      image.dispose();
    }
  });
}

Future<GlobalKey> _boot(
  WidgetTester tester,
  ProtoPage page,
  String variant,
  ThemeMode mode,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: Prototype1767App(
        initialPage: page,
        initialVariant: variant,
        themeMode: mode,
      ),
    ),
  );
  await _settle(tester);
  return key;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await _settle(tester);
}

Future<void> _tapPrimary(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('tp-app-bar-primary-action')).last);
  await _settle(tester);
}

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final m = mode.name;

    testWidgets('tokens A ($m)', skip: !_enabled, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.tokens, 'A', mode);
      await _shot(tester, key, 'tokens-A-1-list-$m');
      await tester.tap(find.byTooltip('建立存取權杖'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'MuseBot 旅遊群組');
      await _tapText(tester, '群組裡的 bot（多人共用）');
      await _shot(tester, key, 'tokens-A-2-create-$m');
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await _shot(tester, key, 'tokens-A-3-create-scroll-$m');
      await _tapPrimary(tester);
      await _shot(tester, key, 'tokens-A-4-secret-$m');
    });

    testWidgets('tokens B ($m)', skip: !_enabled, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.tokens, 'B', mode);
      await _shot(tester, key, 'tokens-B-1-list-$m');
      await _tapText(tester, '建立存取權杖');
      await _tapText(tester, '群組裡的 bot');
      await _shot(tester, key, 'tokens-B-2-step1-$m');
      await _tapPrimary(tester);
      await _shot(tester, key, 'tokens-B-3-step2-$m');
      await _tapPrimary(tester);
      await tester.enterText(find.byType(TextField).first, 'MuseBot 旅遊群組');
      await _settle(tester);
      await _shot(tester, key, 'tokens-B-4-step3-$m');
      await _tapPrimary(tester);
      await _shot(tester, key, 'tokens-B-5-secret-$m');
    });

    testWidgets('tokens C ($m)', skip: !_enabled, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.tokens, 'C', mode);
      await _shot(tester, key, 'tokens-C-1-list-$m');
      await tester.tap(find.byTooltip('建立存取權杖'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'MuseBot 旅遊群組');
      await _tapText(tester, '放進群組 bot 使用');
      await _shot(tester, key, 'tokens-C-2-create-$m');
      await _tapPrimary(tester);
      await _shot(tester, key, 'tokens-C-3-secret-inline-$m');
    });

    testWidgets('apps A ($m)', skip: !_enabled, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.apps, 'A', mode);
      await _shot(tester, key, 'apps-A-1-list-$m');
      await _tapText(tester, 'Claude');
      await _shot(tester, key, 'apps-A-2-detail-$m');
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await _tapText(tester, '撤銷 Claude 的存取');
      await _shot(tester, key, 'apps-A-3-revoke-confirm-$m');
    });

    testWidgets('apps B ($m)', skip: !_enabled, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.apps, 'B', mode);
      await _shot(tester, key, 'apps-B-1-list-$m');
      await tester.tap(find.bySemanticsLabel('撤銷 Claude').first);
      await _settle(tester);
      await _shot(tester, key, 'apps-B-2-revoke-confirm-$m');
    });
  }
}
