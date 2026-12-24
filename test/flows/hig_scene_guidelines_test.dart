/// 以 mock 場景（`test/support` 的 `higScenes()`）逐畫面量測 HIG 可量化項目。
///
/// 跑在一般 `flutter test`（不需要模擬器、不碰 prod），所以能進 CI，只守可量化的底線。
/// 檢查表見 `docs/research/2026-11-04-hig-screen-checklist.md`（A1、A2）。
///
/// 為什麼不用 `meetsGuideline(iOSTapTargetGuideline)`：它在大型語意樹失敗時會卡死
/// （場景 trip-create 實測 10 分鐘不返回），而且一次只報第一個違規。這裡自己走語意樹，
/// 回報每一個違規元素的標籤與尺寸，違規清單同時是取證報告的素材。
///
/// 已知違規（[_knownTapTargetViolations]）是「棘輪」：新增違規會紅；已知的被修好但沒從清單
/// 移除也會紅，逼著清單只減不增。
library;

import 'package:flutter/cupertino.dart' show CupertinoAlertDialog;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hig_screenshot_scenes.dart';

/// HIG Accessibility 頁：iOS 控制項預設 44×44 pt（檢查表 A1）。
const _minTapTarget = 44.0;

/// `--dart-define=HIG_COLLECT=true`：只印出各場景的違規，不下斷言，用來更新已知違規清單。
const _collectOnly = bool.fromEnvironment('HIG_COLLECT');

/// 場景名稱 → 該場景已知的違規（`標籤 寬x高`，邏輯 pt、四捨五入到整數）。
/// 更新方式：`--dart-define=HIG_COLLECT=true` 跑一次，把印出的 `HIGTAP` 行貼進來。
const _knownTapTargetViolations = <String, Set<String>>{
  'auth-signup': {'(無標籤) 40x40'},
  'trips-list': {'搜尋行程 361x36'},
  'trips-list-load-failed': {'搜尋行程 361x36'},
  'trips-list-empty': {'搜尋行程 361x36'},
  'trip-create': {'搜尋地點（城市、景點） 305x36'},
  'trip-edit': {'搜尋地點（城市、景點） 305x36'},
  'trip-edit-save-failed': {'搜尋地點（城市、景點） 305x36'},
  'favorites': {'搜尋收藏 361x36'},
  'favorites-load-failed': {'搜尋收藏 361x36'},
  'account-developer-app-new': {'(無標籤) 40x40'},
  'account-delete-dialog': {'目前密碼（重新驗證） 230x31'},
  'share-manage': {'(無標籤) 40x40'},
  'share-custom-expiry-missing': {'(無標籤) 40x40'},
  'share-created-card': {'(無標籤) 40x40'},
  'share-create-failed': {'(無標籤) 40x40'},
  'share-list-load-failed': {'(無標籤) 40x40'},
  'offline-banner-network': {'搜尋行程 361x36'},
  'offline-banner-pending': {'搜尋行程 361x36'},
  // 通知橫幅場景的底下是收藏頁，搜尋欄同 'favorites'。
  // 「匿名分享」勾選框 40x40，與分享頁建立表單同一個元件（'share-manage'）。
  'share-edit-sheet': {'(無標籤) 40x40'},
  'favorites-removed-notice': {'搜尋收藏 361x36'},
  'expense-member-edit': {'(無標籤) 60x40'},
  'pad-trips-list-834': {'搜尋行程 802x36'},
  'pad-trips-list-1194': {'搜尋行程 932x36'},
  'pad-pane-share-834': {'(無標籤) 40x40'},
  'pad-pane-share-1194': {'(無標籤) 40x40'},
};

/// 刻意在畫面上顯示對話框的場景。其餘場景若出現對話框，代表畫面被不相干的詢問蓋住
/// （例如已登入場景預設會跳「要用 Face ID 登入嗎？」），截圖與量測都不是畫面本體。
const _scenesWithDialog = {
  'account-logout-confirm',
  'bot-revoke-confirm',
  'account-delete-dialog',
  'invite-wrong-account-pending',
  'favorites-remove-confirm',
  'account-delete-preview-failed',
  'collab-revoke-invite-confirm',
  'account-session-revoke-confirm',
  'developer-app-delete-confirm',
  'note-delete-confirm',
  'entry-alternate-remove-confirm',
  'add-to-trip-time-conflict-alert',
  'trip-edit-delete-day-confirm',
  'trip-edit-finish-blocked-confirm',
  'entry-edit-overwrite-confirm',
  'note-edit-overwrite-confirm',
  'travel-edit-overwrite-confirm',
  'bot-connect-rebuild-revoke-confirm',
  'bot-connect-discard-confirm',
};

/// 走語意樹，回傳所有「可點擊但最短邊小於 [_minTapTarget] pt」的元素。
Set<String> tapTargetViolations(
  SemanticsNode root,
  double devicePixelRatio,
  double viewportHeight,
) {
  final found = <String>{};
  Rect globalBounds(SemanticsNode node) {
    var bounds = node.rect;
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      final Matrix4? t = n.transform;
      if (t != null) bounds = MatrixUtils.transformRect(t, bounds);
    }
    return bounds;
  }

  bool clippedByScrollArea(SemanticsNode node, Rect bounds) {
    for (var n = node.parent; n != null; n = n.parent) {
      final data = n.getSemanticsData();
      if (!data.hasAction(SemanticsAction.scrollUp) &&
          !data.hasAction(SemanticsAction.scrollDown)) {
        continue;
      }
      final area = globalBounds(n);
      if (bounds.top <= area.top + 0.5 || bounds.bottom >= area.bottom - 0.5) {
        return true;
      }
    }
    return false;
  }

  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    final tappable =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    final hidden = data.flagsCollection.isHidden;
    if (tappable && !hidden && !node.isInvisible) {
      final bounds = globalBounds(node);
      final w = bounds.width / devicePixelRatio;
      final h = bounds.height / devicePixelRatio;
      // 語意樹的 rect 已被捲動區／螢幕邊緣裁切；貼著視窗上下緣的節點只露出一截，
      // 量到的是被裁掉的尺寸，不是控制項本身，略過以免誤報。
      final clippedByViewport =
          bounds.top <= 0.5 || bounds.bottom >= viewportHeight - 0.5;
      if (!clippedByViewport &&
          (w < _minTapTarget || h < _minTapTarget) &&
          !clippedByScrollArea(node, bounds)) {
        final label = data.label.isEmpty
            ? '(無標籤)'
            : data.label.split('\n').first;
        found.add('$label ${w.round()}x${h.round()}');
      }
    }
    node.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(root);
  return found;
}

void main() {
  // 與截圖腳本同尺寸（iPhone 393×852 pt @3x）；預設 800×600 會走平板雙欄版面，量到的不是手機。
  const phone = Size(393, 852);
  final cases = [
    for (final scene in higScenes()) (scene.name, scene, phone),
    for (final scene in higPadScenes())
      for (final size in higPadSizes)
        ('${scene.name}-${size.width.round()}', scene, size),
  ];

  for (final (name, scene, size) in cases) {
    testWidgets('$name：可點擊元素至少 44×44', (tester) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      // SemanticsHandle 必須在測試結束前釋放，不能放 addTearDown。
      final handle = tester.ensureSemantics();
      try {
        late Set<String> violations;
        late int dialogCount;
        await runHigScene(tester, scene, ThemeMode.light, (_) async {
          // rootPipelineOwner.semanticsOwner 在此為 null（語意樹掛在子 owner），
          // 官方建議的替代寫法拿不到根節點，所以沿用 pipelineOwner。
          // ignore: deprecated_member_use
          final owner = tester.binding.pipelineOwner.semanticsOwner!;
          final root = owner.rootSemanticsNode!;
          violations = tapTargetViolations(
            root,
            3.0,
            tester.view.physicalSize.height,
          );
          dialogCount = find.byType(CupertinoAlertDialog).evaluate().length;
        });
        debugPrint('HIGTAP\t$name\t${violations.toList()..sort()}');
        // 收集模式：只印不斷言（失敗的測試收尾會多拖約 90 秒，整批掃描太慢）。
        if (_collectOnly) return;
        // 先卸載畫面再斷言：失敗時若畫面還掛著，收尾會拖約 90 秒並連帶拖垮後面的場景。
        await tester.pumpWidget(const SizedBox.shrink());
        expect(
          dialogCount > 0,
          _scenesWithDialog.contains(name),
          reason: '對話框數量 $dialogCount：場景被不相干的詢問蓋住，或漏登記 _scenesWithDialog',
        );
        final known = _knownTapTargetViolations[name] ?? const <String>{};
        expect(
          violations.difference(known),
          isEmpty,
          reason: '新增的觸控目標違規（HIG 檢查表 A1）',
        );
        expect(
          known.difference(violations),
          isEmpty,
          reason: '已知違規已被修好，請從 _knownTapTargetViolations 移除',
        );
      } finally {
        handle.dispose();
      }
    }, timeout: const Timeout(Duration(seconds: 90)));
  }
}
