import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../app/app_form_page.dart';
import '../../app/right_pane.dart';
import '../../models/add_to_trip.dart';
import '../../models/poi_favorite.dart';
import '../../models/poi_type.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_chip.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../app/app_loading_skeleton.dart';
import '../../ui/swipe_to_delete.dart';
import '../../ui/tp_settings_group.dart';
import 'add_to_trip/add_to_trip_screen.dart';
import 'explore/explore_screen.dart';
import 'favorites_providers.dart';
import 'poi_favorite_card.dart';
import '../../ui/tp_button.dart';

const _typeFilterOptions = [
  _TypeFilterOption(key: 'all', label: '全部'),
  _TypeFilterOption(key: 'restaurant', label: '餐廳'),
  _TypeFilterOption(key: 'attraction', label: '景點'),
  _TypeFilterOption(key: 'shopping', label: '購物'),
  _TypeFilterOption(key: 'hotel', label: '住宿'),
];

const _favoritesPageSize = 24;
const _favoritesPaginationThreshold = 200;

final _regionRules = [
  MapEntry(RegExp('沖縄|沖繩', caseSensitive: false), '沖繩'),
  MapEntry(RegExp('東京'), '東京'),
  MapEntry(RegExp('京都'), '京都'),
  MapEntry(RegExp('大阪'), '大阪'),
  MapEntry(RegExp('釜山|부산', caseSensitive: false), '釜山'),
  MapEntry(RegExp('首爾|서울', caseSensitive: false), '首爾'),
  MapEntry(RegExp('台北', caseSensitive: false), '台北'),
];

/// 收藏清單（root「收藏」分頁）：GET /poi-favorites。「⋯」與長按開同一份錨定選單
/// （加入行程／選取／移除）；寬螢幕用標籤篩選，手機用底部視窗。
class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _typeFilter = 'all';
  String _regionFilter = 'all';
  Set<int> _selectedIds = {};
  final Set<int> _hiddenFavoriteIds = {};
  final Set<int> _pendingFavoriteIds = {};
  final Set<int> _deletingFavoriteIds = {};
  bool _confirmingSelected = false;
  bool _deletingSelected = false;
  int _page = 1;
  final ScrollController _scrollController = ScrollController();
  _FavoriteSort _sort = _FavoriteSort.newest;

  /// 每張卡一份，讓「⋯」與長按開同一份選單。
  final Map<int, TpMoreMenuController> _favoriteMenuControllers = {};

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final favoritesAsync = ref.watch(favoritesProvider);
    final selecting = ref.watch(favoritesSelectingProvider);
    final compact =
        AppPaneLayout.forWidth(MediaQuery.sizeOf(context).width) ==
        AppPaneLayout.compact;
    final all = [
      for (final favorite in favoritesAsync.value ?? const <PoiFavorite>[])
        if (!_hiddenFavoriteIds.contains(favorite.id)) favorite,
    ];
    final scaffold = TpRootScaffold(
      header: selecting
          ? _selectionHeader(all)
          : TpRootHeaderConfig(
              pageName: '收藏',
              actions: _buildHeaderActions(
                context,
                compact: compact,
                hasFavorites: all.isNotEmpty,
              ),
            ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _scrollView(favoritesAsync, all, selecting, compact),
          if (selecting && _selectedIds.isNotEmpty)
            Positioned(
              left: TpSpacing.s4,
              right: TpSpacing.s4,
              bottom: MediaQuery.paddingOf(context).bottom + TpSpacing.s4,
              child: Center(child: _selectionBar()),
            ),
        ],
      ),
    );
    return selecting
        ? PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _finishSelecting();
            },
            child: TpRootSidebarScope(onOpen: null, child: scaffold),
          )
        : scaffold;
  }

  Widget _scrollView(
    AsyncValue<List<PoiFavorite>> favoritesAsync,
    List<PoiFavorite> all,
    bool selecting,
    bool compact,
  ) => TpRootScrollView(
    controller: _scrollController,
    onRefresh: () => ref.refresh(favoritesProvider.future),
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s2,
            TpSpacing.s4,
            TpSpacing.s2,
          ),
          child: AppSearchField(
            fieldKey: const ValueKey('favorites-search-input'),
            controller: _searchController,
            placeholder: '搜尋收藏',
            onChanged: (value) => setState(() {
              _searchQuery = value;
              _page = 1;
            }),
          ),
        ),
      ),
      ...favoritesAsync.when(
        data: (_) => all.isEmpty
            ? [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyHero(),
                ),
              ]
            : [
                if (!selecting)
                  SliverToBoxAdapter(child: _CountHero(favorites: all)),
                if (!compact) SliverToBoxAdapter(child: _filterChips(all)),
                ..._buildListSlivers(context, ref, all, selecting),
              ],
        error: (error, stackTrace) => [
          SliverFillRemaining(
            hasScrollBody: false,
            child: _ErrorState(
              onRetry: () => ref.invalidate(favoritesProvider),
            ),
          ),
        ],
        loading: () => [
          SliverFillRemaining(
            // 骨架需要有界高度（Column + Expanded），故 hasScrollBody 為 true。
            child: Semantics(
              liveRegion: true,
              label: '正在載入收藏',
              child: const ExcludeSemantics(child: AppListLoadingSkeleton()),
            ),
          ),
        ],
      ),
    ],
  );

  List<Widget> _buildHeaderActions(
    BuildContext context, {
    required bool compact,
    required bool hasFavorites,
  }) {
    final sort = TpMoreMenuButton<_FavoriteHeaderAction>(
      key: const ValueKey('favorites-sort-action'),
      tooltip: '收藏清單',
      // 排序是值選項：只以勾選標示目前排序，不配圖示；選取是動作才有字符。
      items: [
        TpActionItem(
          key: const ValueKey('favorites-sort-newest'),
          label: _FavoriteSort.newest.label,
          value: _FavoriteHeaderAction.sortNewest,
          selected: _sort == _FavoriteSort.newest,
        ),
        TpActionItem(
          key: const ValueKey('favorites-sort-oldest'),
          label: _FavoriteSort.oldest.label,
          value: _FavoriteHeaderAction.sortOldest,
          selected: _sort == _FavoriteSort.oldest,
        ),
        TpActionItem(
          key: const ValueKey('favorites-sort-name'),
          label: _FavoriteSort.name.label,
          value: _FavoriteHeaderAction.sortName,
          selected: _sort == _FavoriteSort.name,
        ),
        TpActionItem(
          key: const ValueKey('favorites-sort-region'),
          label: _FavoriteSort.region.label,
          value: _FavoriteHeaderAction.sortRegion,
          selected: _sort == _FavoriteSort.region,
        ),
        TpActionItem(
          key: const ValueKey('favorites-select-action'),
          label: '選取',
          value: _FavoriteHeaderAction.select,
          icon: CupertinoIcons.check_mark_circled,
          dividerBefore: true,
          enabled: hasFavorites,
        ),
      ],
      onSelected: _handleHeaderAction,
    );

    return [
      TpToolbarActionGroup(
        key: const ValueKey('favorites-header-group'),
        children: [
          TpToolbarIconButton(
            key: const ValueKey('favorites-add-action'),
            tooltip: '新增收藏',
            icon: CupertinoIcons.add,
            onPressed: () => _openExplore(context),
          ),
          if (compact)
            TpToolbarIconButton(
              key: const ValueKey('favorites-filter-action'),
              tooltip: _hasActiveFilters ? '篩選，$_activeFilterSummary' : '篩選',
              icon: CupertinoIcons.line_horizontal_3_decrease,
              onPressed: hasFavorites ? () => unawaited(_openFilters()) : null,
            ),
          sort,
        ],
      ),
    ];
  }

  void _handleHeaderAction(_FavoriteHeaderAction action) {
    switch (action) {
      case _FavoriteHeaderAction.sortNewest:
        _setSort(_FavoriteSort.newest);
      case _FavoriteHeaderAction.sortOldest:
        _setSort(_FavoriteSort.oldest);
      case _FavoriteHeaderAction.sortName:
        _setSort(_FavoriteSort.name);
      case _FavoriteHeaderAction.sortRegion:
        _setSort(_FavoriteSort.region);
      case _FavoriteHeaderAction.select:
        ref.read(favoritesSelectingProvider.notifier).start();
    }
  }

  void _setSort(_FavoriteSort sort) {
    setState(() {
      _sort = sort;
      _page = 1;
    });
  }

  List<Widget> _buildListSlivers(
    BuildContext context,
    WidgetRef ref,
    List<PoiFavorite> favorites,
    bool selecting,
  ) {
    final filteredFavorites = _sortFavorites(
      _filterFavorites(favorites, _searchQuery, _typeFilter, _regionFilter),
      _sort,
    );
    final usePagination = favorites.length >= _favoritesPaginationThreshold;
    final totalPages = usePagination && filteredFavorites.isNotEmpty
        ? (filteredFavorites.length / _favoritesPageSize).ceil()
        : 1;
    final page = _page.clamp(1, totalPages).toInt();
    if (page != _page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _page = page);
      });
    }
    final visibleFavorites = usePagination
        ? filteredFavorites
              .skip((page - 1) * _favoritesPageSize)
              .take(_favoritesPageSize)
              .toList()
        : filteredFavorites;

    return [
      // 底部淨空由 TpRootScrollView 統一提供，這裡不再自行處理。
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s3,
          TpSpacing.s4,
          TpSpacing.s4,
        ),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            if (_hasActiveFilters)
              Padding(
                padding: const EdgeInsets.only(bottom: TpSpacing.s2),
                child: Wrap(
                  key: const ValueKey('favorites-filter-summary'),
                  children: [
                    if (_typeFilter != 'all')
                      _FilterCondition(
                        label: _typeLabel(_typeFilter),
                        onClear: () => _setFilters(type: 'all'),
                      ),
                    if (_regionFilter != 'all')
                      _FilterCondition(
                        label: _regionFilter,
                        onClear: () => _setFilters(region: 'all'),
                      ),
                  ],
                ),
              ),
            if (filteredFavorites.isEmpty)
              _NoSearchResult(onClear: _clearAllFilters)
            else ...[
              _FavoritesSectionHeader(
                key: const ValueKey('favorites-section-header'),
                title: _searchQuery.trim().isEmpty ? _sort.label : '搜尋結果',
                count: filteredFavorites.length,
              ),
              const SizedBox(height: TpSpacing.s2),
              TpGroupedSurface(
                key: const ValueKey('favorites-grouped-list'),
                // icon 40 + row 左右 padding 12 + gap 12，分隔線從文字起點開始。
                separatorIndent: isLargeTextScale(context) ? TpSpacing.s3 : 64,
                children: [
                  for (final favorite in visibleFavorites)
                    _favoriteRow(context, ref, favorite, selecting),
                ],
              ),
            ],
            if (usePagination && filteredFavorites.isNotEmpty)
              _PaginationControls(
                page: page,
                totalPages: totalPages,
                start: (page - 1) * _favoritesPageSize + 1,
                end: (page - 1) * _favoritesPageSize + visibleFavorites.length,
                total: filteredFavorites.length,
                onPrevious: page <= 1 ? null : () => _goToPage(page - 1),
                onNext: page >= totalPages ? null : () => _goToPage(page + 1),
              ),
          ]),
        ),
      ),
    ];
  }

  /// 翻頁後內容整批換掉,視線回到清單頂端才不會停在新一頁的中段。
  void _goToPage(int page) {
    setState(() => _page = page);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  bool get _hasActiveFilters => _typeFilter != 'all' || _regionFilter != 'all';

  String get _activeFilterSummary => [
    if (_typeFilter != 'all') _typeLabel(_typeFilter),
    if (_regionFilter != 'all') _regionFilter,
  ].join('、');

  void _setFilters({String? type, String? region}) => setState(() {
    _typeFilter = type ?? _typeFilter;
    _regionFilter = region ?? _regionFilter;
    _page = 1;
  });

  Future<void> _openFilters() {
    final counts = _regionCountsFor(
      ref.read(favoritesProvider).value ?? const [],
    );
    return showAppTaskSheet<void>(
      context,
      builder: (_) => _FavoritesFilterForm(
        initialType: _typeFilter,
        initialRegion: _regionFilter,
        regionCounts: counts,
        regionOptions: _regionOptionsFor(counts),
        onApply: (type, region) => _setFilters(type: type, region: region),
      ),
    );
  }

  Widget _filterChips(List<PoiFavorite> favorites) {
    final counts = _regionCountsFor(favorites);
    final regions = _regionOptionsFor(counts);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s3,
        TpSpacing.s4,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FilterChipRow(
            label: '類型',
            children: [
              for (final option in _typeFilterOptions)
                TpChip(
                  key: ValueKey('favorites-type-${option.key}'),
                  label: option.label,
                  selected: _typeFilter == option.key,
                  onPressed: () => _setFilters(type: option.key),
                ),
            ],
          ),
          if (regions.length > 1)
            _FilterChipRow(
              label: '地區',
              children: [
                for (final region in ['all', ...regions])
                  TpChip(
                    key: ValueKey('favorites-region-$region'),
                    label:
                        '${region == 'all' ? '全部' : region}  ${counts[region]}',
                    selected: _regionFilter == region,
                    onPressed: () => _setFilters(region: region),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  TpRootHeaderConfig _selectionHeader(List<PoiFavorite> favorites) {
    final shown = _filterFavorites(
      favorites,
      _searchQuery,
      _typeFilter,
      _regionFilter,
    );
    return TpRootHeaderConfig(
      title: const Text('選取收藏'),
      showAccount: false,
      leading: TpToolbarTextButton(
        key: const ValueKey('favorites-select-all'),
        label: '全選',
        onPressed: _deletingSelected || shown.isEmpty
            ? null
            : () => setState(
                () =>
                    _selectedIds = {for (final favorite in shown) favorite.id},
              ),
      ),
      actions: [
        TpToolbarConfirmButton(
          key: const ValueKey('favorites-select-done'),
          onPressed: _deletingSelected ? null : _finishSelecting,
        ),
      ],
    );
  }

  Widget _selectionBar() => TpNavigationGlassTitleSurface(
    key: const ValueKey('favorites-toolbar'),
    padding: const EdgeInsets.only(left: TpSpacing.s4, right: TpSpacing.s1),
    child: Wrap(
      spacing: TpSpacing.s3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(liveRegion: true, child: Text('已選 ${_selectedIds.length} 個')),
        TpButton(
          key: const ValueKey('favorites-delete-selected'),
          label: _deletingSelected ? '移除中' : '移除',
          onPressed: _deletingSelected ? null : _confirmDeleteSelected,
          icon: CupertinoIcons.delete,
          size: TpButtonSize.inline,
          role: TpButtonRole.destructive,
          busy: _deletingSelected,
        ),
      ],
    ),
  );

  Widget _favoriteRow(
    BuildContext context,
    WidgetRef ref,
    PoiFavorite favorite,
    bool selecting,
  ) {
    final card = PoiFavoriteCard(
      favorite: favorite,
      matchQuery: _searchQuery,
      selected: _selectedIds.contains(favorite.id),
      selectionMode: selecting,
      onSelectedChanged: _deletingSelected
          ? null
          : (_) => _toggleFavoriteSelection(favorite.id),
      onLongPress: selecting ? null : _favoriteMenuControllerFor(favorite).open,
      moreMenu: selecting ? null : _favoriteMenu(context, ref, favorite),
    );
    return Stack(
      key: ValueKey('favorite-row-${favorite.id}'),
      children: [
        selecting
            ? card
            : SwipeToDelete(
                dismissKey: ValueKey('favorite-dismiss-${favorite.id}'),
                actionLabel: '移除',
                onDelete: () => _removeFavorite(
                  context,
                  ref,
                  favorite,
                  source: TpDestructiveConfirmSource.direct,
                ),
                child: card,
              ),
        if (_deletingFavoriteIds.contains(favorite.id))
          Positioned.fill(
            child: Semantics(
              key: ValueKey('favorite-delete-progress-${favorite.id}'),
              container: true,
              liveRegion: true,
              label: '正在移除「${favorite.displayName}」',
              child: ColoredBox(
                color: Theme.of(
                  context,
                ).colorScheme.surface.withValues(alpha: 0.72),
                child: const Center(
                  child: CircularProgressIndicator.adaptive(),
                ),
              ),
            ),
          ),
      ],
    );
  }

  TpMoreMenuController _favoriteMenuControllerFor(PoiFavorite favorite) =>
      _favoriteMenuControllers.putIfAbsent(
        favorite.id,
        TpMoreMenuController.new,
      );

  /// 卡片「⋯」與長按共用的錨定選單：加入行程／選取，另組移除。
  Widget _favoriteMenu(
    BuildContext context,
    WidgetRef ref,
    PoiFavorite favorite,
  ) {
    return TpMoreMenuButton<_FavoriteContextAction>(
      key: ValueKey('favorite-card-more-${favorite.id}'),
      controller: _favoriteMenuControllerFor(favorite),
      tooltip: '收藏選項',
      plain: true,
      items: [
        TpActionItem(
          key: ValueKey('favorite-menu-add-${favorite.id}'),
          label: '加入行程',
          value: _FavoriteContextAction.addToTrip,
          icon: CupertinoIcons.calendar_badge_plus,
        ),
        TpActionItem(
          key: ValueKey('favorite-menu-select-${favorite.id}'),
          label: '選取',
          value: _FavoriteContextAction.select,
          icon: CupertinoIcons.check_mark_circled,
        ),
        TpActionItem(
          key: ValueKey('favorite-menu-delete-${favorite.id}'),
          label: '移除',
          value: _FavoriteContextAction.remove,
          icon: CupertinoIcons.delete,
          dividerBefore: true,
          role: TpActionRole.destructive,
        ),
      ],
      onSelected: (action) =>
          unawaited(_handleFavoriteAction(context, ref, favorite, action)),
    );
  }

  Future<void> _handleFavoriteAction(
    BuildContext context,
    WidgetRef ref,
    PoiFavorite favorite,
    _FavoriteContextAction action,
  ) async {
    switch (action) {
      case _FavoriteContextAction.addToTrip:
        await showAppTaskSheet<void>(
          context,
          builder: (_) => AddToTripScreen(
            args: AddToTripFavorite(
              favoriteId: favorite.id,
              displayName: favorite.displayName,
            ),
            poiType: favorite.poiType,
          ),
        );
      case _FavoriteContextAction.select:
        ref.read(favoritesSelectingProvider.notifier).start();
        _toggleFavoriteSelection(favorite.id);
      case _FavoriteContextAction.remove:
        await _removeFavorite(
          context,
          ref,
          favorite,
          source: TpDestructiveConfirmSource.menu,
        );
    }
  }

  void _clearAllFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _typeFilter = 'all';
      _regionFilter = 'all';
      _page = 1;
    });
  }

  void _toggleFavoriteSelection(int id) {
    setState(() {
      final next = Set<int>.from(_selectedIds);
      if (next.contains(id)) {
        next.remove(id);
      } else {
        next.add(id);
      }
      _selectedIds = next;
    });
  }

  void _finishSelecting() {
    if (_deletingSelected) return;
    setState(() => _selectedIds = {});
    ref.read(favoritesSelectingProvider.notifier).finish();
  }

  void _openExplore(BuildContext context) =>
      context.go('/favorites/explore', extra: exploreFromFavorites);

  Future<void> _confirmDeleteSelected() async {
    if (_confirmingSelected || _deletingSelected) return;
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    if (ids.any(_pendingFavoriteIds.contains)) return;
    final names = [
      for (final favorite
          in ref.read(favoritesProvider).value ?? const <PoiFavorite>[])
        if (ids.contains(favorite.id)) '「${favorite.displayName}」',
    ];

    _confirmingSelected = true;
    _pendingFavoriteIds.addAll(ids);
    try {
      final confirmed = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '移除 ${ids.length} 個收藏？',
        message: '將移除${names.join('、')}。移除後無法復原。',
        confirmLabel: '移除',
        cancelLabel: '保留',
      );
      if (!confirmed || !mounted) return;

      setState(() {
        _deletingSelected = true;
        _deletingFavoriteIds.addAll(ids);
      });
      final repository = ref.read(favoritesRepositoryProvider);
      final results = await Future.wait(
        ids.map((id) async {
          try {
            await repository.deleteFavorite(id);
            return (id: id, succeeded: true);
          } on Exception {
            return (id: id, succeeded: false);
          }
        }),
      );
      final succeededIds = {
        for (final result in results)
          if (result.succeeded) result.id,
      };
      final failedIds = {
        for (final result in results)
          if (!result.succeeded) result.id,
      };

      if (!mounted) return;
      setState(() {
        _hiddenFavoriteIds.addAll(succeededIds);
        _selectedIds = failedIds;
      });
      if (succeededIds.isNotEmpty) ref.invalidate(favoritesProvider);
      if (failedIds.isNotEmpty) {
        showAppError(
          context,
          '${failedIds.length} 個收藏移除失敗，資料仍保留。',
          onRetry: () => unawaited(_confirmDeleteSelected()),
        );
        return;
      }

      HapticFeedback.mediumImpact();
      ref.read(favoritesSelectingProvider.notifier).finish();
      showAppNotice(context, '已移除 ${succeededIds.length} 個收藏');
    } finally {
      _confirmingSelected = false;
      _pendingFavoriteIds.removeAll(ids);
      if (mounted) {
        setState(() {
          _deletingSelected = false;
          _deletingFavoriteIds.removeAll(ids);
        });
      }
    }
  }

  Future<void> _removeFavorite(
    BuildContext context,
    WidgetRef ref,
    PoiFavorite favorite, {
    required TpDestructiveConfirmSource source,
  }) async {
    if (!_pendingFavoriteIds.add(favorite.id)) return;
    try {
      final confirmed = await showAppDestructiveConfirm(
        context,
        source: source,
        title: '移除「${favorite.displayName}」？',
        message: '將從收藏移除「${favorite.displayName}」。移除後無法復原。',
        confirmLabel: '移除',
        cancelLabel: '保留',
      );
      if (!confirmed || !context.mounted) return;

      setState(() => _deletingFavoriteIds.add(favorite.id));
      await ref.read(favoritesRepositoryProvider).deleteFavorite(favorite.id);
      if (!mounted) return;
      setState(() {
        _hiddenFavoriteIds.add(favorite.id);
        _selectedIds = Set<int>.from(_selectedIds)..remove(favorite.id);
      });
      ref.invalidate(favoritesProvider);
      HapticFeedback.mediumImpact();
      if (!context.mounted) return;
      showAppNotice(context, '已移除「${favorite.displayName}」');
    } on Exception {
      if (!context.mounted) return;
      showAppError(
        context,
        '無法移除「${favorite.displayName}」，收藏仍保留。',
        onRetry: () => unawaited(
          _removeFavorite(
            context,
            ref,
            favorite,
            source: TpDestructiveConfirmSource.direct,
          ),
        ),
      );
    } finally {
      _pendingFavoriteIds.remove(favorite.id);
      if (mounted) {
        setState(() => _deletingFavoriteIds.remove(favorite.id));
      }
    }
  }
}

class _FavoritesFilterForm extends StatefulWidget {
  const _FavoritesFilterForm({
    required this.initialType,
    required this.initialRegion,
    required this.regionCounts,
    required this.regionOptions,
    required this.onApply,
  });

  final String initialType;
  final String initialRegion;
  final Map<String, int> regionCounts;
  final List<String> regionOptions;
  final void Function(String type, String region) onApply;

  @override
  State<_FavoritesFilterForm> createState() => _FavoritesFilterFormState();
}

class _FavoritesFilterFormState extends State<_FavoritesFilterForm> {
  late String _type = widget.initialType;
  late String _region = widget.initialRegion;
  var _applied = false;

  Future<void> _apply() async {
    widget.onApply(_type, _region);
    setState(() => _applied = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  @override
  Widget build(BuildContext context) => AppFormPage(
    title: '篩選收藏',
    hasChanges:
        !_applied &&
        (_type != widget.initialType || _region != widget.initialRegion),
    action: AppFormAction(
      label: '套用',
      key: const ValueKey('favorites-filter-apply'),
      onPressed: _apply,
    ),
    children: [
      _FilterChipRow(
        label: '類型',
        showLabel: false,
        children: [
          for (final option in _typeFilterOptions)
            TpChip(
              key: ValueKey('favorites-type-${option.key}'),
              label: option.label,
              selected: _type == option.key,
              onPressed: () => setState(() => _type = option.key),
            ),
        ],
      ),
      const SizedBox(height: TpSpacing.s4),
      if (widget.regionOptions.length > 1)
        TpFormSection(
          title: '地區',
          children: [
            for (final region in ['all', ...widget.regionOptions])
              TpFormChoiceRow(
                key: ValueKey('favorites-region-$region'),
                label: region == 'all' ? '全部' : region,
                value: '${widget.regionCounts[region] ?? 0}',
                selected: _region == region,
                onSelected: () => setState(() => _region = region),
              ),
          ],
        ),
      TpFormSection(
        children: [
          TpFormRow(
            key: const ValueKey('favorites-filter-reset'),
            label: '重設',
            role: TpFormRowRole.action,
            enabled: _type != 'all' || _region != 'all',
            onTap: () => setState(() {
              _type = 'all';
              _region = 'all';
            }),
          ),
        ],
      ),
    ],
  );
}

class _FilterChipRow extends StatelessWidget {
  const _FilterChipRow({
    required this.label,
    required this.children,
    this.showLabel = true,
  });

  final String label;
  final List<Widget> children;
  final bool showLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: '$label篩選',
    child: Wrap(
      spacing: TpSpacing.s2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showLabel)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: TpSpacing.s1),
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
        ...children,
      ],
    ),
  );
}

class _FilterCondition extends StatelessWidget {
  const _FilterCondition({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: ValueKey('favorites-condition-$label'),
    onPressed: onClear,
    iconAlignment: IconAlignment.end,
    icon: Icon(CupertinoIcons.xmark, size: 16, semanticLabel: '清除$label篩選'),
    label: Text(label),
  );
}

String _typeLabel(String key) =>
    _typeFilterOptions.firstWhere((option) => option.key == key).label;

List<PoiFavorite> _filterFavorites(
  List<PoiFavorite> favorites,
  String rawQuery,
  String typeFilter,
  String regionFilter,
) {
  final query = rawQuery.trim().toLowerCase();

  return favorites.where((favorite) {
    if (typeFilter != 'all' &&
        mapGooglePrimaryTypeToPoiType(favorite.poiType) != typeFilter) {
      return false;
    }
    if (regionFilter != 'all' &&
        _deriveRegion(favorite.poiAddress) != regionFilter) {
      return false;
    }
    if (query.isEmpty) return true;

    final haystack = [
      favorite.displayName,
      favorite.poiAddress,
      favorite.note,
    ].whereType<String>().join(' ').toLowerCase();
    return haystack.contains(query);
  }).toList();
}

List<PoiFavorite> _sortFavorites(
  List<PoiFavorite> favorites,
  _FavoriteSort sort,
) {
  final result = List<PoiFavorite>.of(favorites);
  switch (sort) {
    case _FavoriteSort.newest:
      result.sort((a, b) => _favoriteDate(b).compareTo(_favoriteDate(a)));
    case _FavoriteSort.oldest:
      result.sort((a, b) => _favoriteDate(a).compareTo(_favoriteDate(b)));
    case _FavoriteSort.name:
      result.sort((a, b) => a.displayName.compareTo(b.displayName));
    case _FavoriteSort.region:
      result.sort((a, b) {
        final byRegion = _deriveRegion(
          a.poiAddress,
        ).compareTo(_deriveRegion(b.poiAddress));
        return byRegion != 0
            ? byRegion
            : a.displayName.compareTo(b.displayName);
      });
  }
  return result;
}

DateTime _favoriteDate(PoiFavorite favorite) =>
    DateTime.tryParse(favorite.favoritedAt) ??
    DateTime.fromMillisecondsSinceEpoch(0);

Map<String, int> _regionCountsFor(List<PoiFavorite> favorites) {
  final counts = <String, int>{'all': favorites.length};
  for (final favorite in favorites) {
    final region = _deriveRegion(favorite.poiAddress);
    counts[region] = (counts[region] ?? 0) + 1;
  }
  return counts;
}

List<String> _regionOptionsFor(Map<String, int> counts) {
  final options = counts.keys.where((key) => key != 'all').toList();
  options.sort((a, b) {
    final byCount = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
    if (byCount != 0) return byCount;
    return a.compareTo(b);
  });
  return options;
}

String _deriveRegion(String? address) {
  if (address == null || address.isEmpty) return '其他';
  for (final rule in _regionRules) {
    if (rule.key.hasMatch(address)) return rule.value;
  }
  return '其他';
}

class _TypeFilterOption {
  const _TypeFilterOption({required this.key, required this.label});

  final String key;
  final String label;
}

enum _FavoriteContextAction { addToTrip, select, remove }

enum _FavoriteSort {
  newest('最近加入'),
  oldest('最早加入'),
  name('名稱'),
  region('地區');

  const _FavoriteSort(this.label);

  final String label;
}

enum _FavoriteHeaderAction {
  sortNewest,
  sortOldest,
  sortName,
  sortRegion,
  select,
}

class _FavoritesSectionHeader extends StatelessWidget {
  const _FavoritesSectionHeader({
    super.key,
    required this.title,
    required this.count,
  });

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
      child: Semantics(
        key: const ValueKey('favorites-result-summary'),
        container: true,
        liveRegion: true,
        header: true,
        label: '$title，$count 個地點',
        excludeSemantics: true,
        child: Text(
          '$title · $count 個地點',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _PaginationControls extends StatelessWidget {
  const _PaginationControls({
    required this.page,
    required this.totalPages,
    required this.start,
    required this.end,
    required this.total,
    required this.onPrevious,
    required this.onNext,
  });

  final int page;
  final int totalPages;
  final int start;
  final int end;
  final int total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('favorites-pagination'),
      padding: const EdgeInsets.only(top: TpSpacing.s2),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('favorites-page-prev'),
            tooltip: '上一頁',
            onPressed: onPrevious,
            icon: const Icon(CupertinoIcons.chevron_left),
          ),
          Expanded(
            child: Semantics(
              key: const ValueKey('favorites-page-summary'),
              container: true,
              liveRegion: true,
              label: '第 $page / $totalPages 頁，顯示第 $start 至 $end 個',
              excludeSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$start-$end / $total'),
                  Text('第 $page / $totalPages 頁'),
                ],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('favorites-page-next'),
            tooltip: '下一頁',
            onPressed: onNext,
            icon: const Icon(CupertinoIcons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _NoSearchResult extends StatelessWidget {
  const _NoSearchResult({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TpSpacing.s6),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              key: const ValueKey('favorites-result-summary'),
              container: true,
              liveRegion: true,
              label: '搜尋結果，0 個地點，目前的篩選沒有符合的收藏',
              excludeSemantics: true,
              child: Text('目前的篩選沒有符合的收藏', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: TpSpacing.s3),
            TextButton(
              key: const ValueKey('favorites-search-no-match-clear'),
              onPressed: onClear,
              child: const Text('清除篩選'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountHero extends StatelessWidget {
  const _CountHero({required this.favorites});

  final List<PoiFavorite> favorites;

  @override
  Widget build(BuildContext context) {
    final counts = _regionCountsFor(favorites);
    final regions = _regionOptionsFor(counts).take(3);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        0,
      ),
      child: TpBrandHero(
        key: const ValueKey('favorites-hero'),
        eyebrow: '我的收藏',
        eyebrowIcon: CupertinoIcons.heart_fill,
        title: '${favorites.length} 個地點',
        subtitle: [
          for (final region in regions) '$region ${counts[region]}',
        ].join(' · '),
      ),
    );
  }
}

/// 空清單 hero 文案。
class _EmptyHero extends StatelessWidget {
  const _EmptyHero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('還沒有收藏的地點', style: theme.textTheme.titleLarge),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '探索並收藏喜歡的地點。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s4),
          TpButton(
            key: const ValueKey('favorites-empty-explore'),
            label: '去探索',
            onPressed: () =>
                context.go('/favorites/explore', extra: exploreFromFavorites),
            icon: CupertinoIcons.search,
          ),
        ],
      ),
    );
  }
}

/// 載入失敗：文案 + 重試。
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('載入失敗', style: theme.textTheme.titleMedium),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '無法取得收藏清單，請檢查網路後再試一次。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s4),
          FilledButton(onPressed: onRetry, child: const Text('重試')),
        ],
      ),
    );
  }
}
