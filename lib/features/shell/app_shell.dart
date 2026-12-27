/// App shell：5-tab root navigation（StatefulShellRoute 的外殼）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_feedback.dart';
import '../../app/right_pane.dart';
import '../../app/root_tabs.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_root_scaffold.dart';
import '../account/account_sheet.dart';
import '../offline/offline_status_banner.dart';
import 'app_sidebar.dart';
import 'apple_root_tab_bar.dart';

/// 5-tab 自適應導覽外殼：行程／地圖／分帳／收藏／Bot。
///
/// 只看可用寬度（[AppPaneLayout]）：compact 將內容延伸到浮動玻璃 tab bar 底下；
/// medium 收起側欄、可以叫出來；wide 固定顯示側欄。底部錨定內容一律用
/// `TpRootTabGeometry.clearance` 避開 compact tab bar。
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    this.showRootTab = true,
    this.showSidebar = true,
    this.exploreSelected = false,
    this.accountPage,
    this.accountReturnLocation = '/trips',
  });

  final StatefulNavigationShell navigationShell;
  final bool showRootTab;

  /// 側欄在子頁也保留；手機的分頁列另由 [showRootTab] 決定。
  final bool showSidebar;
  final bool exploreSelected;

  static final explorePath = '${RootTab.favorites.path}/explore';
  final String? accountPage;
  final String accountReturnLocation;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _rootReselects = ValueNotifier<int>(0);
  final _rootTabFocusNodes = List.generate(
    RootTab.values.length,
    (index) => FocusNode(debugLabel: 'root-tab-$index'),
  );

  final _rightPane = AppRightPaneController();
  var _sidebarShown = false;
  var _favoritesAtExplore = false;

  Future<void> _selectTab(BuildContext context, int selectedIndex) async {
    HapticFeedback.selectionClick();
    final navigationShell = widget.navigationShell;
    if (selectedIndex == navigationShell.currentIndex &&
        GoRouterState.of(context).matchedLocation ==
            navigationShell.route.branches[selectedIndex].defaultRoute?.path) {
      _rootReselects.value++;
      return;
    }
    if (selectedIndex == navigationShell.currentIndex &&
        !await (selectedIndex == RootTab.trips.index
            ? _rightPane.confirmLeave()
            : _rightPane.requestClose())) {
      return;
    }
    navigationShell.goBranch(
      selectedIndex,
      initialLocation: selectedIndex == navigationShell.currentIndex,
    );
  }

  /// 收藏分支最上層還有未儲存內容時交給它自己確認，這次先不換畫面。
  bool _favoritesHoldDraft() {
    final navigator = widget
        .navigationShell
        .route
        .branches[RootTab.favorites.index]
        .navigatorKey
        .currentState;
    Route<Object?>? top;
    navigator?.popUntil((route) {
      top = route;
      return true;
    });
    if (top?.popDisposition != RoutePopDisposition.doNotPop) return false;
    widget.navigationShell.goBranch(RootTab.favorites.index);
    unawaited(navigator!.maybePop());
    return true;
  }

  void _selectFromSidebar(BuildContext context, int index) {
    if (index == RootTab.favorites.index &&
        _favoritesAtExplore &&
        !_favoritesHoldDraft()) {
      HapticFeedback.selectionClick();
      widget.navigationShell.goBranch(index, initialLocation: true);
      return;
    }
    unawaited(_selectTab(context, index));
  }

  void _openExplore(BuildContext context) {
    if (widget.exploreSelected) return;
    HapticFeedback.selectionClick();
    if (_favoritesHoldDraft()) return;
    context.go(AppShell.explorePath);
  }

  /// 媒體背景分支:root 地圖(`/map`)。用分支的預設路由判斷,不用索引猜。
  bool get _onMediaBranch {
    final shell = widget.navigationShell;
    return shell.route.branches[shell.currentIndex].defaultRoute?.path ==
        RootTab.map.path;
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.showSidebar) _sidebarShown = false;
  }

  void _openSidebar() => setState(() => _sidebarShown = true);

  void _closeSidebar() {
    if (mounted) setState(() => _sidebarShown = false);
  }

  AppSidebar _buildSidebar(BuildContext context, {VoidCallback? onNavigated}) =>
      AppSidebar(
        selectedIndex: widget.navigationShell.currentIndex,
        onSelected: (index) => _selectFromSidebar(context, index),
        exploreSelected: widget.exploreSelected,
        onExplore: () => _openExplore(context),
        focusNodes: _rootTabFocusNodes,
        onNavigated: onNavigated,
      );

  @override
  Widget build(BuildContext context) {
    if (widget.navigationShell.currentIndex == RootTab.favorites.index) {
      _favoritesAtExplore = widget.exploreSelected;
    }
    final showRootTab =
        widget.showRootTab && MediaQuery.viewInsetsOf(context).bottom == 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = AppPaneLayout.forWidth(constraints.maxWidth);
        final compact = layout == AppPaneLayout.compact;
        final showBottomTabs = showRootTab && compact;
        final sidebarInline =
            widget.showSidebar && layout == AppPaneLayout.wide;
        final sidebarCollapsed =
            widget.showSidebar && layout == AppPaneLayout.medium;
        if (!sidebarCollapsed) _sidebarShown = false;
        final sidebarShown = sidebarCollapsed && _sidebarShown;
        return AppRightPaneScope(
          controller: _rightPane,
          layout: layout,
          child: TpMediaBackdropScope(
            onMedia: _onMediaBranch,
            child: Scaffold(
              extendBody: showBottomTabs,
              body: TpRootReselectScope(
                notifier: _rootReselects,
                child: Stack(
                  children: [
                    Row(
                      children: [
                        if (sidebarInline)
                          TpMediaBackdropScope(
                            key: const ValueKey('app-sidebar'),
                            onMedia: false,
                            child: _buildSidebar(context),
                          ),
                        Expanded(
                          key: const ValueKey('app-shell-content'),
                          child: ExcludeFocus(
                            excluding: sidebarShown,
                            child: Builder(
                              builder: (context) => MediaQuery.removePadding(
                                context: context,
                                removeLeft: sidebarInline,
                                child: Semantics(
                                  container: true,
                                  explicitChildNodes: true,
                                  child: _buildContent(
                                    showBottomTabs: showBottomTabs,
                                    compact: compact,
                                    sidebarCollapsed: sidebarCollapsed,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sidebarShown)
                      Positioned.fill(
                        child: TpMediaBackdropScope(
                          onMedia: false,
                          child: AppSidebarDrawer(
                            onClosed: _closeSidebar,
                            builder: (_, close) =>
                                _buildSidebar(context, onNavigated: close),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              bottomNavigationBar: showBottomTabs
                  ? AppleRootTabBar(
                      selectedIndex: widget.navigationShell.currentIndex,
                      onSelected: (index) => _selectTab(context, index),
                      focusNodes: _rootTabFocusNodes,
                    )
                  : null,
            ),
          ),
        );
      },
    );
  }

  // 內容下方、底部導航上方夾一條離線狀態列(無事時不佔空間)。
  Widget _buildContent({
    required bool showBottomTabs,
    required bool compact,
    required bool sidebarCollapsed,
  }) => Column(
    children: [
      Expanded(
        child: KeyedSubtree(
          key: const ValueKey('app-shell-detail'),
          child: TpRootBottomTabsScope(
            visible: showBottomTabs,
            reservesSpace: compact,
            child: TpRootSidebarScope(
              onOpen: sidebarCollapsed ? _openSidebar : null,
              child: AppErrorBannerInset(child: widget.navigationShell),
            ),
          ),
        ),
      ),
      const OfflineStatusBanner(),
      if (widget.accountPage != null)
        _AccountSheetDeepLink(
          page: widget.accountPage!,
          returnLocation: widget.accountReturnLocation,
        ),
    ],
  );

  @override
  void dispose() {
    _rightPane.dispose();
    _rootReselects.dispose();
    for (final focusNode in _rootTabFocusNodes) {
      focusNode.dispose();
    }
    super.dispose();
  }
}

class _AccountSheetDeepLink extends StatefulWidget {
  const _AccountSheetDeepLink({
    required this.page,
    required this.returnLocation,
  });

  final String page;
  final String returnLocation;

  @override
  State<_AccountSheetDeepLink> createState() => _AccountSheetDeepLinkState();
}

class _AccountSheetDeepLinkState extends State<_AccountSheetDeepLink> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  Future<void> _open() async {
    final router = GoRouter.of(context);
    final returnLocation = widget.returnLocation;
    await showAccountSheet(context, page: widget.page);
    router.go(returnLocation);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
