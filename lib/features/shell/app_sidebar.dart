import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../app/my_trips.dart';
import '../trips/trip_card.dart';
import '../../app/right_pane.dart';
import '../../app/root_tabs.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_state_view.dart';
import '../trips/current_trip_provider.dart';
import '../trips/trip_search.dart';

/// regular 寬度的側欄：五個主分頁、探索捷徑與行程清單。
class AppSidebar extends ConsumerWidget {
  const AppSidebar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.focusNodes,
    required this.exploreSelected,
    required this.onExplore,
    this.onNavigated,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<FocusNode> focusNodes;
  final bool exploreSelected;
  final VoidCallback onExplore;

  /// 從側欄換了畫面之後呼叫；叫出來的側欄用它收起自己。
  final VoidCallback? onNavigated;

  static const _baseWidth = 230.0;
  static const _maxWidth = 300.0;

  static double widthOf(BuildContext context) =>
      math.min(
        _maxWidth,
        MediaQuery.textScalerOf(context).scale(_baseWidth / 10) * 10,
      ) +
      MediaQuery.paddingOf(context).left;

  bool _isSelected(RootTab tab) =>
      tab.index == selectedIndex &&
      !(exploreSelected && tab == RootTab.favorites);

  void _selectTab(int index) {
    onSelected(index);
    onNavigated?.call();
    final node = focusNodes[index];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (node.context != null) node.requestFocus();
    });
  }

  Future<void> _selectTrip(
    BuildContext context,
    WidgetRef ref,
    String tripId, {
    required bool isCurrent,
  }) async {
    if (!isCurrent && !await AppRightPane.confirmClose(context)) return;
    if (!context.mounted) return;
    unawaited(ref.read(currentTripIdProvider.notifier).select(tripId));
    context.go('/trips/${Uri.encodeComponent(tripId)}');
    onNavigated?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final trips = ref.watch(myTripsProvider);
    return SizedBox(
      width: widthOf(context),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          padding.left + TpSpacing.s3,
          math.max(padding.top, TpSpacing.s3),
          0,
          math.max(padding.bottom, TpSpacing.s3),
        ),
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: const BorderRadius.all(Radius.circular(TpRadius.xl)),
          clipBehavior: Clip.antiAlias,
          child: FocusTraversalGroup(
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              removeTop: true,
              removeRight: true,
              removeBottom: true,
              child: ListView(
                key: const PageStorageKey('app-sidebar-list'),
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s2,
                  vertical: TpSpacing.s3,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: TpSpacing.s2),
                    child: AppSearchField(
                      fieldKey: const ValueKey('trips-search-field'),
                      controller: ref.watch(tripSearchControllerProvider),
                      placeholder: '搜尋行程',
                    ),
                  ),
                  for (final tab in RootTab.values) ...[
                    _SidebarRow(
                      key: ValueKey('sidebar-tab-${tab.label}'),
                      label: tab.label,
                      icon: _isSelected(tab) ? tab.activeIcon : tab.icon,
                      selected: _isSelected(tab),
                      focusNode: focusNodes[tab.index],
                      onTap: () => _selectTab(tab.index),
                    ),
                    if (tab == RootTab.favorites)
                      _SidebarRow(
                        key: const ValueKey('sidebar-explore'),
                        label: '探索',
                        icon: CupertinoIcons.search,
                        selected: exploreSelected,
                        onTap: () {
                          onExplore();
                          onNavigated?.call();
                        },
                      ),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TpSpacing.s3,
                      TpSpacing.s5,
                      TpSpacing.s3,
                      TpSpacing.s2,
                    ),
                    child: Semantics(
                      header: true,
                      label: '行程清單',
                      excludeSemantics: true,
                      child: Text(
                        '行程',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  ...trips.when(
                    loading: () => const [TpLoadingIndicator(label: '正在載入行程')],
                    error: (_, _) => [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () => ref.invalidate(myTripsProvider),
                          child: const Text('重新載入行程'),
                        ),
                      ),
                    ],
                    data: (trips) => _tripRows(context, ref, trips),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _tripRows(
    BuildContext context,
    WidgetRef ref,
    List<TripSummary> trips,
  ) {
    final matches = searchTrips(trips, ref.watch(tripSearchQueryProvider));
    if (matches.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s3),
          child: Text(
            trips.isEmpty ? '尚無行程' : '找不到行程',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ];
    }
    final currentId = resolveCurrentTrip(
      trips,
      ref.watch(currentTripIdProvider).value,
    )?.tripId;
    return [
      for (final trip in matches)
        _SidebarRow(
          key: ValueKey('trip-sidebar-item-${trip.tripId}'),
          label: trip.displayTitle,
          selected: trip.tripId == currentId,
          onTap: () => unawaited(
            _selectTrip(
              context,
              ref,
              trip.tripId,
              isCurrent: trip.tripId == currentId,
            ),
          ),
        ),
    ];
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.focusNode,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const radius = BorderRadius.all(Radius.circular(TpRadius.md));
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          focusNode: focusNode,
          onTap: onTap,
          excludeFromSemantics: true,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s3,
                  vertical: TpSpacing.s2,
                ),
                child: Row(
                  spacing: TpSpacing.s3,
                  children: [
                    if (icon != null)
                      Icon(
                        icon,
                        size: 22,
                        color: selected ? scheme.primary : scheme.onSurface,
                      ),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: selected ? scheme.primary : scheme.onSurface,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 收起的側欄被叫出來時，蓋在主區上方；離開前主區不可操作。
class AppSidebarDrawer extends StatefulWidget {
  const AppSidebarDrawer({
    super.key,
    required this.onClosed,
    required this.builder,
  });

  final VoidCallback onClosed;
  final Widget Function(BuildContext context, VoidCallback close) builder;

  @override
  State<AppSidebarDrawer> createState() => _AppSidebarDrawerState();
}

class _AppSidebarDrawerState extends State<AppSidebarDrawer>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: TpMotion.normal,
  );
  final _focusScope = FocusScopeNode(debugLabel: 'app-sidebar');
  FocusNode? _returnFocus;
  var _closing = false;

  @override
  void initState() {
    super.initState();
    _returnFocus = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusScope.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_closing) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.value = 1;
    } else {
      unawaited(_animation.forward());
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _focusScope.dispose();
    super.dispose();
  }

  Future<void> _close({bool restoreFocus = true}) async {
    if (_closing) return;
    _closing = true;
    if (!MediaQuery.disableAnimationsOf(context)) await _animation.reverse();
    if (!mounted) return;
    final returnFocus = _returnFocus;
    widget.onClosed();
    if (restoreFocus && (returnFocus?.context?.mounted ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (returnFocus!.context?.mounted ?? false) returnFocus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: _animation,
      curve: TpMotion.appleEase,
    );
    return BackButtonListener(
      onBackButtonPressed: () async {
        unawaited(_close());
        return true;
      },
      child: BlockSemantics(
        child: Stack(
          children: [
            Positioned.fill(
              child: FadeTransition(
                opacity: curve,
                child: Semantics(
                  label: '關閉側欄',
                  button: true,
                  onTap: () => unawaited(_close()),
                  child: GestureDetector(
                    key: const ValueKey('app-sidebar-scrim'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () => unawaited(_close()),
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.scrim,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(-1, 0),
                  end: Offset.zero,
                ).animate(curve),
                child: FocusScope(
                  node: _focusScope,
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent ||
                        event.logicalKey != LogicalKeyboardKey.escape) {
                      return KeyEventResult.ignored;
                    }
                    unawaited(_close());
                    return KeyEventResult.handled;
                  },
                  child: Semantics(
                    key: const ValueKey('app-sidebar-drawer'),
                    container: true,
                    explicitChildNodes: true,
                    child: widget.builder(
                      context,
                      () => unawaited(_close(restoreFocus: false)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
