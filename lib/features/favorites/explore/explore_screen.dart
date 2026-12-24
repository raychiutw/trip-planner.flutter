import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_form_page.dart';
import '../../../app/right_pane.dart';
import '../../../app/app_feedback.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../models/add_to_trip.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_field_hint.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_state_view.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../add_to_trip/add_to_trip_screen.dart';
import 'explore_controller.dart';
import 'poi_search_card.dart';

const List<String> _popularRegions = [
  kAllRegions,
  '沖繩',
  '東京',
  '京都',
  '首爾',
  '台北',
];
const String _kCustomRegion = '__custom__';

/// 離清單底部不到這個距離就載入下一頁，與 Web 相同。
const _loadMoreDistance = 200.0;

const exploreFromFavorites = 'from-favorites';

const _suggestions = ['沖繩美麗海水族館', '首里城', '國際通', '古宇利大橋', '美國村'];

/// 探索畫面：推薦景點與搜尋 POI + region/分類 filter + heart 收藏 toggle。
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key, this.fromFavorites = false});

  final bool fromFavorites;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  late final TextEditingController _searchController;

  ExploreController get _controller =>
      ref.read(exploreControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(exploreControllerProvider).query,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_controller.ensureSavedLoaded());
      unawaited(_controller.open());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _submitSearch() {
    unawaited(_controller.search(_searchController.text));
    FocusScope.of(context).unfocus();
  }

  void _searchChanged(String text) =>
      text.isEmpty ? _controller.clearSearch() : _controller.clearQueryError();

  void _searchSuggestion(String suggestion) {
    _searchController.text = suggestion;
    _submitSearch();
  }

  void _backToRecommendations() {
    _searchController.clear();
    unawaited(_controller.clearSearch());
  }

  Future<void> _openCustomRegion() => showAppTaskSheet<void>(
    context,
    builder: (_) => _CustomRegionForm(
      onSubmitted: (region) => unawaited(_controller.setRegion(region)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(exploreControllerProvider);
    final categories = state.fineCategories;
    final inlineCategories = categories.take(4).toList();
    final overflowCategories = categories.skip(4).toList();
    final selectedOverflow = overflowCategories
        .where((category) => category.label == state.category)
        .firstOrNull;

    ref.listen(exploreControllerProvider.select((s) => s.favoriteError), (
      prev,
      next,
    ) {
      if (next != null && next != prev) showAppError(context, next);
    });

    final compact =
        AppPaneLayout.forWidth(MediaQuery.sizeOf(context).width) ==
        AppPaneLayout.compact;
    return Scaffold(
      appBar: TpAppBar(
        role: compact || widget.fromFavorites
            ? TpAppBarRole.detail
            : TpAppBarRole.standalone,
        title: const Text('探索'),
      ).withSidebarButton(),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.conversation,
        contentKey: const ValueKey('explore-content'),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                TpSpacing.s2,
                TpSpacing.s4,
                TpSpacing.s2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSearchField(
                    fieldKey: const ValueKey('explore-search-field'),
                    controller: _searchController,
                    placeholder: '搜尋地點',
                    semanticLabel: '搜尋地點',
                    onChanged: _searchChanged,
                    onSubmitted: (_) => _submitSearch(),
                  ),
                  if (state.queryError case final error?)
                    Semantics(
                      liveRegion: true,
                      child: TpFieldHint(
                        error,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (state.searching) ...[
                    const SizedBox(height: TpSpacing.s1),
                    const TpProgressBar(height: 2, semanticLabel: '搜尋中'),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                0,
                TpSpacing.s4,
                TpSpacing.s2,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _regionPill(state.region),
              ),
            ),
            SizedBox(
              height: scaledTapMin(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                itemCount:
                    1 +
                    inlineCategories.length +
                    (overflowCategories.isEmpty ? 0 : 1),
                separatorBuilder: (_, _) => const SizedBox(width: TpSpacing.s2),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _categoryChip(
                      key: const ValueKey('explore-category-all'),
                      label: '全部',
                      count: state.results.isEmpty
                          ? null
                          : state.results.length,
                      selected: state.category == 'all',
                      onSelected: () => _controller.setCategory('all'),
                    );
                  }
                  if (index <= inlineCategories.length) {
                    final category = inlineCategories[index - 1];
                    return _categoryChip(
                      key: ValueKey('explore-category-${category.label}'),
                      label: category.label,
                      count: category.count,
                      selected: state.category == category.label,
                      onSelected: () => _controller.setCategory(category.label),
                    );
                  }
                  return _moreCategoriesMenu(
                    overflowCategories,
                    selectedOverflow: selectedOverflow,
                    currentCategory: state.category,
                  );
                },
              ),
            ),
            Expanded(child: _buildBody(context, state)),
          ],
        ),
      ),
    );
  }

  Widget _categoryChip({
    required Key key,
    required String label,
    required int? count,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return TpChip(
      key: key,
      label: count == null ? label : '$label  $count',
      selected: selected,
      onPressed: onSelected,
    );
  }

  /// 「更多」chip 展開的錨定選單：分類是值選項，只以勾選標示目前分類，不配圖示。
  Widget _moreCategoriesMenu(
    List<ExploreCategory> categories, {
    required ExploreCategory? selectedOverflow,
    required String currentCategory,
  }) {
    return TpMoreMenuButton<String>(
      tooltip: '更多分類',
      onSelected: (selected) => _controller.setCategory(selected),
      items: [
        for (final category in categories)
          TpActionItem(
            key: ValueKey('explore-category-menu-${category.label}'),
            label: '${category.label}  ${category.count}',
            value: category.label,
            selected: category.label == currentCategory,
          ),
      ],
      triggerBuilder: (context, onPressed) => _categoryChip(
        key: const ValueKey('explore-more-categories'),
        label: selectedOverflow?.label ?? '更多',
        count: selectedOverflow?.count,
        selected: selectedOverflow != null,
        onSelected: onPressed ?? () {},
      ),
    );
  }

  Widget _regionPill(String region) {
    final options = [..._popularRegions];
    if (region != kAllRegions && !options.contains(region)) {
      options.insert(1, region);
    }
    return TpMoreMenuButton<String>(
      tooltip: '切換搜尋地區',
      onSelected: (selected) {
        if (selected == _kCustomRegion) {
          _openCustomRegion();
        } else {
          unawaited(_controller.setRegion(selected));
        }
      },
      // 地區是值選項：只以勾選標示目前地區，不配圖示；自訂地區是動作才有字符。
      items: [
        for (final option in options)
          TpActionItem(
            value: option,
            label: option,
            selected: option == region,
          ),
        const TpActionItem(
          value: _kCustomRegion,
          label: '自訂地區…',
          icon: CupertinoIcons.add,
          dividerBefore: true,
        ),
      ],
      triggerBuilder: (context, onPressed) => Center(
        widthFactor: 1,
        heightFactor: 1,
        child: TextButton.icon(
          key: const ValueKey('explore-region'),
          onPressed: onPressed,
          icon: const Icon(CupertinoIcons.location_solid, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: TpSpacing.s1,
            children: [
              Flexible(child: Text(region)),
              const Icon(CupertinoIcons.chevron_down, size: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ExploreState state) {
    if (state.results.isEmpty) {
      if (state.searching || !state.loaded) {
        return const AppListLoadingSkeleton(key: ValueKey('explore-loading'));
      }
      return SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: _message(state),
      );
    }

    final filtered = state.filteredResults;
    final list = SingleChildScrollView(
      key: const ValueKey('explore-results-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(
        TpSpacing.s4,
      ).add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.errorMessage case final error?) ...[
            TpInlineBanner(
              message: '搜尋失敗，仍顯示先前結果。\n$error',
              action: TextButton(
                onPressed: _controller.retry,
                child: const Text('重新搜尋'),
              ),
            ),
            const SizedBox(height: TpSpacing.s4),
          ],
          TpFormSection(
            title: state.showsSearchResults ? '搜尋結果' : '推薦景點',
            children: [
              for (final poi in filtered)
                PoiSearchCard(
                  key: ValueKey('explore-result-${poi.placeId}'),
                  poi: poi,
                  isSaved: state.isSaved(poi),
                  isSaving: state.savingPlaceIds.contains(poi.placeId),
                  onToggleFavorite: () {
                    HapticFeedback.selectionClick();
                    unawaited(_controller.toggleFavorite(poi));
                  },
                  onAddToTrip: () => showAppTaskSheet<void>(
                    context,
                    builder: (_) =>
                        AddToTripScreen(args: AddToTripDirect(poi: poi)),
                  ),
                ),
            ],
          ),
          ..._more(context, state),
        ],
      ),
    );
    return KeyedSubtree(
      key: ValueKey(state.resultsScope),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (scroll) {
          if (scroll.metrics.extentAfter < _loadMoreDistance &&
              state.loadMoreError == null) {
            unawaited(_controller.loadMore());
          }
          return false;
        },
        child: list,
      ),
    );
  }

  List<Widget> _more(BuildContext context, ExploreState state) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (!state.hasMore) {
      return [
        Text(
          '已顯示全部 ${state.results.length} 筆結果',
          key: const ValueKey('explore-results-end'),
          textAlign: TextAlign.center,
          style: note,
        ),
      ];
    }
    final error = state.loadMoreError;
    return [
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: TpSpacing.s3),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '載入更多失敗。$error',
              textAlign: TextAlign.center,
              style: note?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        ),
      TpButton(
        key: const ValueKey('explore-load-more'),
        label: error != null
            ? '重試載入更多'
            : state.loadingMore
            ? '載入更多…'
            : '載入更多',
        size: TpButtonSize.wide,
        role: TpButtonRole.secondary,
        icon: error == null ? CupertinoIcons.chevron_down : null,
        busy: state.loadingMore,
        onPressed: _controller.loadMore,
      ),
    ];
  }

  Widget _message(ExploreState state) {
    final error = state.errorMessage;
    if (state.query.isNotEmpty) {
      return error == null
          ? TpStateView(
              kind: TpStateKind.noResults,
              title: '沒有找到「${state.query}」的結果',
              message: '換個關鍵字試試？',
              actionLabel: '回到推薦',
              onAction: _backToRecommendations,
            )
          : _failure('搜尋失敗', error);
    }
    return Column(
      children: [
        if (error == null)
          const TpStateView(
            kind: TpStateKind.noResults,
            title: '試試這些',
            message: '看起來這個地區暫時沒結果，點下方建議或自行搜尋。',
          )
        else
          _failure('搜尋暫時失敗', error),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            0,
            TpSpacing.s4,
            TpSpacing.s6,
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: TpSpacing.s2,
            children: [
              for (final suggestion in _suggestions)
                TpChip(
                  key: ValueKey('explore-suggestion-$suggestion'),
                  label: suggestion,
                  onPressed: () => _searchSuggestion(suggestion),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _failure(String title, String reason) => Semantics(
    liveRegion: true,
    child: TpStateView(
      kind: TpStateKind.error,
      title: title,
      message: reason,
      actionLabel: '重新搜尋',
      onAction: _controller.retry,
    ),
  );
}

class _CustomRegionForm extends StatefulWidget {
  const _CustomRegionForm({required this.onSubmitted});

  final ValueChanged<String> onSubmitted;

  @override
  State<_CustomRegionForm> createState() => _CustomRegionFormState();
}

class _CustomRegionFormState extends State<_CustomRegionForm> {
  final _region = TextEditingController();
  var _submitted = false;

  @override
  void dispose() {
    _region.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitted) return;
    final region = _region.text.trim();
    setState(() => _submitted = true);
    widget.onSubmitted(region.isEmpty ? kAllRegions : region);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  @override
  Widget build(BuildContext context) => AppFormPage(
    title: '自訂地區',
    hasChanges: _region.text.isNotEmpty && !_submitted,
    action: AppFormAction(label: '切換', onPressed: _submit),
    children: [
      TpFormSection(
        title: '地區名稱',
        footer: '搜尋時會以這個地區為中心。',
        children: [
          TpFormTextField(
            fieldKey: const ValueKey('explore-custom-region-field'),
            controller: _region,
            label: '地區名稱',
            hint: '例如：大阪、曼谷、巴黎',
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
    ],
  );
}
