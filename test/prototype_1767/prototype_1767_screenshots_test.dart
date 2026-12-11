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
import 'package:tripline/ui/tp_settings_group.dart';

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

/// AppTheme 的按鈕字型沒指定 fontFamily（實機走系統字），flutter_tester
/// 會把這種文字畫成方塊，app bar 的「取消／建立／完成」因此變成 □□。
/// 只在截圖時把按鈕字型指到已載入 CJK 字的 family。
ThemeData _withTestFont(ThemeData theme) {
  ButtonStyle? patch(ButtonStyle? style) => style?.copyWith(
    textStyle: WidgetStateProperty.resolveWith(
      (states) => (style.textStyle?.resolve(states) ?? const TextStyle())
          .copyWith(fontFamily: 'CupertinoSystemText'),
    ),
  );
  return theme.copyWith(
    textButtonTheme: TextButtonThemeData(
      style: patch(theme.textButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: patch(theme.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: patch(theme.outlinedButtonTheme.style),
    ),
  );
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
        themeTransform: _withTestFont,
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
  await tester.tap(
    find.byKey(const ValueKey('tp-app-bar-primary-action')).last,
  );
  await _settle(tester);
}

void main() {
  // 用 variant 切 iOS：在 tearDown 才還原 debugDefaultTargetPlatformOverride
  // 會被 flutter_test 的 invariant 檢查判失敗。
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final m = mode.name;

    testWidgets('tokens A ($m)', skip: !_enabled, variant: ios, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.tokens, 'A', mode);
      await _shot(tester, key, 'tokens-A-1-list-$m');
      await tester.tap(find.byTooltip('建立存取權杖'));
      await _settle(tester);
      // 預設：只有我自己的工具、只勾「讀取行程」。
      await tester.enterText(find.byType(TextField).first, '個人行程備份');
      await _settle(tester);
      await _shot(tester, key, 'tokens-A-2-create-read-only-$m');
      // 改成群組 bot，再打開「編輯行程」→ 警告加上寫入提醒。
      await tester.enterText(find.byType(TextField).first, 'MuseBot 旅遊群組');
      await _tapText(tester, '群組裡的 bot（多人共用）');
      final writeSwitch = find.descendant(
        of: find.ancestor(
          of: find.text('編輯行程'),
          matching: find.byType(TpSettingsRow),
        ),
        matching: find.byType(Switch),
      );
      await tester.ensureVisible(writeSwitch);
      await tester.tap(writeSwitch);
      await _settle(tester);
      // 捲回頂端：警告在「誰會使用」下方，ListView 捲動後可能已被回收。
      await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
      await _settle(tester);
      expect(find.text('注意：群組裡的每個人都能用你的身分'), findsOneWidget);
      await _shot(tester, key, 'tokens-A-3-create-write-group-bot-$m');
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await _shot(tester, key, 'tokens-A-4-create-scroll-$m');
      await _tapPrimary(tester);
      await _shot(tester, key, 'tokens-A-5-secret-$m');
    });

    testWidgets('tokens A detail ($m)', skip: !_enabled, variant: ios, (
      tester,
    ) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.tokens, 'A', mode);
      await _tapText(tester, 'MuseBot 旅遊群組');
      await _shot(tester, key, 'tokens-A-6-detail-$m');
      final revoke = find.text('撤銷存取權杖');
      await tester.ensureVisible(revoke);
      await _settle(tester);
      await tester.tap(revoke);
      await _settle(tester);
      await _shot(tester, key, 'tokens-A-7-revoke-confirm-$m');
    });

    testWidgets('tokens B ($m)', skip: !_enabled, variant: ios, (tester) async {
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

    testWidgets('tokens C ($m)', skip: !_enabled, variant: ios, (tester) async {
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

    testWidgets('apps A ($m)', skip: !_enabled, variant: ios, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.apps, 'A', mode);
      await _shot(tester, key, 'apps-A-1-list-$m');
      await _tapText(tester, 'Claude');
      await _shot(tester, key, 'apps-A-2-detail-$m');
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await _tapText(tester, '撤銷 Claude 的存取');
      await _shot(tester, key, 'apps-A-3-revoke-confirm-$m');
    });

    testWidgets('apps B ($m)', skip: !_enabled, variant: ios, (tester) async {
      await _loadFonts(tester);
      final key = await _boot(tester, ProtoPage.apps, 'B', mode);
      await _shot(tester, key, 'apps-B-1-list-$m');
      await tester.tap(find.bySemanticsLabel('撤銷 Claude').first);
      await _settle(tester);
      await _shot(tester, key, 'apps-B-2-revoke-confirm-$m');
    });
  }
}
