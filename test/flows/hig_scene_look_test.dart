/// 以 mock 場景逐畫面檢查 App 與 Web 共用的外觀（`DESIGN.md` §4.3「色彩」「按鈕」）。
///
/// 產生截圖：
/// `flutter test test/flows/hig_scene_look_test.dart --dart-define=HIG_SHOTS=<資料夾>`
/// 可再加 `--dart-define=HIG_SCENES=trips-list,trip-timeline`（省略＝本檔的代表場景，
/// `all`＝全部）與 `--dart-define=HIG_PAD=true`。`pad-` 開頭的場景固定出 iPad 直向與橫向。截圖模式只輸出圖檔與違規，不下斷言。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';

import '../support/hig_screenshot_scenes.dart';
import '../support/look_audit.dart';

const _shotsDir = String.fromEnvironment('HIG_SHOTS');
const _sceneNames = String.fromEnvironment('HIG_SCENES');
const _pad = bool.fromEnvironment('HIG_PAD');

const _scenes = [
  'auth-welcome',
  'auth-login-error',
  'trips-list',
  'trips-list-searching',
  'trips-list-load-failed',
  'trip-timeline',
  'trip-stop-expanded',
  'trip-stop-time-edit',
  'trip-stop-note-failed',
  'trip-stop-viewer',
  'trip-menu',
  'trip-menu-viewer',
  'trip-card-menu',
  'trip-card-hold',
  'trip-stop-menu',
  'trip-stop-hold',
  'trip-sort',
  'trip-map',
  'trip-switcher',
  'trip-map-type-menu',
  'trip-map-route-failed',
  'trip-notes',
  'trip-notes-flights',
  'trip-notes-lodgings',
  'trip-notes-reservations',
  'trip-notes-pretrip',
  'trip-notes-emergency',
  'trip-notes-empty',
  'trip-notes-viewer',
  'note-edit-sheet',
  'note-edit-date-picker',
  'note-edit-time-picker',
  'note-edit-lodgings',
  'note-edit-reservations',
  'note-edit-pretrip',
  'note-edit-emergency',
  'note-edit-discard-menu',
  'note-edit-failed',
  'note-delete-confirm',
  'note-edit-overwrite-confirm',
  'trip-create',
  'trip-create-destinations',
  'trip-create-currencies',
  'trip-create-discard-menu',
  'trip-create-flexible',
  'trip-edit',
  'trip-edit-days',
  'trip-edit-shift-preview',
  'trip-edit-publish-confirm',
  'trip-edit-save-failed',
  'entry-add',
  'entry-add-with-custom',
  'entry-add-custom-incomplete',
  'entry-add-partly-failed',
  'entry-add-custom',
  'entry-add-address-candidates',
  'entry-add-address-missing',
  'entry-edit',
  'entry-edit-time',
  'entry-edit-invalid-time',
  'entry-edit-discard-menu',
  'entry-edit-delete-confirm',
  'entry-edit-sheet-remote-conflict',
  'entry-move',
  'entry-move-custom',
  'entry-move-failed',
  'entry-copy',
  'entry-pois',
  'entry-pois-menu',
  'poi-info-edit-sheet',
  'entry-swap',
  'entry-swap-failed',
  'entry-swap-custom',
  'favorites',
  'favorites-filter-sheet',
  'favorites-selecting',
  'favorites-removed-notice',
  'explore',
  'explore-search-results',
  'explore-load-more',
  'explore-load-more-failed',
  'explore-search-no-results',
  'explore-search-failed-keeps-results',
  'explore-empty-results',
  'explore-search-failed',
  'explore-quota-exhausted',
  'explore-custom-region-sheet',
  'add-to-trip-direct',
  'add-to-trip-time-conflict-alert',
  'expense',
  'expense-ledger',
  'expense-viewer',
  'expense-add',
  'expense-add-discard-menu',
  'expense-add-split-equal',
  'expense-add-split-exact',
  'expense-add-split-percent',
  'expense-add-split-shares',
  'expense-detail',
  'expense-delete-confirm',
  'expense-summary',
  'expense-settlement',
  'expense-settlement-combined',
  'expense-settlement-missing-rates',
  'expense-settlement-settled',
  'expense-repayment-add',
  'expense-rates',
  'expense-members',
  'expense-member-edit',
  'sync-conflict-expense',
  'bot-my-bots',
  'bot-detail-token',
  'bot-connect-method',
  'bot-connect-name-expiry',
  'bot-connect-done',
  'account-home',
  'account-home-stats-loading',
  'account-home-stats-failed',
  'account-sessions',
  'account-sessions-revoke-others-confirm',
  'account-sessions-revoke-others-failed',
  'account-sessions-offline',
  'account-sessions-password',
  'account-sessions-no-password',
  'account-session-offline',
  'travel-edit-sheet',
  'travel-edit-manual',
  'travel-edit-other',
  'travel-edit-discard-menu',
  'travel-edit-failed',
  'share-manage',
  'share-created-card',
  'share-custom-expiry-missing',
  'share-edit-sheet',
  'collab',
  'collab-members',
  'trip-audit',
  'trip-health-findings',
  'invite-signed-in',
  'public-share',
  'offline-banner-pending',
  'sync-conflict-sheet',
  'favorites-remove-confirm',
  'trip-delete-confirm',
  'trip-edit-finish-blocked-confirm',
  'account-delete-dialog',
];

const _axScenes = [
  'ax-login-2x',
  'ax-trips-list-3x',
  'ax-trip-timeline-2x',
  'ax-trip-stop-expanded-2x',
  'ax-travel-edit-2x',
  'ax-trip-notes-2x',
  'ax-note-edit-2x',
  'ax-trip-card-menu-2x',
  'ax-trip-stop-menu-2x',
  'ax-trip-map-2x',
  'ax-favorites-2x',
  'ax-explore-2x',
  'ax-trip-create-2x',
  'ax-account-home-2x',
  'ax-expense-2x',
  'ax-expense-add-2x',
  'ax-settlement-2x',
  'ax-entry-add-custom-2x',
  'ax-entry-edit-2x',
  'ax-entry-pois-2x',
  'ax-entry-move-2x',
];

typedef _Mode = ({
  String name,
  ThemeMode theme,
  bool highContrast,
  bool reduceTransparency,
});

const _light = (
  name: '淺色',
  theme: ThemeMode.light,
  highContrast: false,
  reduceTransparency: false,
);
const _dark = (
  name: '深色',
  theme: ThemeMode.dark,
  highContrast: false,
  reduceTransparency: false,
);
const _accessible = [
  (
    name: '淺色提高對比',
    theme: ThemeMode.light,
    highContrast: true,
    reduceTransparency: false,
  ),
  (
    name: '深色降低透明度',
    theme: ThemeMode.dark,
    highContrast: false,
    reduceTransparency: true,
  ),
];

/// 紅字只能是錯誤、刪除類動作與緊急聯絡。
final _redAllowed = RegExp(
  r'刪除|移除|捨棄|撤銷|登出|停用|放棄|失敗|已加入 \d+ 個，|無法|無效|過期|緊急|衝突|不正確|未分配|請填 1 到 1440|結束時間要晚於開始時間|協作者也修改了|沒有存到|已載入最新版本|保留我的版本|駐外館處',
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

Future<void> _loadShotFonts(WidgetTester tester) => tester.runAsync(() async {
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
});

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

void main() {
  final padNames = [for (final scene in higPadScenes()) scene.name];
  final byName = {
    for (final scene in [...higScenes(), ...higPadScenes()]) scene.name: scene,
  };
  final selected = _sceneNames == 'all'
      ? byName.keys.toList()
      : _sceneNames.isNotEmpty
      ? _sceneNames.split(',')
      : null;

  void checkAt(String sceneName, _Mode mode, Size? padSize) {
    final device = padSize == null
        ? (_pad ? 'pad' : 'phone')
        : '${padSize.width.round()}x${padSize.height.round()}';
    testWidgets('$sceneName（${mode.name}，$device）符合共用外觀', (tester) async {
      tester.view.physicalSize = padSize != null
          ? padSize * 2
          : _pad
          ? const Size(2048, 1536)
          : const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      if (_shotsDir.isNotEmpty) await _loadShotFonts(tester);
      final scheme = _schemeOf(mode);
      late List<String> violations;
      late Set<String> reds;
      await runHigScene(
        tester,
        byName[sceneName]!,
        mode.theme,
        (_) async {
          violations = lookViolations(
            tester,
            scheme: scheme,
            checkButtonHeights: byName[sceneName]!.textScale == 1,
          );
          reds = redTexts(tester, scheme);
          if (_shotsDir.isNotEmpty) {
            await _shoot(tester, '$sceneName-$device-${mode.name}');
          }
        },
        highContrast: mode.highContrast,
        reduceTransparency: mode.reduceTransparency,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      if (_shotsDir.isNotEmpty) {
        debugPrint(
          'LOOK\t$sceneName\t$device\t${mode.name}\t$violations\t$reds',
        );
        return;
      }
      expect(violations, isEmpty);
      expect(
        reds.where(
          (t) => !_redAllowed.hasMatch(t) && t != _emergencyCount[sceneName],
        ),
        isEmpty,
        reason: '紅色只用於錯誤、刪除與緊急聯絡',
      );
    }, timeout: const Timeout(Duration(seconds: 90)));
  }

  void check(String sceneName, _Mode mode) {
    final sizes = padNames.contains(sceneName) ? higPadSizes : [null];
    for (final size in sizes) {
      checkAt(sceneName, mode, size);
    }
  }

  for (final name in selected ?? [..._scenes, ...padNames]) {
    check(name, _light);
    check(name, _dark);
  }
  if (selected != null) return;
  for (final name in [
    'trips-list',
    'trip-timeline',
    'trip-map',
    'trip-create',
  ]) {
    for (final mode in _accessible) {
      check(name, mode);
    }
  }
  for (final name in _axScenes) {
    check(name, _light);
    check(name, _dark);
  }
}
