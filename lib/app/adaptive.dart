/// 全平台共用 Apple HIG 產品語意的 UI helper。
///
/// 僅系統整合與平台原生能力可分流；日期、確認、動作選單、搜尋與通知
/// 在所有平台維持同一套互動契約。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../models/display_format.dart';
import '../theme/tokens.dart';
import '../ui/tp_action_item.dart';
import '../ui/tp_app_bar.dart';
import '../ui/tp_dialog.dart';
import '../ui/tp_glass_surface.dart';
import 'right_pane.dart';

/// 全 App 的鍵盤收合規則：點欄位外或拖曳任何 scroll view 都只移除焦點。
/// [TextFieldTapRegion] 內的附屬控制仍由 Flutter 排除在 outside tap 之外。
class AppKeyboardDismissRegion extends StatelessWidget {
  const AppKeyboardDismissRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {
        EditableTextTapOutsideIntent:
            CallbackAction<EditableTextTapOutsideIntent>(
              onInvoke: (intent) {
                intent.focusNode.unfocus();
                return null;
              },
            ),
      },
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (notification) {
          if (notification.dragDetails != null) {
            FocusManager.instance.primaryFocus?.unfocus();
          }
          return false;
        },
        child: child,
      ),
    );
  }
}

/// 使用 HIG sheet 與 calendar；取消時不回寫，日期範圍外無法選取。
Future<DateTime?> showAppDatePicker(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  var selected = initialDate;
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (sheetContext) => Material(
      color: Theme.of(sheetContext).colorScheme.surface,
      child: SafeArea(
        top: false,
        // 高度不寫死：CalendarDatePicker 自己宣告 6 週的高度，固定 410 會把它擠壓、
        // 最後一週被下緣裁掉（A16）。文字放大時內容超出螢幕就改成可捲動。
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PickerToolbar(
                onDone: () => Navigator.of(sheetContext).pop(selected),
              ),
              MediaQuery.removePadding(
                context: sheetContext,
                removeTop: true,
                child: CalendarDatePicker(
                  initialDate: initialDate,
                  firstDate: firstDate,
                  lastDate: lastDate,
                  onDateChanged: (value) => selected = value,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 以裝置 locale 顯示完整日期；資料層仍維持 date-only wire format。
String formatAppFullDate(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatFullDate(date);

/// 以裝置 locale 的日期加 24 小時制時間顯示。
String formatAppDateTime(BuildContext context, DateTime dateTime) =>
    '${formatAppFullDate(context, dateTime)} '
    '${formatClock(dateTime.hour, dateTime.minute)}';

/// 全平台使用符合 iOS HIG 的底部 time wheel，固定五分鐘間隔。
///
/// 只剩「筆記日期時間」這種先選日期再選時間的串接流程還用它；表單裡的單一時間
/// 欄位一律走 `TpCompactTimeField` 就地展開。
///
/// **輪盤位置 round 到五分鐘，但不得靜默竄改既有值。** `minuteInterval` 會
/// assert 初始分鐘是倍數，所以輪盤一定要停在倍數上；但那是「輪盤停在哪」，不是
/// 使用者的選擇。`selected` 因此以**原值**起頭，只有輪盤真的回報變更才覆蓋 ——
/// 沒滾動就按完成，`10:07` 仍是 `10:07`。
Future<TimeOfDay?> showAppTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
}) async {
  final pickerInitialTime = TimeOfDay(
    hour: initialTime.hour,
    minute: initialTime.minute - initialTime.minute % 5,
  );
  var selected = initialTime;
  return showCupertinoModalPopup<TimeOfDay>(
    context: context,
    builder: (sheetContext) => Material(
      color: Theme.of(sheetContext).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 300,
          child: Column(
            children: [
              _PickerToolbar(
                onDone: () => Navigator.of(sheetContext).pop(selected),
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  minuteInterval: 5,
                  use24hFormat: true,
                  initialDateTime: DateTime(
                    2000,
                    1,
                    1,
                    pickerInitialTime.hour,
                    pickerInitialTime.minute,
                  ),
                  onDateTimeChanged: (value) => selected = TimeOfDay(
                    hour: value.hour,
                    minute: value.minute,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PickerToolbar extends StatelessWidget {
  const _PickerToolbar({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s5),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TpToolbarTextButton(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        TpToolbarDoneButton(onPressed: onDone),
      ],
    ),
  );
}

/// 確認框破壞性動作的文字樣式：Tripline 破壞性紅（#551）。
///
/// Cupertino 的 `isDestructiveAction` 在 alert 上固定畫 systemRed（淺色對白底
/// 約 3.0～3.4:1），顏色來源在套件內、不吃 Theme；以 child 的 style 覆寫，
/// 保留 `isDestructiveAction` 的語意與 adaptive 結構。
TextStyle tpDestructiveActionStyle(BuildContext context) =>
    TextStyle(color: Theme.of(context).colorScheme.error);

/// 顯示 HIG「確認 / 取消」對話框,回傳使用者是否確認。
///
/// 使用者關閉(點外部/返回)視同取消,回傳 `false`。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool isDestructive = false,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialogContext) => TpAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: isDestructive,
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        CupertinoDialogAction(
          isDestructiveAction: isDestructive,
          isDefaultAction: !isDestructive,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            confirmLabel,
            style: isDestructive
                ? tpDestructiveActionStyle(dialogContext)
                : null,
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 破壞性動作的確認來源 —— 決定確認要出 action sheet 還是 alert。
///
/// HIG `pull-down-buttons`:「When people choose a destructive action, the
/// system displays an action sheet (iOS) or popover (iPadOS)... Because an
/// action sheet appears in a different location from the menu and requires
/// deliberate dismissal, it can help people avoid losing data by mistake.」
///
/// 這條只約束**從選單選中**的破壞性動作。`action-sheets` 頁明文承認 alert
/// 一樣可以確認破壞性動作(「Although an alert can also help people confirm
/// or cancel an action that has destructive consequences...」),所以右滑刪除
/// 這類非選單來源維持 alert 仍然合規。
enum TpDestructiveConfirmSource {
  /// 從 [TpMoreMenuButton] 選單選中 —— 確認走 action sheet。
  menu,

  /// 直接觸發(右滑刪除、列上的按鈕)—— 確認走 alert。
  direct,
}

/// 破壞性動作的確認,依 [source] 與 size class 選擇確認界面。
///
/// action sheet 只放一個破壞性動作加取消 —— 內容保持一屏,避免 `action-sheets`
/// 頁禁止的捲動(截行規則見 [showAppActionSheet])。
///
/// regular size class 不走 action sheet:HIG `action-sheets` 說 iPadOS 要以
/// popover 呈現、錨在觸發的控制項上,而 `showCupertinoModalPopup` 只會貼在
/// 螢幕底部,在 iPad 上是橫跨整個寬度的一條 —— 比 alert 更不像原生。
///
/// **已知限制**:這裡回退到 alert,不是真正的 popover。要畫 popover 需要選單
/// 觸發鈕的 anchor rect,而 `TpMoreMenuButton.onSelected` 只回傳選中的值、
/// 不帶錨點,補上得改動所有選單呼叫端的簽章。alert 至少滿足 HIG 要求 action
/// sheet 的理由(出現在與選單不同的位置、需要刻意關閉),且 `action-sheets`
/// 頁明文允許 alert 確認破壞性動作。
Future<bool> showAppDestructiveConfirm(
  BuildContext context, {
  required TpDestructiveConfirmSource source,
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = '取消',
}) async {
  if (source == TpDestructiveConfirmSource.direct ||
      appIsRegularSizeClass(context)) {
    return showAppConfirm(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      isDestructive: true,
    );
  }
  final confirmed = await showAppActionSheet<bool>(
    context,
    title: title,
    message: message,
    actions: [
      TpActionItem(
        value: true,
        label: confirmLabel,
        role: TpActionRole.destructive,
      ),
    ],
    cancelLabel: cancelLabel,
  );
  return confirmed ?? false;
}

/// 顯示只有單一確認動作的 HIG 提示對話框。
Future<void> showAppAlert(
  BuildContext context, {
  required String title,
  required String message,
  String actionLabel = '好',
  Key? key,
}) {
  return showCupertinoDialog<void>(
    context: context,
    builder: (dialogContext) => TpAlertDialog(
      key: key,
      title: Text(title),
      content: Text(message),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(actionLabel),
        ),
      ],
    ),
  );
}

/// action sheet 抬頭的行數上限 —— HIG `action-sheets`「Avoid letting an action
/// sheet scroll」的守門手段。
///
/// 呼叫端會把使用者可控的內容插進抬頭(共編成員的 email、分享連結的標籤都在
/// title,停留點名稱在 message),不設上限的話最大 Dynamic Type 下會撐爆一屏。
///
/// 這組數字是量出來的,不是估的:螢幕 375×667(iOS 16 最小支援尺寸)、
/// Dynamic Type 3.2×(AX5)時,title 3 行 + message 4 行的 sheet 高 563.5pt,
/// 不捲動;同樣內容不截行則實測會捲動。正常字級下這兩個上限碰不到 —— 66 字元的
/// email 在 375pt 寬只佔 3 行。
const _kActionSheetTitleMaxLines = 3;
const _kActionSheetMessageMaxLines = 4;

/// 顯示 HIG 動作選單,回傳使用者選擇的動作值(取消回傳 `null`)。
///
/// 項目不畫字符 —— HIG action sheet 的項目只有標題。[TpActionItem.icon] 因此
/// 留空即可。
Future<T?> showAppActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<TpActionItem<T>> actions,
  String cancelLabel = '取消',
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (sheetContext) => TpActionSheet(
      title: title == null
          ? null
          : Text(
              title,
              maxLines: _kActionSheetTitleMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
      message: message == null
          ? null
          : Text(
              message,
              maxLines: _kActionSheetMessageMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
      actions: [
        for (final action in actions)
          if (action.enabled)
            (
              onPressed: () => Navigator.of(sheetContext).pop(action.value),
              child: CupertinoActionSheetAction(
                isDestructiveAction: action.role == TpActionRole.destructive,
                onPressed: () => Navigator.of(sheetContext).pop(action.value),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (action.selected) ...[
                      const Icon(CupertinoIcons.check_mark, size: 18),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        action.label,
                        // Cupertino 預設畫 systemRed（淺色對白底 3.55:1），
                        // 改用 Tripline 的高對比 error 色（#469）。
                        style: action.role == TpActionRole.destructive
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            (
              onPressed: null,
              child: Semantics(
                button: true,
                enabled: false,
                label: action.label,
                child: ExcludeSemantics(
                  child: CupertinoActionSheetAction(
                    onPressed: () {},
                    child: Opacity(opacity: 0.45, child: Text(action.label)),
                  ),
                ),
              ),
            ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(sheetContext).pop(),
        child: Text(cancelLabel),
      ),
    ),
  );
}

class AppSheetFormController extends ChangeNotifier {
  Future<bool> Function()? _submit;
  Future<void> Function()? _requestSubmit;
  bool _dirty = false;
  bool _canSubmit = false;
  bool _submitting = false;
  Widget? _headerOverride;
  VoidCallback? _onBlockedSubmit;

  /// 表單內推進子頁時，用子頁自己的標題列取代 sheet 標題列（null 即還原）。
  Widget? get headerOverride => _headerOverride;
  set headerOverride(Widget? value) {
    _headerOverride = value;
    notifyListeners();
  }

  /// 「加入」停用時仍被按下要做什麼（例如標出缺漏欄位）；null 就單純按不下。
  /// 外觀與語意維持停用，只是不吞掉這次點擊。
  set onBlockedSubmit(VoidCallback? value) => _onBlockedSubmit = value;

  bool get isDirty => _dirty;
  bool get canSubmit => _canSubmit && !_submitting && _submit != null;
  bool get isSubmitting => _submitting;

  void attach(Future<bool> Function() submit) {
    _submit = submit;
    notifyListeners();
  }

  void update({bool? dirty, bool? canSubmit, bool? submitting}) {
    _dirty = dirty ?? _dirty;
    _canSubmit = canSubmit ?? _canSubmit;
    _submitting = submitting ?? _submitting;
    notifyListeners();
  }

  Future<bool> submit() async {
    final callback = _submit;
    if (!canSubmit || callback == null) return false;
    update(submitting: true);
    try {
      return await callback();
    } finally {
      update(submitting: false);
    }
  }

  /// 讓鍵盤提交與 toolbar 按鈕走同一條完成流程。
  Future<void> requestSubmit() =>
      _requestSubmit?.call() ?? Future<void>.value();
}

/// Connects a routed form's explicit Cancel action to the shared dirty guard.
class AppUnsavedChangesController {
  Future<void> Function()? _requestPop;
  Future<void> Function()? _discard;

  Future<void> requestPop() => _requestPop?.call() ?? Future<void>.value();

  /// 使用者已同意捨棄：不再詢問，直接離開。
  Future<void> discard() => _discard?.call() ?? Future<void>.value();
}

/// Protects routed task pages from losing edits through Cancel or system Back.
class AppUnsavedChangesGuard extends StatefulWidget {
  const AppUnsavedChangesGuard({
    super.key,
    required this.controller,
    required this.hasChanges,
    this.dismissalEnabled = true,
    this.onAskDiscard,
    required this.child,
  });

  final AppUnsavedChangesController controller;
  final bool hasChanges;
  final bool dismissalEnabled;

  /// 自己呈現捨棄詢問（例如從 ✕ 展開的選單），同意後呼叫
  /// [AppUnsavedChangesController.discard]；省略時用共用確認框。
  final VoidCallback? onAskDiscard;
  final Widget child;

  @override
  State<AppUnsavedChangesGuard> createState() => _AppUnsavedChangesGuardState();
}

class _AppUnsavedChangesGuardState extends State<AppUnsavedChangesGuard>
    implements AppRightPaneGuard {
  bool _allowPop = false;
  Future<void>? _requestPopInFlight;
  AppRightPaneController? _rightPane;

  @override
  void initState() {
    super.initState();
    _attach(widget.controller);
    _rightPane = AppRightPane.contentOf(context)?..registerGuard(this);
  }

  void _attach(AppUnsavedChangesController controller) {
    controller._requestPop = _requestPop;
    controller._discard = _discardAndPop;
  }

  void _detach(AppUnsavedChangesController controller) {
    controller._requestPop = null;
    controller._discard = null;
  }

  @override
  void didUpdateWidget(covariant AppUnsavedChangesGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach(oldWidget.controller);
      _attach(widget.controller);
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _rightPane?.unregisterGuard(this);
    super.dispose();
  }

  Future<void> _requestPop() => _requestPopInFlight ??= _performRequestPop()
      .whenComplete(() => _requestPopInFlight = null);

  Future<bool> _confirmDiscard() => showAppDestructiveConfirm(
    context,
    source: TpDestructiveConfirmSource.direct,
    title: '捨棄未儲存的變更？',
    message: '離開後，本次修改不會保留。',
    confirmLabel: '捨棄',
  );

  @override
  Future<bool> confirmLeave() async {
    if (!mounted || _allowPop) return true;
    if (!widget.dismissalEnabled) return false;
    return !widget.hasChanges || await _confirmDiscard();
  }

  Future<void> _performRequestPop() async {
    if (!widget.dismissalEnabled) return;
    if (!widget.hasChanges) {
      await _popOrCloseSheet();
      return;
    }
    if (widget.onAskDiscard case final ask?) {
      ask();
      return;
    }
    final discard = await _confirmDiscard();
    if (!mounted || !discard) return;
    await _discardAndPop();
  }

  Future<void> _discardAndPop() async {
    setState(() => _allowPop = true);
    // 等 PopScope 重建並更新 canPop，再返回真正 push 的內層子頁。
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _popOrCloseSheet();
  }

  Future<void> _popOrCloseSheet() async {
    final navigator = Navigator.of(context);
    final sheetScope = TpLargeSheetNavigationScope.maybeOf(context);
    if (sheetScope != null &&
        (identical(navigator, Navigator.of(context, rootNavigator: true)) ||
            !navigator.canPop())) {
      sheetScope.onClose();
      return;
    }
    await navigator.maybePop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.dismissalEnabled && (_allowPop || !widget.hasChanges),
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) unawaited(_requestPop());
    },
    child: widget.child,
  );
}

typedef _AppSheetBuilder<T> =
    Widget Function(
      BuildContext context,
      Future<void> Function([T? result]) close,
    );

/// compact sheet 的 large 停留高度：狀態列之下留與浮動 header 同一道溝槽，
/// 而非套件寫死的 90pt；由實際 safe area 推導，旋轉與不同機型自然跟著變。
double appSheetLargeHeight(BuildContext context) =>
    MediaQuery.sizeOf(context).height -
    (MediaQuery.paddingOf(context).top + TpSpacing.s2);

Future<T?> _showAppSheet<T>({
  required BuildContext context,
  required _AppSheetBuilder<T> builder,
  required GlassSheetState initialState,
  required bool resizable,
  Future<bool> Function()? canDismiss,
  Future<bool> Function()? onSystemBack,
}) {
  final controller = GlassModalSheetController();
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.38),
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutQuart),
              ),
          child: child,
        ),
    pageBuilder: (dialogContext, animation, secondaryAnimation) =>
        _ThemeAwareAppSheet<T>(
          controller: controller,
          initialState: initialState,
          resizable: resizable,
          canDismiss: canDismiss,
          onSystemBack: onSystemBack,
          onClosed: (value) =>
              Navigator.of(dialogContext, rootNavigator: true).pop(value),
          builder: builder,
        ),
  );
}

Widget _withEscapeDismiss(Widget child, Future<void> Function() onEscape) =>
    Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent ||
            event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        unawaited(onEscape());
        return KeyEventResult.handled;
      },
      child: child,
    );

class _ThemeAwareAppSheet<T> extends StatefulWidget {
  const _ThemeAwareAppSheet({
    required this.controller,
    required this.initialState,
    required this.resizable,
    required this.canDismiss,
    required this.onSystemBack,
    required this.onClosed,
    required this.builder,
  });

  final GlassModalSheetController controller;
  final GlassSheetState initialState;
  final bool resizable;
  final Future<bool> Function()? canDismiss;
  final Future<bool> Function()? onSystemBack;
  final ValueChanged<T?> onClosed;
  final _AppSheetBuilder<T> builder;

  @override
  State<_ThemeAwareAppSheet<T>> createState() => _ThemeAwareAppSheetState<T>();
}

class _ThemeAwareAppSheetState<T> extends State<_ThemeAwareAppSheet<T>> {
  bool _isClosing = false;
  bool _checkingDismiss = false;
  bool _handlingSystemBack = false;
  Widget? _sheet;
  Listenable? _sheetProgress;
  bool _reduceMotion = false;
  bool _finishingSnap = false;
  Size? _sheetSize;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sheetProgress = widget.controller.progressListenable;
      _sheetProgress?.addListener(_finishReducedMotionSnap);
    });
  }

  void _finishReducedMotionSnap() {
    // Ticker 在 transientCallbacks 更新；直接拖曳及 Flutter 的 pointer
    // resampling（timer／post-frame）不在這個階段，不介入套件的手勢判斷。
    if (!_reduceMotion ||
        _finishingSnap ||
        SchedulerBinding.instance.schedulerPhase !=
            SchedulerPhase.transientCallbacks) {
      return;
    }
    _finishingSnap = true;
    try {
      widget.controller.snapToState(
        widget.controller.currentState,
        animate: false,
      );
    } finally {
      _finishingSnap = false;
    }
  }

  @override
  void dispose() {
    _sheetProgress?.removeListener(_finishReducedMotionSnap);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final size = MediaQuery.sizeOf(context);
    if (_reduceMotion && _sheetSize != null && _sheetSize != size) {
      // Metrics 通知可能早於 MediaQuery 更新；以新尺寸讓套件重取同一目標，
      // 避免第一個 Ticker frame 沿用舊尺寸的停留位置。
      widget.controller.snapToState(
        widget.controller.currentState,
        animate: false,
      );
    }
    _sheetSize = size;
    // 保留同一個 child widget identity，避免系統外觀變更時重建 dialog page
    // 而把 sheet 內部 Navigator 的子頁退回帳號首頁。
    _sheet ??= widget.builder(context, _requestClose);
  }

  Future<void> _requestClose([T? result]) async {
    if (_isClosing || _checkingDismiss) return;
    _checkingDismiss = true;
    final allowed = await (widget.canDismiss?.call() ?? Future.value(true));
    _checkingDismiss = false;
    if (!mounted || !allowed) {
      widget.controller.snapToState(widget.initialState);
      return;
    }
    setState(() => _isClosing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    widget.onClosed(result);
  }

  Future<void> _handleSystemBack([T? result]) async {
    if (_isClosing || _handlingSystemBack) return;
    _handlingSystemBack = true;
    final handled = await (widget.onSystemBack?.call() ?? Future.value(false));
    _handlingSystemBack = false;
    if (!mounted || handled) return;
    await _requestClose(result);
  }

  @override
  Widget build(BuildContext context) {
    // 必須在 build 內依賴 Theme；系統外觀變更後 sheet 材質與內容才會同幀更新。
    final packageDefaults = GlassModalSheetScaffold(
      body: const SizedBox.shrink(),
      sheet: const SizedBox.shrink(),
    );
    final quality = tpGlassQuality(context);
    final surface = Theme.of(context).colorScheme.surface;
    return _withEscapeDismiss(
      PopScope<T>(
        canPop: _isClosing,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_handleSystemBack(result));
        },
        child: GlassModalSheetScaffold(
          controller: widget.controller,
          body: const SizedBox.expand(),
          sheet: _sheet!,
          initialState: widget.initialState,
          fullSize: appSheetLargeHeight(context),
          // 固定 sheet 只提供一個 detent；同位置的 medium/large 會讓 1.x
          // 永遠視為尚未展開，阻止內容向上捲動。
          detents: widget.resizable
              ? const {GlassSheetDetent.medium, GlassSheetDetent.large}
              : const {GlassSheetDetent.large},
          settings: tpSheetGlassSettings(context),
          expandedColor: surface,
          quality: quality,
          padding: EdgeInsets.zero,
          interactionScale: _reduceMotion
              ? 1
              : packageDefaults.interactionScale,
          stretch: _reduceMotion ? 0 : packageDefaults.stretch,
          showDragIndicator: widget.resizable,
          onStateChanged: (state) {
            if (state == GlassSheetState.hidden) {
              widget.controller.snapToState(
                widget.initialState,
                animate: false,
              );
              // 拖曳／外點與系統返回共用內層導覽保護；明確 Close 仍關閉整個乾淨 sheet。
              unawaited(_handleSystemBack());
            }
          },
        ),
      ),
      _handleSystemBack,
    );
  }
}

Future<T?> showAppSelectionSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext, ValueChanged<T>) builder,
  ValueListenable<bool>? dismissalLocked,
  ValueListenable<bool>? hasUnsavedChanges,
}) {
  return _showAppSheet<T>(
    context: context,
    initialState: GlassSheetState.full,
    resizable: false,
    canDismiss: dismissalLocked == null && hasUnsavedChanges == null
        ? null
        : () async {
            if (dismissalLocked?.value ?? false) return false;
            if (!(hasUnsavedChanges?.value ?? false)) return true;
            return showAppDestructiveConfirm(
              context,
              source: TpDestructiveConfirmSource.direct,
              title: '捨棄未儲存的變更？',
              message: '離開後，本次修改不會保留。',
              confirmLabel: '捨棄',
            );
          },
    builder: (sheetContext, close) => Material(
      color: Colors.transparent,
      child: Column(
        children: [
          TpSheetHeader(
            title: title,
            leading: dismissalLocked == null
                ? TpToolbarGlassButton(
                    key: const ValueKey('app-selection-cancel'),
                    tooltip: '取消',
                    onPressed: () => unawaited(close()),
                    child: const Icon(CupertinoIcons.xmark, size: 19),
                  )
                : AnimatedBuilder(
                    animation: dismissalLocked,
                    builder: (_, _) => TpToolbarGlassButton(
                      key: const ValueKey('app-selection-cancel'),
                      tooltip: '取消',
                      onPressed: dismissalLocked.value
                          ? null
                          : () => unawaited(close()),
                      child: const Icon(CupertinoIcons.xmark, size: 19),
                    ),
                  ),
          ),
          Expanded(
            child: builder(sheetContext, (value) => unawaited(close(value))),
          ),
        ],
      ),
    ),
  );
}

/// 全 App 判定 regular size class(iPad、大螢幕)的**唯一**規則。
///
/// 門檻沿用 [showAppContentSheet] 原本就在用的那一組,不另訂新的寬度;需要依
/// size class 分流的地方一律呼叫這裡,不要各自量 `MediaQuery`。
bool appIsRegularSizeClass(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 720 && size.height >= 700;
}

Future<T?> showAppContentSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final sheetNavigatorKey = GlobalKey<NavigatorState>();
  if (appIsRegularSizeClass(context)) {
    return showDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (dialogContext) => _RegularAppSheet<T>(
        navigatorKey: sheetNavigatorKey,
        dismissible: dismissible,
        onClosed: (value) =>
            Navigator.of(dialogContext, rootNavigator: true).pop(value),
        builder: (_, close) => _AppContentSheet<T>(
          title: title,
          contentBuilder: builder,
          onClose: close,
          navigatorKey: sheetNavigatorKey,
          dismissible: dismissible,
        ),
      ),
    );
  }
  return _showAppSheet<T>(
    context: context,
    initialState: GlassSheetState.full,
    resizable: false,
    onSystemBack: () async {
      final navigator = sheetNavigatorKey.currentState;
      if (navigator != null && await navigator.maybePop()) return true;
      return !dismissible;
    },
    builder: (sheetContext, close) => _AppContentSheet<T>(
      title: title,
      contentBuilder: builder,
      onClose: close,
      navigatorKey: sheetNavigatorKey,
      dismissible: dismissible,
    ),
  );
}

/// 往下滑超過這個距離就視為要關閉置中視窗。
const _kSwipeDismissDistance = 100.0;
const _kSwipeDismissVelocity = 700.0;

class _RegularAppSheet<T> extends StatefulWidget {
  const _RegularAppSheet({
    required this.navigatorKey,
    required this.onClosed,
    required this.builder,
    this.dismissible = true,
    this.swipeToDismiss = false,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final ValueChanged<T?> onClosed;
  final _AppSheetBuilder<T> builder;
  final bool dismissible;
  final bool swipeToDismiss;

  @override
  State<_RegularAppSheet<T>> createState() => _RegularAppSheetState<T>();
}

class _RegularAppSheetState<T> extends State<_RegularAppSheet<T>> {
  bool _closing = false;
  bool _handlingBack = false;
  bool _dragging = false;
  double _dragOffset = 0;
  double _overscroll = 0;

  Future<void> _close([T? result]) async {
    if (_closing) return;
    setState(() => _closing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    widget.onClosed(result);
  }

  Future<void> _handleBack([T? result]) async {
    if (_closing || _handlingBack) return;
    _handlingBack = true;
    final handled = await widget.navigatorKey.currentState?.maybePop() ?? false;
    _handlingBack = false;
    if (!mounted || handled || !widget.dismissible) return;
    await _close(result);
  }

  void _endDrag(double velocity) {
    final dismiss =
        _dragOffset > _kSwipeDismissDistance ||
        (_dragOffset > 0 && velocity > _kSwipeDismissVelocity);
    setState(() {
      _dragging = false;
      _dragOffset = 0;
    });
    if (dismiss) unawaited(_handleBack());
  }

  /// 清單已在頂端時繼續往下拉，放手後視同往下滑關閉。
  bool _trackOverscroll(ScrollUpdateNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification.dragDetails != null) {
      _overscroll =
          notification.metrics.minScrollExtent - notification.metrics.pixels;
      return false;
    }
    final released = _overscroll;
    _overscroll = 0;
    if (released > _kSwipeDismissDistance) unawaited(_handleBack());
    return false;
  }

  Widget _swipeable(Widget child) => GestureDetector(
    onVerticalDragStart: (_) => setState(() => _dragging = true),
    onVerticalDragUpdate: (details) => setState(
      () => _dragOffset = math.max(0, _dragOffset + details.delta.dy),
    ),
    onVerticalDragEnd: (details) => _endDrag(details.primaryVelocity ?? 0),
    onVerticalDragCancel: () => _endDrag(0),
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: _trackOverscroll,
      child: AnimatedContainer(
        duration: _dragging
            ? Duration.zero
            : TpMotion.resolve(context, TpMotion.normal),
        curve: TpMotion.appleEase,
        transform: Matrix4.translationValues(0, _dragOffset, 0),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final window = SizedBox(
      key: const ValueKey('app-regular-content-sheet'),
      width: 560,
      height: 720,
      child: GlassContainer(
        useOwnLayer: true,
        shape: const LiquidRoundedSuperellipse(borderRadius: TpRadius.hero),
        clipBehavior: Clip.antiAlias,
        settings: tpSheetGlassSettings(context),
        quality: tpGlassQuality(context),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: widget.builder(context, _close),
        ),
      ),
    );
    return _withEscapeDismiss(
      PopScope<T>(
        canPop: _closing,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_handleBack(result));
        },
        child: Dialog(
          insetPadding: const EdgeInsets.all(TpSpacing.s4),
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: widget.swipeToDismiss ? _swipeable(window) : window,
          ),
        ),
      ),
      _handleBack,
    );
  }
}

/// 建立與編輯用的視窗：手機從底部升起，iPad 置中，都能往下滑關閉。
/// 內容用 `AppFormPage`，下一步用 `pushAppFormStep` 推入同一個視窗。
Future<T?> showAppTaskSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => Navigator.of(
  context,
  rootNavigator: true,
).push<T>(_AppTaskSheetRoute<T>(context: context, builder: builder));

/// 有網址的建立與編輯視窗，疊在目前頁面上；直接開網址而底下沒有頁面時，
/// 關閉後改到 [fallbackLocation]。
class AppTaskSheetPage<T> extends Page<T> {
  const AppTaskSheetPage({
    super.key,
    required this.fallbackLocation,
    required this.child,
  });

  final String fallbackLocation;
  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => _AppTaskSheetRoute<T>(
    context: context,
    settings: this,
    fallbackLocation: fallbackLocation,
    builder: (_) => child,
  );
}

class _AppTaskSheetRoute<T> extends RawDialogRoute<T> {
  _AppTaskSheetRoute({
    required BuildContext context,
    required WidgetBuilder builder,
    String? fallbackLocation,
    super.settings,
  }) : super(
         barrierDismissible: false,
         barrierLabel: MaterialLocalizations.of(
           context,
         ).modalBarrierDismissLabel,
         barrierColor: Colors.black.withValues(alpha: 0.38),
         transitionDuration: MediaQuery.disableAnimationsOf(context)
             ? Duration.zero
             : const Duration(milliseconds: 300),
         transitionBuilder: (context, animation, _, child) {
           final curved = CurvedAnimation(
             parent: animation,
             curve: Curves.easeOutQuart,
           );
           return appIsRegularSizeClass(context)
               ? FadeTransition(opacity: curved, child: child)
               : SlideTransition(
                   position: Tween(
                     begin: const Offset(0, 1),
                     end: Offset.zero,
                   ).animate(curved),
                   child: child,
                 );
         },
         pageBuilder: (_, _, _) => _AppTaskSheet<T>(
           contentBuilder: builder,
           fallbackLocation: fallbackLocation,
         ),
       );
}

class _AppTaskSheet<T> extends StatefulWidget {
  const _AppTaskSheet({
    required this.contentBuilder,
    required this.fallbackLocation,
  });

  final WidgetBuilder contentBuilder;
  final String? fallbackLocation;

  @override
  State<_AppTaskSheet<T>> createState() => _AppTaskSheetState<T>();
}

class _AppTaskSheetState<T> extends State<_AppTaskSheet<T>> {
  /// 兩種視窗共用同一個 Navigator，旋轉或調整分割畫面換版面時保留輸入。
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _controller = GlassModalSheetController();

  void _closed(T? value) {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop() || widget.fallbackLocation == null) {
      navigator.pop(value);
    } else {
      context.go(widget.fallbackLocation!);
    }
  }

  Widget _content(
    BuildContext context,
    Future<void> Function([T? result]) close,
  ) => _AppScreenSheet<T>(
    contentBuilder: widget.contentBuilder,
    onClose: close,
    navigatorKey: _navigatorKey,
  );

  @override
  Widget build(BuildContext context) {
    final sheet = appIsRegularSizeClass(context)
        ? _RegularAppSheet<T>(
            navigatorKey: _navigatorKey,
            onClosed: _closed,
            swipeToDismiss: true,
            builder: (context, close) => MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: _content(context, close),
            ),
          )
        : _ThemeAwareAppSheet<T>(
            controller: _controller,
            initialState: GlassSheetState.full,
            resizable: false,
            canDismiss: null,
            onSystemBack: () async =>
                await _navigatorKey.currentState?.maybePop() ?? false,
            onClosed: _closed,
            builder: _content,
          );
    if (!(ModalRoute.of(context)?.isFirst ?? false)) return sheet;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: sheet,
    );
  }
}

Future<T?> showAppScreenSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final sheetNavigatorKey = GlobalKey<NavigatorState>();
  return _showAppSheet<T>(
    context: context,
    initialState: GlassSheetState.full,
    resizable: false,
    onSystemBack: () async {
      final navigator = sheetNavigatorKey.currentState;
      if (navigator == null) return false;
      return navigator.maybePop();
    },
    builder: (sheetContext, close) => _AppScreenSheet<T>(
      contentBuilder: builder,
      onClose: close,
      navigatorKey: sheetNavigatorKey,
    ),
  );
}

Future<bool?> showAppFormSheet(
  BuildContext context, {
  required String title,
  required String submitLabel,
  required AppSheetFormController controller,
  required WidgetBuilder builder,
  Key? submitKey,
  Key? titleKey,
  Key? cancelKey,
}) {
  return _showAppSheet<bool>(
    context: context,
    initialState: GlassSheetState.full,
    resizable: true,
    canDismiss: () async {
      if (controller.isSubmitting) return false;
      if (!controller.isDirty) return true;
      return showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '捨棄未儲存的變更？',
        message: '離開後，本次修改不會保留。',
        confirmLabel: '捨棄',
      );
    },
    builder: (sheetContext, close) {
      controller._requestSubmit = () async {
        if (await controller.submit()) {
          controller.update(dirty: false);
          await close(true);
        }
      };
      return Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: controller,
          builder: (_, child) => Column(
            children: [
              controller.headerOverride ??
                  TpSheetHeader(
                    title: title,
                    titleKey: titleKey,
                    leading: TpToolbarTextButton(
                      key: cancelKey,
                      label: '取消',
                      onPressed: controller.isSubmitting
                          ? null
                          : () => unawaited(close()),
                    ),
                    trailing: Listener(
                      // 停用的「加入」仍收得到點擊，讓表單能指出缺什麼；
                      // 按鈕本身維持停用（語意與外觀都是）。
                      onPointerUp:
                          controller.canSubmit ||
                              controller.isSubmitting ||
                              controller._onBlockedSubmit == null
                          ? null
                          : (_) => controller._onBlockedSubmit?.call(),
                      child: tpToolbarPrimaryButton(
                        key: submitKey,
                        label: submitLabel,
                        onPressed: controller.canSubmit
                            ? controller.requestSubmit
                            : null,
                      ),
                    ),
                  ),
              Expanded(child: child!),
            ],
          ),
          // 標題列已在狀態列下方；內容再吃一次上方 inset 會在標題下留一塊空白（A17）。
          // Builder 讓 removePadding 在自己的 context 上讀 MediaQuery。MediaQuery 一變動
          // （含鍵盤動畫每一幀）都會重新呼叫呼叫端的 builder，所以 builder 只能回傳
          // `(_) => SomeForm(...)` 這種無狀態包裝，不可在裡面建立有狀態物件（controller 等）。
          child: Builder(
            builder: (innerContext) => MediaQuery.removePadding(
              context: innerContext,
              removeTop: true,
              child: builder(sheetContext),
            ),
          ),
        ),
      );
    },
  ).whenComplete(() => controller._requestSubmit = null);
}

class _AppContentSheet<T> extends StatelessWidget {
  const _AppContentSheet({
    required this.title,
    required this.contentBuilder,
    required this.onClose,
    required this.navigatorKey,
    required this.dismissible,
  });

  final String title;
  final WidgetBuilder contentBuilder;
  final Future<void> Function([T? result]) onClose;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool dismissible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.expand(
      key: const ValueKey('app-large-sheet'),
      child: Material(
        color: Colors.transparent,
        child: TpLargeSheetNavigationScope(
          onClose: onClose,
          child: Theme(
            data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Navigator(
                key: navigatorKey,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (pageContext) => SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        TpSheetHeader(
                          title: title,
                          trailing: !dismissible
                              ? null
                              : KeyedSubtree(
                                  key: const ValueKey('app-large-sheet-close'),
                                  child: TpToolbarGlassButton(
                                    key: const ValueKey('app-sheet-close'),
                                    tooltip: MaterialLocalizations.of(
                                      pageContext,
                                    ).closeButtonTooltip,
                                    onPressed: () => unawaited(onClose()),
                                    child: const Icon(
                                      CupertinoIcons.xmark,
                                      size: 19,
                                    ),
                                  ),
                                ),
                        ),
                        Expanded(child: contentBuilder(pageContext)),
                      ],
                    ),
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

class _AppScreenSheet<T> extends StatelessWidget {
  const _AppScreenSheet({
    required this.contentBuilder,
    required this.onClose,
    required this.navigatorKey,
  });

  final WidgetBuilder contentBuilder;
  final Future<void> Function([T? result]) onClose;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.expand(
      key: const ValueKey('app-large-screen-sheet'),
      child: Material(
        color: Colors.transparent,
        child: TpLargeSheetNavigationScope(
          onClose: () => unawaited(onClose()),
          child: Theme(
            data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Navigator(
                key: navigatorKey,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (pageContext) => contentBuilder(pageContext),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 全 App 共用的搜尋欄：44pt 灰底膠囊，聚焦時右側出現離開搜尋的 ✕。
///
/// 清除與 ✕ 都以空字串呼叫 [onChanged]；✕ 另外收起鍵盤。
/// [fieldKey] 直接掛在底層欄位上,widget test 以 `find.byKey` + `enterText` 操作
/// 各平台皆通。
class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.placeholder,
    this.semanticLabel,
    this.onChanged,
    this.onSubmitted,
    this.debounce,
    this.autofocus = false,
    this.enabled = true,
    this.trailing,
  });

  /// 掛在底層 TextField/CupertinoSearchTextField 上的 key(供測試定位)。
  final Key? fieldKey;
  final TextEditingController controller;
  final String placeholder;

  /// 外層可點擊節點的語意名稱；只有外層節點沒有名稱的畫面才需要傳（見 [build]）。
  final String? semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Duration? debounce;
  final bool autofocus;
  final bool enabled;

  /// 搜尋欄旁的篩選鈕；搜尋中讓位給 ✕。
  final Widget? trailing;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  static const _iconSize = 20.0;

  final _focusNode = FocusNode();
  Timer? _debounceTimer;

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _end() {
    final hadText = widget.controller.text.isNotEmpty;
    widget.controller.clear();
    if (hadText) _changed('');
    _focusNode.unfocus();
  }

  void _changed(String value) {
    _debounceTimer?.cancel();
    final debounce = widget.debounce;
    if (debounce == null || value.isEmpty) {
      widget.onChanged?.call(value);
      return;
    }
    _debounceTimer = Timer(debounce, () => widget.onChanged?.call(value));
  }

  void _submitted(String value) {
    _debounceTimer?.cancel();
    widget.onSubmitted?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyLarge;
    final field = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
      child: CupertinoSearchTextField(
        key: widget.fieldKey,
        controller: widget.controller,
        focusNode: _focusNode,
        placeholder: widget.placeholder,
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s2,
          vertical: TpSpacing.s2,
        ),
        prefixInsets: const EdgeInsetsDirectional.only(start: TpSpacing.s3),
        suffixInsets: EdgeInsets.zero,
        prefixIcon: const Icon(CupertinoIcons.search, size: _iconSize),
        borderRadius: const BorderRadius.all(
          Radius.circular(TpSpacing.tapMin / 2),
        ),
        suffixIcon: _SearchClearIcon(
          semanticLabel: CupertinoLocalizations.of(context).clearButtonLabel,
        ),
        onChanged: _changed,
        onSubmitted: _submitted,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        backgroundColor: scheme.surfaceContainerHigh,
        style: style?.copyWith(color: scheme.onSurface),
        placeholderStyle: style?.copyWith(color: scheme.onSurfaceVariant),
        itemColor: scheme.onSurfaceVariant,
      ),
    );
    final label = widget.semanticLabel;
    // 有些版面下，CupertinoSearchTextField 外層的可點擊節點沒有名稱（探索頁實測：
    // 外層 [tap] 節點 label 為空，內層文字欄才有 hint），VoiceOver 會停在一個讀不出名稱的元素上。
    // 只在需要的畫面明確傳入；全域一律加 label 時，其他畫面（外層節點已合併）會把名稱念兩遍（#544 A11）。
    final named = label == null ? field : Semantics(label: label, child: field);
    return ListenableBuilder(
      listenable: _focusNode,
      builder: (context, child) => Row(
        spacing: TpSpacing.s2,
        children: [
          Expanded(child: child!),
          if (_focusNode.hasFocus)
            TextFieldTapRegion(
              child: IconButton(
                tooltip: '結束搜尋',
                style: IconButton.styleFrom(
                  backgroundColor: scheme.surfaceContainerHigh,
                  foregroundColor: scheme.onSurface,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(CupertinoIcons.xmark, size: _iconSize),
                onPressed: _end,
              ),
            )
          else
            ?widget.trailing,
        ],
      ),
      child: named,
    );
  }
}

// SDK 的 suffixIcon 只接受 Icon；擴大原生按鈕的點擊區，保留原生清除與焦點行為。
class _SearchClearIcon extends Icon {
  const _SearchClearIcon({required super.semanticLabel})
    : super(
        CupertinoIcons.xmark_circle_fill,
        size: _AppSearchFieldState._iconSize,
      );

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(
      minWidth: TpSpacing.tapMin,
      minHeight: TpSpacing.tapMin,
    ),
    child: Center(widthFactor: 1, heightFactor: 1, child: super.build(context)),
  );
}

/// 顯示頂部滑入橫幅（安全區內、約 2.5 秒後消失）。
void showAppNotice(BuildContext context, String message) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late OverlayEntry entry;
  var removed = false;
  entry = OverlayEntry(
    builder: (_) => _TopNoticeBanner(
      message: message,
      onDismissed: () {
        if (removed) return;
        removed = true;
        entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

/// 把 [text] 放進剪貼簿，完成後以 [showAppNotice] 顯示 [notice]。
Future<void> copyWithNotice(
  BuildContext context,
  String text, {
  String notice = '已複製',
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showAppNotice(context, notice);
}

/// 頂部通知橫幅:下一幀滑入、停留約 2.5 秒後滑出,結束時呼叫 [onDismissed]。
class _TopNoticeBanner extends StatefulWidget {
  const _TopNoticeBanner({required this.message, required this.onDismissed});

  final String message;
  final VoidCallback onDismissed;

  @override
  State<_TopNoticeBanner> createState() => _TopNoticeBannerState();
}

class _TopNoticeBannerState extends State<_TopNoticeBanner> {
  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
    _timer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  /// 滑動動畫結束:僅在「滑出」結束(不可見)時移除 overlay entry。
  void _handleAnimationEnd() {
    if (!_visible) widget.onDismissed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slideDuration = TpMotion.resolve(context, TpMotion.normal);
    final fadeDuration = TpMotion.resolve(context, TpMotion.fast);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s3),
            child: AnimatedSlide(
              duration: slideDuration,
              curve: TpMotion.appleEase,
              offset: _visible ? Offset.zero : const Offset(0, -1.6),
              onEnd: _handleAnimationEnd,
              child: AnimatedOpacity(
                duration: fadeDuration,
                opacity: _visible ? 1 : 0,
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: widget.message,
                  excludeSemantics: true,
                  child: Material(
                    color: theme.colorScheme.inverseSurface,
                    borderRadius: const BorderRadius.all(
                      Radius.circular(TpRadius.lg),
                    ),
                    elevation: 6,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TpSpacing.s4,
                        vertical: TpSpacing.s3,
                      ),
                      child: Text(
                        widget.message,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onInverseSurface,
                        ),
                      ),
                    ),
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
