import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart';

const _cornerRadius = BorderRadius.all(Radius.circular(14));
const _dividerThickness = 0.5;

/// iOS 提示框的排列，底色、文字與分隔線取自 App 色票。
class TpAlertDialog extends StatelessWidget {
  const TpAlertDialog({
    super.key,
    required this.title,
    this.content,
    required this.actions,
  });

  final Widget title;
  final Widget? content;
  final List<CupertinoDialogAction> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textScale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final large = textScale > 1.4;
    final style = CupertinoTheme.of(
      context,
    ).textTheme.textStyle.copyWith(color: scheme.onSurface);
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1,
      child: AnimatedPadding(
        padding:
            MediaQuery.viewInsetsOf(context) +
            const EdgeInsets.symmetric(horizontal: 40, vertical: 44),
        duration: const Duration(milliseconds: 100),
        curve: Curves.decelerate,
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: Center(
            child: SizedBox(
              width: large ? 310 : 270,
              child: Semantics(
                role: SemanticsRole.alertDialog,
                namesRoute: true,
                scopesRoute: true,
                explicitChildNodes: true,
                label: CupertinoLocalizations.of(context).alertDialogLabel,
                child: _SlideTapRegion(
                  child: _DialogPanel(
                    actionsShareOfHeight: large ? 0.5 : null,
                    actionsMinHeight: 68,
                    sideBySide: true,
                    content: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 20 * textScale,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DefaultTextStyle(
                            style: style.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                              letterSpacing: -0.5,
                            ),
                            textAlign: TextAlign.center,
                            child: title,
                          ),
                          if (content != null) ...[
                            const SizedBox(height: 2),
                            DefaultTextStyle(
                              style: style.copyWith(
                                fontSize: 13,
                                height: 1.35,
                                letterSpacing: -0.2,
                              ),
                              textAlign: TextAlign.center,
                              child: content!,
                            ),
                          ],
                        ],
                      ),
                    ),
                    actions: [
                      for (final action in actions)
                        (child: action, onPressed: action.onPressed),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一格動作：[onPressed] 是 null 時按了沒有反應。
typedef TpDialogActionSlot = ({Widget child, VoidCallback? onPressed});

/// iOS 動作表的排列：動作一塊、取消自成一塊；顏色取自 App 色票。
class TpActionSheet extends StatelessWidget {
  const TpActionSheet({
    super.key,
    this.title,
    this.message,
    required this.actions,
    required this.cancelButton,
  });

  final Widget? title;
  final Widget? message;
  final List<TpDialogActionSlot> actions;
  final CupertinoActionSheetAction cancelButton;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final portrait = size.height >= size.width;
    final style = CupertinoTheme.of(context).textTheme.textStyle.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
      letterSpacing: 0,
    );
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, portrait ? 20 : 8, 8, 0),
        child: SizedBox(
          width: size.shortestSide - 16,
          child: Semantics(
            role: SemanticsRole.dialog,
            namesRoute: true,
            scopesRoute: true,
            explicitChildNodes: true,
            label: CupertinoLocalizations.of(context).alertDialogLabel,
            child: _SlideTapRegion(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: _DialogPanel(
                      actionsMinHeight: 84,
                      content: title == null && message == null
                          ? null
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 13.5,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 4,
                                children: [
                                  if (title != null)
                                    DefaultTextStyle(
                                      style: style.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                      textAlign: TextAlign.center,
                                      child: title!,
                                    ),
                                  if (message != null)
                                    DefaultTextStyle(
                                      style: title == null
                                          ? style.copyWith(
                                              fontWeight: FontWeight.w600,
                                            )
                                          : style,
                                      textAlign: TextAlign.center,
                                      child: message!,
                                    ),
                                ],
                              ),
                            ),
                      actions: actions,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRSuperellipse(
                    borderRadius: _cornerRadius,
                    child: _SlideTapTarget(
                      onPressed: cancelButton.onPressed,
                      child: cancelButton,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 內容在上、動作在下，各自可捲動；間隙露出的底色就是分隔線。
class _DialogPanel extends StatefulWidget {
  const _DialogPanel({
    required this.content,
    required this.actions,
    required this.actionsMinHeight,
    this.actionsShareOfHeight,
    this.sideBySide = false,
  });

  final Widget? content;
  final List<TpDialogActionSlot> actions;
  final double actionsMinHeight;
  final double? actionsShareOfHeight;
  final bool sideBySide;

  @override
  State<_DialogPanel> createState() => _DialogPanelState();
}

class _DialogPanelState extends State<_DialogPanel> {
  final _contentController = ScrollController();
  final _actionsController = ScrollController();

  @override
  void dispose() {
    _contentController.dispose();
    _actionsController.dispose();
    super.dispose();
  }

  Widget _scroll(ScrollController controller, Widget child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero),
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: CupertinoScrollbar(
        controller: controller,
        child: SingleChildScrollView(
          controller: controller,
          physics: const ClampingScrollPhysics(),
          child: child,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRSuperellipse(
      borderRadius: _cornerRadius,
      child: ColoredBox(
        color: scheme.outlineVariant,
        child: _PanelLayout(
          actionsMinHeight: widget.actionsMinHeight,
          actionsShareOfHeight: widget.actionsShareOfHeight,
          children: [
            if (widget.content != null)
              ColoredBox(
                color: scheme.surfaceContainerLow,
                child: _scroll(_contentController, widget.content!),
              ),
            if (widget.actions.isNotEmpty)
              _scroll(
                _actionsController,
                _ActionsLayout(
                  sideBySide: widget.sideBySide,
                  children: [
                    for (final action in widget.actions)
                      _SlideTapTarget(
                        onPressed: action.onPressed,
                        child: action.child,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 高度不夠時先保住動作的下限，其餘給內容；內容短則動作可用掉剩下的高度。
class _PanelLayout extends MultiChildRenderObjectWidget {
  const _PanelLayout({
    required this.actionsMinHeight,
    required this.actionsShareOfHeight,
    required super.children,
  });

  final double actionsMinHeight;
  final double? actionsShareOfHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPanelLayout(actionsMinHeight, actionsShareOfHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPanelLayout renderObject,
  ) => renderObject.update(actionsMinHeight, actionsShareOfHeight);
}

class _RenderPanelLayout extends RenderFlex {
  _RenderPanelLayout(this._actionsMinHeight, this._actionsShareOfHeight)
    : super(direction: Axis.vertical, mainAxisSize: MainAxisSize.min);

  double _actionsMinHeight;
  double? _actionsShareOfHeight;

  void update(double minHeight, double? share) {
    if (minHeight == _actionsMinHeight && share == _actionsShareOfHeight) {
      return;
    }
    _actionsMinHeight = minHeight;
    _actionsShareOfHeight = share;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final maxHeight = constraints.maxHeight;
    final actions = lastChild!;
    var top = 0.0;
    if (childCount == 2) {
      final share = _actionsShareOfHeight;
      final reserved = math.min(
        share == null ? _actionsMinHeight : maxHeight * share,
        actions.getMinIntrinsicHeight(width),
      );
      final content = firstChild!
        ..layout(
          BoxConstraints(
            minWidth: width,
            maxWidth: width,
            maxHeight: math.max(0, maxHeight - reserved - _dividerThickness),
          ),
          parentUsesSize: true,
        );
      (content.parentData! as FlexParentData).offset = Offset.zero;
      top = content.size.height + _dividerThickness;
    }
    actions.layout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(0, maxHeight - top),
      ),
      parentUsesSize: true,
    );
    (actions.parentData! as FlexParentData).offset = Offset(0, top);
    size = constraints.constrain(Size(width, top + actions.size.height));
  }
}

/// 剛好兩個動作而且都放得下半寬時並排，否則直排。
class _ActionsLayout extends MultiChildRenderObjectWidget {
  const _ActionsLayout({required this.sideBySide, required super.children});

  final bool sideBySide;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderActionsLayout(sideBySide)
        ..textDirection = Directionality.of(context);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderActionsLayout renderObject,
  ) => renderObject
    ..sideBySide = sideBySide
    ..textDirection = Directionality.of(context);
}

class _RenderActionsLayout extends RenderFlex {
  _RenderActionsLayout(this._sideBySide)
    : super(
        direction: Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _dividerThickness,
      );

  bool _sideBySide;
  set sideBySide(bool value) {
    if (value == _sideBySide) return;
    _sideBySide = value;
    markNeedsLayout();
  }

  double _slotWidth(double width) => (width - _dividerThickness) / 2;

  bool _fitsRow(double width) =>
      _sideBySide &&
      childCount == 2 &&
      [firstChild!, lastChild!].every(
        (child) =>
            child.getMaxIntrinsicWidth(double.infinity) <= _slotWidth(width),
      );

  double _rowHeight(double width) => math.max(
    firstChild!.getMinIntrinsicHeight(_slotWidth(width)),
    lastChild!.getMinIntrinsicHeight(_slotWidth(width)),
  );

  @override
  double computeMinIntrinsicHeight(double width) => _fitsRow(width)
      ? _rowHeight(width)
      : super.computeMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _fitsRow(width)
      ? _rowHeight(width)
      : super.computeMaxIntrinsicHeight(width);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (!_fitsRow(width)) {
      super.performLayout();
      return;
    }
    final slot = Size(_slotWidth(width), _rowHeight(width));
    final farSide = Offset(slot.width + _dividerThickness, 0);
    final leftToRight = textDirection != TextDirection.rtl;
    for (final (child, offset) in [
      (firstChild!, leftToRight ? Offset.zero : farSide),
      (lastChild!, leftToRight ? farSide : Offset.zero),
    ]) {
      child.layout(BoxConstraints.tight(slot));
      (child.parentData! as FlexParentData).offset = offset;
    }
    size = Size(width, slot.height);
  }
}

/// 一格動作的底色與按下狀態；手勢由外層的 [_SlideTapRegion] 統一處理。
class _SlideTapTarget extends StatefulWidget {
  const _SlideTapTarget({required this.onPressed, required this.child});

  final VoidCallback? onPressed;
  final Widget child;

  @override
  State<_SlideTapTarget> createState() => _SlideTapTargetState();
}

class _SlideTapTargetState extends State<_SlideTapTarget> {
  bool _pressed = false;

  void setPressed({required bool pressed}) {
    if (mounted && pressed != _pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MetaData(
      metaData: this,
      child: MergeSemantics(
        child: ColoredBox(
          color: _pressed
              ? scheme.surfaceContainerHigh
              : scheme.surfaceContainerLow,
          child: widget.child,
        ),
      ),
    );
  }
}

/// iOS 的「按住後滑到另一個動作再放開」：放開時手指在哪一格就執行哪一格。
class _SlideTapRegion extends StatefulWidget {
  const _SlideTapRegion({required this.child});

  final Widget child;

  @override
  State<_SlideTapRegion> createState() => _SlideTapRegionState();
}

class _SlideTapRegionState extends State<_SlideTapRegion> {
  _SlideTapTargetState? _target;

  _SlideTapTargetState? _targetAt(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      if (entry.target case RenderMetaData(
        metaData: final _SlideTapTargetState target,
      ) when target.widget.onPressed != null) {
        return target;
      }
    }
    return null;
  }

  void _moveTo(Offset position, {bool initial = false}) {
    final next = _targetAt(position);
    if (next == _target) return;
    _target?.setPressed(pressed: false);
    _target = next?..setPressed(pressed: true);
    if (next != null && !initial) HapticFeedback.selectionClick();
  }

  void _cancel() {
    _target?.setPressed(pressed: false);
    _target = null;
  }

  void _release(Offset position) {
    _moveTo(position);
    final target = _target;
    _cancel();
    target?.widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: {
      _SlideTapRecognizer:
          GestureRecognizerFactoryWithHandlers<_SlideTapRecognizer>(
            () => _SlideTapRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..onDown = ((details) =>
                  _moveTo(details.globalPosition, initial: true))
              ..onSlide = _moveTo
              ..onRelease = _release
              ..onCancel = _cancel,
          ),
    },
    child: widget.child,
  );
}

/// 用垂直拖曳與內容的捲動競爭：先開始捲動就取消按下，沒捲動則放開時算一次點擊。
class _SlideTapRecognizer extends VerticalDragGestureRecognizer {
  _SlideTapRecognizer({super.debugOwner}) {
    dragStartBehavior = DragStartBehavior.down;
  }

  ValueSetter<Offset>? onSlide;
  ValueSetter<Offset>? onRelease;
  int? _pointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointer ??= event.pointer;
    super.addAllowedPointer(event);
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pointer) _pointer = null;
    super.rejectGesture(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer == _pointer) {
      switch (event) {
        case PointerMoveEvent(:final position):
          onSlide?.call(position);
        case PointerUpEvent(:final pointer, :final position):
          // 不呼叫 super：它會判定手勢落敗，短按就收不到。
          stopTrackingPointer(pointer);
          _pointer = null;
          onRelease?.call(position);
          return;
        case PointerCancelEvent():
          _pointer = null;
      }
    }
    super.handleEvent(event);
  }

  @override
  String get debugDescription => 'dialog slide tap';
}
