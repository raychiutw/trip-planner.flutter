/// 44pt 點擊區與「畫面沒有被不相干的對話框蓋住」，由 `hig_look_check.dart` 對每個 HIG 場景檢查。
///
/// 檢查表見 `docs/research/2026-11-04-hig-screen-checklist.md`（A1、A2）。
///
/// 為什麼不用 `meetsGuideline(iOSTapTargetGuideline)`：它在大型語意樹失敗時會卡死
/// （場景 trip-create 實測 10 分鐘不返回），而且一次只報第一個違規。這裡自己走語意樹，
/// 回報每一個違規元素的標籤與尺寸，違規清單同時是取證報告的素材。
///
/// 已知違規（[_knownTapTargetViolations]）是「棘輪」：新增違規會紅；已知的被修好但沒從清單
/// 移除也會紅，逼著清單只減不增。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_dialog.dart';

/// 目前畫面違反的地方。[scene] 是場景名稱；iPad 場景要接上寬度，例如 `pad-notes-834`。
List<String> tapTargetViolations(WidgetTester tester, String scene) {
  // rootPipelineOwner.semanticsOwner 在此為 null（語意樹掛在子 owner），
  // 官方建議的替代寫法拿不到根節點，所以沿用 pipelineOwner。
  // ignore: deprecated_member_use
  final owner = tester.binding.pipelineOwner.semanticsOwner!;
  final small = _tapTargetViolations(tester, owner.rootSemanticsNode!);
  final known = _knownTapTargetViolations[scene] ?? const <String>{};
  final hasDialog = find.byType(TpAlertDialog).evaluate().isNotEmpty;
  return [
    for (final target in small.difference(known)) '點擊區小於 44×44：$target',
    for (final target in known.difference(small))
      '已修好，請從 _knownTapTargetViolations 移除：$target',
    if (hasDialog && !_scenesWithDialog.contains(scene))
      '畫面被不相干的對話框蓋住，或漏登記 _scenesWithDialog',
    if (!hasDialog && _scenesWithDialog.contains(scene)) '應該有對話框，卻沒有出現',
  ];
}

/// HIG Accessibility 頁：iOS 控制項預設 44×44 pt（檢查表 A1）。
const _minTapTarget = 44.0;

/// 場景名稱 → 該場景已知的違規（`標籤 寬x高`，邏輯 pt、四捨五入到整數）。
/// 更新方式：把失敗訊息列出的元素貼進來。
const _knownTapTargetViolations = <String, Set<String>>{};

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
  'account-sessions-revoke-others-confirm',
  'account-sessions-password',
  'account-sessions-no-password',
  'developer-app-delete-confirm',
  'note-delete-confirm',
  'entry-alternate-remove-confirm',
  'add-to-trip-time-conflict-alert',
  'trip-edit-delete-day-confirm',
  'trip-edit-finish-blocked-confirm',
  'trip-edit-publish-confirm',
  'pad-trip-edit-publish-confirm-834',
  'pad-trip-edit-publish-confirm-1194',
  'entry-edit-overwrite-confirm',
  'entry-edit-delete-confirm',
  'note-edit-overwrite-confirm',
  'travel-edit-overwrite-confirm',
  'bot-connect-rebuild-revoke-confirm',
  'bot-connect-discard-confirm',
};

/// 走語意樹，回傳所有「可點擊但最短邊小於 [_minTapTarget] pt」的元素。
///
/// 語意樹的 rect 已被捲動區、浮動標題列與螢幕邊緣裁切，露出一截的元素改量
/// [_reachableSize]；捲得出來仍不夠大的，不論停在哪裡都算違規。
Set<String> _tapTargetViolations(WidgetTester tester, SemanticsNode root) {
  final found = <String>{};
  final devicePixelRatio = tester.view.devicePixelRatio;
  final screen = tester.view.physicalSize / devicePixelRatio;
  late final owners = _renderObjects(tester);

  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    final tappable =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    if (tappable && !data.flagsCollection.isHidden && !node.isInvisible) {
      var size = _visibleSize(node) / devicePixelRatio;
      if (_tooSmall(size)) {
        if (owners[node] case final owner?) {
          size = _reachableSize(owner, screen);
        }
      }
      if (_tooSmall(size)) {
        final label = data.label.isEmpty
            ? '(無標籤)'
            : data.label.split('\n').first;
        found.add('$label ${size.width.round()}x${size.height.round()}');
      }
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return found;
}

/// 容許換算座標的浮點誤差，不是放寬下限。
bool _tooSmall(Size size) => size.shortestSide < _minTapTarget - 0.001;

Size _visibleSize(SemanticsNode node) {
  var rect = node.rect;
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  return rect.size;
}

Map<SemanticsNode, RenderObject> _renderObjects(WidgetTester tester) {
  final owners = <SemanticsNode, RenderObject>{};
  void visit(RenderObject object) {
    if (object.debugSemantics case final node?) owners[node] = object;
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.first);
  return owners;
}

/// 捲到能看見的地方時的大小：捲動方向上的裁切不算，固定的裁切照算。
Size _reachableSize(RenderObject target, Size screen) {
  var rect = target.semanticBounds;
  var scrollsX = false;
  var scrollsY = false;
  void clipTo(Rect clip) {
    rect = Rect.fromLTRB(
      scrollsX ? rect.left : math.max(rect.left, clip.left),
      scrollsY ? rect.top : math.max(rect.top, clip.top),
      scrollsX ? rect.right : math.min(rect.right, clip.right),
      scrollsY ? rect.bottom : math.min(rect.bottom, clip.bottom),
    );
  }

  var child = target;
  for (
    var parent = target.parent;
    parent != null && parent is! RenderView;
    parent = parent.parent
  ) {
    final transform = Matrix4.identity();
    parent.applyPaintTransform(child, transform);
    rect = MatrixUtils.transformRect(transform, rect);
    if (parent is RenderViewportBase) {
      scrollsX |= parent.axis == Axis.horizontal;
      scrollsY |= parent.axis == Axis.vertical;
    } else if (parent is RenderAbstractViewport &&
        parent is RenderBox &&
        child is RenderBox) {
      final content = child.size;
      final window = (parent as RenderBox).size;
      scrollsX |= content.width > window.width;
      scrollsY |= content.height > window.height;
    }
    if (parent.describeApproximatePaintClip(child) case final clip?) {
      clipTo(clip);
    }
    child = parent;
  }
  clipTo(Offset.zero & screen);
  return Size(math.max(0, rect.width), math.max(0, rect.height));
}
