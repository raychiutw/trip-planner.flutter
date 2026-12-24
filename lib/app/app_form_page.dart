/// 建立、編輯與下一步共用的一頁：透明標題列、捨棄詢問、送出中狀態與分組卡片清單。
///
/// 開啟方式由 `showAppTaskSheet`／`AppTaskSheetPage`（`adaptive.dart`）決定；
/// 放進側欄或整頁時同樣可用。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../ui/tp_action_item.dart';
import '../ui/tp_app_bar.dart';
import '../ui/tp_button.dart';
import '../ui/tp_inline_banner.dart';
import 'adaptive.dart';

/// 標題列右側的主要動作。[onPressed] 為 null 時原位變灰。
class AppFormAction {
  /// ✓，讀屏念 [label]（「建立」「儲存」「加入」）。
  const AppFormAction({
    required this.label,
    required this.onPressed,
    this.key,
    this.busyLabel,
  }) : isText = false,
       icon = null;

  /// 沒有清楚符號的動作（「移動」「複製」）用文字膠囊。
  const AppFormAction.text({
    required this.label,
    required this.onPressed,
    this.key,
    this.busyLabel,
  }) : isText = true,
       icon = null;

  const AppFormAction.icon({
    required this.label,
    required IconData this.icon,
    required this.onPressed,
    this.key,
  }) : isText = false,
       busyLabel = null;

  final String label;
  final VoidCallback? onPressed;
  final Key? key;

  /// 送出中由讀屏宣告的名稱。
  final String? busyLabel;
  final bool isText;
  final IconData? icon;
}

enum _Leading { cancel, back, none }

/// 在同一個視窗裡推入下一步；[builder] 回傳 [AppFormPage.step]。
Future<T?> pushAppFormStep<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: builder));

class AppFormPage extends StatefulWidget {
  /// 填完才送出：左 ✕、右 [action]。
  const AppFormPage({
    super.key,
    required this.title,
    required AppFormAction this.action,
    required this.hasChanges,
    this.busy = false,
    this.error,
    this.onRetry,
    this.retryLabel = '重試',
    this.children = const [],
    this.body,
  }) : _leading = _Leading.cancel,
       onDone = null,
       doneKey = null,
       status = null,
       _closable = false;

  /// 自動儲存：只有右邊的 ✓「完成」。[hasChanges] 表示還有沒送出的變更，
  /// 這時往下滑或系統返回也走 [onDone]。
  const AppFormPage.autoSave({
    super.key,
    required this.title,
    required VoidCallback this.onDone,
    this.doneKey,
    this.hasChanges = false,
    this.busy = false,
    this.status,
    this.children = const [],
    this.body,
  }) : _leading = _Leading.none,
       action = null,
       error = null,
       onRetry = null,
       retryLabel = '重試',
       _closable = false;

  /// 同一個視窗裡的下一步：左 ‹，通常沒有右側動作。
  const AppFormPage.step({
    super.key,
    required this.title,
    this.action,
    this.hasChanges = false,
    this.busy = false,
    this.error,
    this.onRetry,
    this.children = const [],
    this.body,
  }) : _leading = _Leading.back,
       onDone = null,
       doneKey = null,
       status = null,
       retryLabel = '重試',
       _closable = false;

  /// 只供檢視：只有右邊的 ✕「關閉」。
  const AppFormPage.viewer({
    super.key,
    required this.title,
    this.children = const [],
    this.body,
  }) : _leading = _Leading.none,
       action = null,
       hasChanges = false,
       busy = false,
       error = null,
       onRetry = null,
       onDone = null,
       doneKey = null,
       status = null,
       retryLabel = '重試',
       _closable = true;

  final String title;
  final AppFormAction? action;

  /// 有沒有會被放棄的輸入；離開前先詢問。
  final bool hasChanges;

  /// 送出中：✓ 換成進度、✕ 停用，而且不能關閉。
  final bool busy;

  /// 送出失敗的說明，顯示在內容最上方；輸入由呼叫端保留。
  final String? error;
  final VoidCallback? onRetry;

  final String retryLabel;
  final VoidCallback? onDone;
  final Key? doneKey;

  /// 自動儲存的進度文字，固定在下方（鍵盤開著也看得到）。
  final String? status;

  /// 分組卡片，通常是 `TpFormSection`；間距由本頁與各組負責。
  final List<Widget> children;

  /// 取代 [children] 的整塊內容（載入中、錯誤、自帶捲動）。
  /// 上方留白讀 `MediaQuery.paddingOf(context).top`。
  final Widget? body;

  final _Leading _leading;
  final bool _closable;

  @override
  State<AppFormPage> createState() => _AppFormPageState();
}

class _AppFormPageState extends State<AppFormPage> {
  final _dismiss = AppUnsavedChangesController();
  final _discardMenu = TpMoreMenuController();
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(AppFormPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.error != null && oldWidget.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _pressed = false;

  VoidCallback? _once(VoidCallback? action) => action == null
      ? null
      : () {
          if (_pressed) return;
          _pressed = true;
          WidgetsBinding.instance
            ..addPostFrameCallback((_) => _pressed = false)
            ..scheduleFrame();
          action();
        };

  void _askDiscard() {
    if (_discardMenu.isOpen) {
      _discardMenu.close();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _discardMenu.open();
  }

  Widget _leaveButton() {
    final step = widget._leading == _Leading.back;
    final back = step && !(ModalRoute.of(context)?.isFirst ?? false);
    final label = back
        ? MaterialLocalizations.of(context).backButtonTooltip
        : step
        ? '關閉'
        : '取消';
    final icon = Icon(
      back ? CupertinoIcons.back : CupertinoIcons.xmark,
      size: back ? 22 : 19,
    );
    if (widget.hasChanges && !widget.busy) {
      return TpMoreMenuButton<bool>(
        controller: _discardMenu,
        tooltip: label,
        triggerChild: icon,
        items: const [
          TpActionItem(
            value: true,
            label: '捨棄變更',
            role: TpActionRole.destructive,
          ),
        ],
        onSelected: (_) => unawaited(_dismiss.discard()),
      );
    }
    return TpToolbarGlassButton(
      tooltip: label,
      onPressed: widget.busy ? null : _dismiss.requestPop,
      child: icon,
    );
  }

  Widget? _trailingButton() {
    if (widget._closable) {
      return TpToolbarGlassButton(
        tooltip: '關閉',
        onPressed: _dismiss.requestPop,
        child: const Icon(CupertinoIcons.xmark, size: 19),
      );
    }
    if (widget.onDone case final done?) {
      return TpToolbarConfirmButton(
        key: widget.doneKey,
        onPressed: _once(done),
        busy: widget.busy,
        busyLabel: '儲存中',
      );
    }
    final action = widget.action;
    if (action == null) return null;
    if (action.icon case final icon?) {
      return TpToolbarGlassButton(
        key: action.key,
        tooltip: action.label,
        onPressed: action.onPressed,
        child: Icon(icon, size: 22),
      );
    }
    return action.isText
        ? TpToolbarTextButton(
            key: action.key,
            label: action.label,
            onPressed: _once(action.onPressed),
            busy: widget.busy,
            busyLabel: action.busyLabel,
            prominent: true,
          )
        : TpToolbarConfirmButton(
            key: action.key,
            label: action.label,
            onPressed: _once(action.onPressed),
            busy: widget.busy,
            busyLabel: action.busyLabel,
          );
  }

  @override
  Widget build(BuildContext context) {
    final page = _page(context);
    if (widget.onDone case final done?) {
      return PopScope(
        canPop: !widget.hasChanges && !widget.busy,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !widget.busy) done();
        },
        child: page,
      );
    }
    return AppUnsavedChangesGuard(
      controller: _dismiss,
      hasChanges: widget.hasChanges,
      dismissalEnabled: !widget.busy,
      onAskDiscard: _askDiscard,
      child: page,
    );
  }

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final barHeight = math.max(
      TpSpacing.tapMin,
      TpCappedLabel.scaler(context).scale(22) + 18,
    );
    final headerBottom =
        media.padding.top + TpSpacing.s3 + barHeight + TpSpacing.s2;
    final leading = widget._leading == _Leading.none ? null : _leaveButton();
    final surface = theme.colorScheme.surface;
    return Theme(
      data: theme.copyWith(scaffoldBackgroundColor: surface),
      child: Scaffold(
        bottomNavigationBar: widget.status == null ? null : _status(media),
        body: Stack(
          children: [
            Positioned.fill(
              child: switch (widget.body) {
                final body? => MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(top: headerBottom),
                  ),
                  child: body,
                ),
                // 清單自己讓出標題列與底部；再傳下去會讓卡片裡的月曆、清單多一段空白。
                null => MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  child: _list(media, headerBottom),
                ),
              },
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: headerBottom + TpSpacing.s2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [
                        0,
                        headerBottom / (headerBottom + TpSpacing.s2),
                        1,
                      ],
                      colors: [surface, surface, surface.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              key: const ValueKey('app-form-header'),
              top: 0,
              left: 0,
              right: 0,
              height: headerBottom,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  TpSpacing.s4,
                  media.padding.top + TpSpacing.s3,
                  TpSpacing.s4,
                  TpSpacing.s2,
                ),
                child: NavigationToolbar(
                  middleSpacing: TpSpacing.s2,
                  leading: leading == null
                      ? null
                      : Center(widthFactor: 1, child: leading),
                  middle: Semantics(
                    header: true,
                    namesRoute: true,
                    child: TpHeaderTitle(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: tpBarForeground(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  trailing: _trailingButton(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(MediaQueryData media, double headerBottom) => CustomScrollView(
    controller: _scroll,
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverPersistentHeader(
        pinned: true,
        delegate: _HeaderSpace(headerBottom),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s2,
          TpSpacing.s4,
          media.padding.bottom + TpSpacing.s4,
        ),
        sliver: SliverList.list(
          children: [
            if (widget.error case final error?)
              Padding(
                padding: const EdgeInsets.only(bottom: TpSpacing.s5),
                child: TpInlineBanner(
                  message: error,
                  action: widget.onRetry == null
                      ? null
                      : TpButton(
                          label: widget.retryLabel,
                          onPressed: widget.busy ? null : widget.onRetry,
                          size: TpButtonSize.inline,
                        ),
                ),
              ),
            ...widget.children,
          ],
        ),
      ),
    ],
  );

  Widget _status(MediaQueryData media) => Padding(
    padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s3),
        child: Semantics(
          liveRegion: true,
          child: Text(widget.status!, textAlign: TextAlign.center),
        ),
      ),
    ),
  );
}

/// 清單頂端留給標題列的空白。固定在頂端，捲到某一列（鍵盤焦點、讀屏）時
/// Flutter 會避開這段高度，那一列不會停在標題列底下。
class _HeaderSpace extends SliverPersistentHeaderDelegate {
  const _HeaderSpace(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_HeaderSpace oldDelegate) => height != oldDelegate.height;
}
