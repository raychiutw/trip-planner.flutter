import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/tp_app_bar.dart';
import '../ui/tp_root_scaffold.dart' show TpRootSidebarScope;

/// App 外殼依可用寬度分成三種版面。
enum AppPaneLayout {
  compact,
  medium,
  wide;

  static const mediumWidth = 720.0;
  static const wideWidth = 1024.0;

  static AppPaneLayout forWidth(double width) => width >= wideWidth
      ? wide
      : width >= mediumWidth
      ? medium
      : compact;
}

/// 視窗寬度放不放得下右欄；路由轉址時還沒有外殼，只能看視窗寬度。
bool hasRightPaneWidth(BuildContext context) {
  final width = context
      .getInheritedWidgetOfExactType<MediaQuery>()
      ?.data
      .size
      .width;
  return width != null &&
      AppPaneLayout.forWidth(width) != AppPaneLayout.compact;
}

/// 右欄內容在離開前要能回答「可以丟掉嗎」。
abstract interface class AppRightPaneGuard {
  Future<bool> confirmLeave();
}

class AppRightPaneController extends ChangeNotifier {
  final _guards = <AppRightPaneGuard>[];
  final _mainGuards = <AppRightPaneGuard>[];
  final _focusScope = FocusScopeNode(debugLabel: 'right-pane');
  GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  Object? _id;
  WidgetBuilder? _builder;
  FocusNode? _returnFocus;
  Object? _host;
  AppPaneLayout _layout = AppPaneLayout.compact;
  Future<bool>? _closing;
  var _disposed = false;

  bool get isOpen => _builder != null;

  /// 目前開著的內容；沒開時是 null。
  Object? get openId => _id;
  bool get _canOpen => _host != null && _layout != AppPaneLayout.compact;

  void _show(Object id, WidgetBuilder builder) {
    if (!_focusScope.hasFocus) {
      _returnFocus = FocusManager.instance.primaryFocus;
    }
    _guards.clear();
    _navigatorKey = GlobalKey<NavigatorState>();
    _id = id;
    _builder = builder;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && isOpen) _focusScope.requestFocus();
    });
  }

  /// 有未儲存內容時先確認；使用者選擇留下就回 `false`。
  Future<bool> requestClose() =>
      _closing ??= _confirmAndClose().whenComplete(() => _closing = null);

  /// 離開行程頁前呼叫：主區的內容先確認，再關閉右欄。
  Future<bool> confirmLeave() async {
    for (final guard in _mainGuards.toList()) {
      if (!await guard.confirmLeave()) return false;
    }
    return requestClose();
  }

  Future<bool> _confirmLeave() async {
    for (final guard in _guards.reversed.toList()) {
      if (!await guard.confirmLeave()) return false;
    }
    return true;
  }

  Future<bool> _confirmAndClose() async {
    if (!isOpen) return true;
    if (!await _confirmLeave()) return false;
    close();
    return true;
  }

  /// 已確認可以離開時直接收起。
  void close() {
    if (_disposed || !isOpen) return;
    _id = null;
    _builder = null;
    _guards.clear();
    final returnFocus = _returnFocus;
    _returnFocus = null;
    notifyListeners();
    if (returnFocus?.context?.mounted ?? false) returnFocus!.requestFocus();
  }

  /// 有上一層就退一層，否則關閉右欄。
  Future<void> back() async {
    if (await _navigatorKey.currentState?.maybePop() ?? false) return;
    await requestClose();
  }

  void registerGuard(AppRightPaneGuard guard) => _guards.add(guard);

  void unregisterGuard(AppRightPaneGuard guard) => _guards.remove(guard);

  /// 主區（右欄以外）的內容離開前也要能回答；和右欄開關無關。
  void registerMainGuard(AppRightPaneGuard guard) => _mainGuards.add(guard);

  /// 取消 [registerMainGuard]。
  void unregisterMainGuard(AppRightPaneGuard guard) =>
      _mainGuards.remove(guard);

  void _attach(Object host, AppPaneLayout layout) {
    _host = host;
    _layout = layout;
  }

  void _detach(Object host) {
    if (!identical(_host, host)) return;
    _host = null;
    _id = null;
    _builder = null;
    _guards.clear();
    _returnFocus = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _focusScope.dispose();
    super.dispose();
  }
}

/// 外殼提供目前版面與唯一的右欄控制器。
class AppRightPaneScope extends InheritedWidget {
  const AppRightPaneScope({
    super.key,
    required this.controller,
    required this.layout,
    required super.child,
  });

  final AppRightPaneController controller;
  final AppPaneLayout layout;

  static AppRightPaneScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppRightPaneScope>();

  @override
  bool updateShouldNotify(AppRightPaneScope oldWidget) =>
      controller != oldWidget.controller || layout != oldWidget.layout;
}

class _AppRightPaneContentScope extends InheritedWidget {
  const _AppRightPaneContentScope({
    required this.controller,
    required super.child,
  });

  final AppRightPaneController controller;

  @override
  bool updateShouldNotify(_AppRightPaneContentScope oldWidget) =>
      controller != oldWidget.controller;
}

abstract final class AppRightPane {
  /// 在右欄開啟 [builder]。回傳 `false` 代表目前沒有右欄可用，呼叫端走原本的開啟方式。
  ///
  /// 同一個 [id] 已經開著時維持原狀；換成別的工作前會先確認未儲存內容。
  static Future<bool> open(
    BuildContext context, {
    required Object id,
    required WidgetBuilder builder,
  }) async {
    final controller = _find(context);
    if (controller == null || !controller._canOpen) return false;
    if (controller.isOpen) {
      if (controller._id == id) return true;
      if (!await controller.requestClose()) return true;
    }
    if (controller._disposed || controller._host == null) return true;
    controller._show(id, builder);
    return true;
  }

  /// 目前寬度的行程頁能不能開右欄。
  static bool isAvailable(BuildContext context) {
    final layout = context
        .getInheritedWidgetOfExactType<AppRightPaneScope>()
        ?.layout;
    return layout != null && layout != AppPaneLayout.compact;
  }

  /// 目前內容是否在右欄裡；是的話回傳右欄控制器。
  static AppRightPaneController? contentOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<_AppRightPaneContentScope>()
      ?.controller;

  /// 右欄第一層只有 ✕，更深一層才是返回；不在右欄時維持一般子頁。
  static TpAppBarRole detailRole(BuildContext context) =>
      contentOf(context) != null && (ModalRoute.of(context)?.isFirst ?? false)
      ? TpAppBarRole.modalContent
      : TpAppBarRole.detail;

  /// 在右欄內再推入一層。只能從右欄內容呼叫。
  static Future<T?> push<T>(BuildContext context, WidgetBuilder builder) {
    assert(contentOf(context) != null, '只有右欄裡的畫面能在右欄推入下一層。');
    return Navigator.of(
      context,
    ).push<T>(MaterialPageRoute<T>(builder: builder));
  }

  /// 離開行程或換行程前呼叫；沒有右欄或沒有未儲存內容時直接回 `true`。
  static Future<bool> confirmClose(BuildContext context) =>
      _find(context)?.requestClose() ?? Future.value(true);

  /// 從行程頁外面換到別的行程前呼叫；主區與右欄的內容都確認過才回 `true`。
  static Future<bool> confirmLeave(BuildContext context) =>
      _find(context)?.confirmLeave() ?? Future.value(true);

  static AppRightPaneController? _find(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppRightPaneScope>()?.controller;
}

/// 主區加右欄。compact 時仍開著的右欄會蓋滿主區，內容狀態不變。
class AppRightPaneHost extends StatefulWidget {
  const AppRightPaneHost({
    super.key,
    required this.subject,
    required this.child,
    this.idlePane,
    this.separate = false,
  });

  /// 右欄內容所屬的對象（行程）；換掉時會請右欄關閉。
  final Object subject;
  final Widget child;

  /// 最寬的版面沒有開啟工作時，右欄顯示的內容。
  final WidgetBuilder? idlePane;

  /// 用自己的右欄，不和外殼共用；切換主分頁時各自保留內容。
  final bool separate;

  static double paneWidth(double available) =>
      (available * 0.45).clamp(360.0, 420.0);

  @override
  State<AppRightPaneHost> createState() => _AppRightPaneHostState();
}

class _AppRightPaneHostState extends State<AppRightPaneHost> {
  final _fallbackController = AppRightPaneController();
  late AppRightPaneController _controller = _fallbackController;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppRightPaneScope.maybeOf(context);
    final next = widget.separate
        ? _fallbackController
        : scope?.controller ?? _fallbackController;
    if (!identical(next, _controller)) {
      _controller
        ..removeListener(_changed)
        .._detach(this);
      _controller = next;
    }
    _controller
      ..removeListener(_changed)
      ..addListener(_changed)
      .._attach(this, scope?.layout ?? AppPaneLayout.compact);
  }

  @override
  void didUpdateWidget(covariant AppRightPaneHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject == widget.subject || !_controller.isOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.requestClose());
    });
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      .._detach(this);
    _fallbackController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout =
        AppRightPaneScope.maybeOf(context)?.layout ?? AppPaneLayout.compact;
    final open = _controller.isOpen;
    final idle = layout == AppPaneLayout.wide ? widget.idlePane : null;
    final compact = layout == AppPaneLayout.compact;
    final covering = open && compact;
    final host = PopScope(
      canPop: !open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_controller.back());
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          final showsPane = open || idle != null;
          final paneWidth = compact
              ? available
              : AppRightPaneHost.paneWidth(available);
          final beside = showsPane && !compact;
          return Stack(
            children: [
              Positioned(
                key: const ValueKey('app-main-pane'),
                left: 0,
                top: 0,
                bottom: 0,
                width: beside ? available - paneWidth : available,
                child: ExcludeSemantics(
                  excluding: covering,
                  child: ExcludeFocus(
                    excluding: covering,
                    child: FocusTraversalGroup(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeRight: beside,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
              if (idle != null)
                Positioned(
                  key: const ValueKey('app-right-pane-idle'),
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: paneWidth,
                  child: Offstage(
                    offstage: open,
                    child: _PaneFrame(
                      divided: true,
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: true,
                        child: Builder(builder: idle),
                      ),
                    ),
                  ),
                ),
              if (open)
                Positioned(
                  key: ObjectKey(_controller._navigatorKey),
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: paneWidth,
                  child: _PaneFrame(
                    divided: !compact,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: !compact,
                      child: _PaneContent(
                        controller: _controller,
                        clearsBottom: compact,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
    return widget.separate
        ? AppRightPaneScope(
            controller: _controller,
            layout: layout,
            child: host,
          )
        : host;
  }
}

class _PaneFrame extends StatelessWidget {
  const _PaneFrame({required this.divided, required this.child});

  final bool divided;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: BorderDirectional(
          start: divided
              ? BorderSide(color: scheme.outlineVariant)
              : BorderSide.none,
        ),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: divided ? 1 : 0),
        child: child,
      ),
    );
  }
}

class _PaneContent extends StatelessWidget {
  const _PaneContent({required this.controller, required this.clearsBottom});

  final AppRightPaneController controller;
  final bool clearsBottom;

  @override
  Widget build(BuildContext context) => _AppRightPaneContentScope(
    controller: controller,
    child: TpRootSidebarScope(
      onOpen: null,
      child: FocusTraversalGroup(
        child: FocusScope(
          node: controller._focusScope,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent ||
                event.logicalKey != LogicalKeyboardKey.escape) {
              return KeyEventResult.ignored;
            }
            unawaited(controller.back());
            return KeyEventResult.handled;
          },
          child: Semantics(
            key: const ValueKey('app-right-pane'),
            container: true,
            explicitChildNodes: true,
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              bottom: clearsBottom,
              child: Navigator(
                key: controller._navigatorKey,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (context) => TpLargeSheetNavigationScope(
                    onClose: () => unawaited(controller.requestClose()),
                    child: Builder(builder: controller._builder!),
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
