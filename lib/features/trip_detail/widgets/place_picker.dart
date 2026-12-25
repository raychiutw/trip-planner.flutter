import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../api/favorites_repository.dart';
import '../../../api/poi_repository.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/error_message.dart';
import '../../../models/day.dart';
import '../../../models/entry.dart';
import '../../../models/poi_favorite.dart';
import '../../../models/poi_search_result.dart';
import '../../../models/poi_type.dart';
import '../../../models/trip.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_app_bar.dart' show TpMoreMenuButton;
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_picker_field.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../favorites/explore/explore_controller.dart'
    show kAllRegions, kPopularRegions;
import '../../map/map_adapter.dart';

enum PlaceCategory { all, attraction, food, hotel, shopping }

const _categoryChips = [
  (PlaceCategory.all, '全部'),
  (PlaceCategory.attraction, '景點'),
  (PlaceCategory.food, '美食'),
  (PlaceCategory.hotel, '住宿'),
  (PlaceCategory.shopping, '購物'),
];

typedef _PlaceQuery = ({String text, String region});

class PlacePickerController extends ChangeNotifier {
  PlacePickerController({
    required PoiRepository Function() pois,
    required FavoritesRepository Function() favorites,
    this.single = false,
    String? region,
  }) : _pois = pois,
       _favoritesRepository = favorites,
       _region = _normaliseRegion(region) {
    search.addListener(_searchTextChanged);
  }

  final PoiRepository Function() _pois;
  final FavoritesRepository Function() _favoritesRepository;
  final bool single;

  final search = TextEditingController();
  final favoriteSearch = TextEditingController();

  final _found = <_PlaceQuery, List<PoiSearchResult>>{};
  final _pending = <_PlaceQuery>{};
  _PlaceQuery? _submitted;
  ({_PlaceQuery query, String message})? _searchFailure;
  late String _searchText = _query.text;
  final _selectedPois = <String, PoiSearchResult>{};
  final _typeOverrides = <String, String>{};
  List<PoiFavorite> _favorites = const [];
  bool _favoritesLoaded = false;
  bool _favoritesLoading = false;
  String? _favoritesError;
  final _selectedFavoriteIds = <int>{};
  String _region;
  PlaceCategory _category = PlaceCategory.all;
  bool _disposed = false;

  List<PoiSearchResult> get selectedPois =>
      _selectedPois.values.toList(growable: false);

  List<PoiFavorite> get selectedFavorites => _favorites
      .where((favorite) => _selectedFavoriteIds.contains(favorite.id))
      .toList(growable: false);

  _PlaceQuery get _query => (text: search.text.trim(), region: _region);

  bool get _canSearch => _query.text.length >= 2;

  List<PoiSearchResult> get _results => _found[_shown] ?? const [];

  _PlaceQuery? get _shown => _submitted == _query ? _submitted : null;

  bool get _searching => _pending.contains(_shown);

  String? get _searchError => _shown != null && _searchFailure?.query == _shown
      ? _searchFailure!.message
      : null;

  bool get _searchedEmpty => _found[_shown]?.isEmpty ?? false;

  int get selectedCount => _selectedPois.length + _selectedFavoriteIds.length;

  String poiTypeOf(PoiSearchResult poi) =>
      _typeOverrides[poi.placeId] ??
      mapGooglePrimaryTypeToPoiType(poi.category);

  void removePoi(String placeId) {
    _selectedPois.remove(placeId);
    _typeOverrides.remove(placeId);
    notifyListeners();
  }

  void removeFavorite(int id) {
    _selectedFavoriteIds.remove(id);
    notifyListeners();
  }

  void _setPoiType(String placeId, String type) {
    _typeOverrides[placeId] = type;
    notifyListeners();
  }

  void _setRegion(String region) {
    if (region == _region) return;
    _region = region;
    if (_found.containsKey(_query)) _submitted = _query;
    notifyListeners();
  }

  void _searchTextChanged() {
    if (_query.text == _searchText) return;
    _searchText = _query.text;
    notifyListeners();
  }

  void _setCategory(PlaceCategory category) {
    _category = category;
    notifyListeners();
  }

  void _togglePoi(PoiSearchResult poi) {
    if (single) {
      _selectedFavoriteIds.clear();
      _selectedPois
        ..clear()
        ..[poi.placeId] = poi;
      notifyListeners();
    } else if (_selectedPois.containsKey(poi.placeId)) {
      removePoi(poi.placeId);
    } else {
      _selectedPois[poi.placeId] = poi;
      notifyListeners();
    }
  }

  void _toggleFavorite(PoiFavorite favorite) {
    if (single) {
      _selectedPois.clear();
      _selectedFavoriteIds
        ..clear()
        ..add(favorite.id);
    } else if (!_selectedFavoriteIds.remove(favorite.id)) {
      _selectedFavoriteIds.add(favorite.id);
    }
    notifyListeners();
  }

  Future<void> searchPois() async {
    if (!_canSearch) return;
    final query = _query;
    _submitted = query;
    _searchFailure = null;
    if (_found.containsKey(query) || !_pending.add(query)) {
      notifyListeners();
      return;
    }
    notifyListeners();
    try {
      _found[query] = await _pois().searchPois(
        q: query.text,
        limit: 20,
        region: query.region == kAllRegions ? null : query.region,
      );
    } on Exception catch (error) {
      _searchFailure = (
        query: query,
        message: mapsQuotaMessage(error) ?? '搜尋失敗，請稍後再試',
      );
    }
    _pending.remove(query);
    if (!_disposed) notifyListeners();
  }

  Future<void> loadFavorites({bool force = false}) async {
    if (_favoritesLoading || (_favoritesLoaded && !force)) return;
    _favoritesLoading = true;
    _favoritesError = null;
    notifyListeners();
    try {
      final favorites = await _favoritesRepository().fetchFavorites();
      if (_disposed) return;
      _favorites = favorites;
      _favoritesLoaded = true;
    } on Exception {
      if (_disposed) return;
      _favoritesError = '載入收藏失敗，請稍後再試';
    }
    _favoritesLoading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    search.dispose();
    favoriteSearch.dispose();
    super.dispose();
  }
}

/// 這天最後一個停留點 → 行程目的地 → 東京車站，與 Web 相同。
TripMapPoint placePickerCenter({TripDay? day, Trip? trip}) {
  for (final entry in (day?.timeline ?? const <TimelineEntry>[]).reversed) {
    if (entry.master case EntryPoiInfo(:final lat?, :final lng?)) {
      return TripMapPoint(lat, lng);
    }
  }
  for (final destination in trip?.destinations ?? const <TripDestination>[]) {
    if (destination case TripDestination(:final lat?, :final lng?)) {
      return TripMapPoint(lat, lng);
    }
  }
  return const TripMapPoint(35.6812, 139.7671);
}

class PlaceSearchList extends StatelessWidget {
  const PlaceSearchList({
    super.key,
    required this.controller,
    this.enabled = true,
  });

  final PlacePickerController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final visible = controller._results
          .where((poi) => _matchesCategory(poi.category, controller._category))
          .toList(growable: false);
      final visibleIds = {for (final poi in visible) poi.placeId};
      final earlier = controller.selectedPois
          .where((poi) => !visibleIds.contains(poi.placeId))
          .toList(growable: false);
      final selectedHere = visible
          .where((poi) => controller._selectedPois.containsKey(poi.placeId))
          .length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            fieldKey: const ValueKey('entry-add-search-field'),
            controller: controller.search,
            placeholder: '搜尋地點',
            enabled: enabled,
            onSubmitted: (_) => controller.searchPois(),
          ),
          if (controller._searching) ...[
            const SizedBox(height: TpSpacing.s1),
            const TpProgressBar(height: 2, semanticLabel: '搜尋中'),
          ],
          const SizedBox(height: TpSpacing.s2),
          _regionMenu(),
          _CategoryFilter(
            selected: controller._category,
            onSelected: controller._setCategory,
          ),
          const SizedBox(height: TpSpacing.s3),
          if (controller._searchError case final error?)
            PlaceListMessage(
              error,
              key: const ValueKey('place-search-error'),
              onRetry: enabled ? controller.searchPois : null,
            )
          else if (controller._searchedEmpty)
            const PlaceListMessage('找不到符合的地點，可以改用「自訂」。')
          else if (!controller._canSearch)
            PlaceListMessage(
              controller.single
                  ? '輸入至少 2 個字，再按「搜尋」。'
                  : '輸入至少 2 個字，再按「搜尋」。可以一次選好幾個。',
            )
          else if (controller._shown == null)
            _submitButton()
          else if (visible.isEmpty && !controller._searching)
            const PlaceListMessage('沒有符合分類的搜尋結果'),
          if (visible.isNotEmpty)
            TpFormSection(
              title: selectedHere == 0 || controller.single
                  ? '搜尋結果'
                  : '已選 $selectedHere 個',
              children: [for (final poi in visible) _poiRow(poi)],
            ),
          if (earlier.isNotEmpty)
            TpFormSection(
              title: controller.single ? '已選的地點' : '其他已選的地點',
              children: [for (final poi in earlier) _poiRow(poi)],
            ),
        ],
      );
    },
  );

  Widget _submitButton() {
    final query = controller._query;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
      child: TextButton(
        key: const ValueKey('place-search-submit'),
        onPressed: enabled ? controller.searchPois : null,
        child: Text(
          query.region == kAllRegions
              ? '搜尋「${query.text}」'
              : '在「${query.region}」搜尋「${query.text}」',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _poiRow(PoiSearchResult poi) {
    final selected = controller._selectedPois.containsKey(poi.placeId);
    final type = controller.poiTypeOf(poi);
    return _PlaceRow(
      key: ValueKey('entry-add-poi-${poi.placeId}'),
      name: poi.name,
      address: poi.address,
      typeLabel: kPoiTypeLabels[type] ?? type,
      single: controller.single,
      selected: selected,
      onToggle: enabled ? () => controller._togglePoi(poi) : null,
      typePicker: selected && !controller.single
          ? TpPickerField<String>(
              key: ValueKey('entry-add-poi-type-${poi.placeId}'),
              label: '類型',
              compact: true,
              value: type,
              options: kPoiTypeLabels,
              onChanged: enabled
                  ? (next) => controller._setPoiType(poi.placeId, next)
                  : null,
            )
          : null,
    );
  }

  Widget _regionMenu() => Align(
    alignment: Alignment.centerLeft,
    child: TpMoreMenuButton<String>(
      tooltip: '切換搜尋地區',
      onSelected: controller._setRegion,
      // 地區是值選項：只以勾選標示目前地區，不配圖示。
      items: [
        for (final option in _regionOptionsFor(controller._region))
          TpActionItem(
            value: option,
            label: option,
            selected: option == controller._region,
          ),
      ],
      triggerBuilder: (context, onPressed) => Center(
        widthFactor: 1,
        heightFactor: 1,
        child: TextButton.icon(
          onPressed: enabled ? onPressed : null,
          icon: const Icon(CupertinoIcons.location_solid, size: 16),
          label: Text(controller._region),
        ),
      ),
    ),
  );
}

class FavoritePlaceList extends StatelessWidget {
  const FavoritePlaceList({
    super.key,
    required this.controller,
    this.enabled = true,
  });

  final PlacePickerController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.favoriteSearch]),
    builder: (context, _) {
      final favorites = controller._favorites;
      final query = controller.favoriteSearch.text.trim().toLowerCase();
      final visible = favorites
          .where(
            (favorite) =>
                _matchesCategory(favorite.poiType, controller._category) &&
                '${favorite.displayName} ${favorite.poiAddress ?? ''}'
                    .toLowerCase()
                    .contains(query),
          )
          .toList(growable: false);
      final selected = controller._selectedFavoriteIds;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            fieldKey: const ValueKey('entry-add-favorite-search'),
            controller: controller.favoriteSearch,
            placeholder: '搜尋收藏',
            enabled: enabled,
          ),
          const SizedBox(height: TpSpacing.s2),
          _CategoryFilter(
            selected: controller._category,
            onSelected: controller._setCategory,
          ),
          const SizedBox(height: TpSpacing.s3),
          if (controller._favoritesLoading && !controller._favoritesLoaded)
            const SizedBox(
              height: 180,
              child: AppListLoadingSkeleton(
                key: ValueKey('entry-favorites-loading'),
                itemCount: 1,
              ),
            )
          else if (controller._favoritesError case final error?)
            PlaceListMessage(
              error,
              key: const ValueKey('place-favorites-error'),
              onRetry: () => controller.loadFavorites(force: true),
            )
          else if (visible.isEmpty)
            PlaceListMessage(
              favorites.isEmpty
                  ? '還沒有收藏的地點'
                  : query.isEmpty
                  ? '沒有符合分類的收藏'
                  : '找不到符合的收藏',
            ),
          if (visible.isNotEmpty)
            TpFormSection(
              title: selected.isEmpty || controller.single
                  ? '收藏的地點'
                  : '已選 ${selected.length} 個',
              children: [
                for (final favorite in visible)
                  _PlaceRow(
                    key: ValueKey('entry-add-favorite-${favorite.id}'),
                    name: favorite.displayName,
                    address: favorite.poiAddress,
                    typeLabel:
                        kPoiTypeLabels[mapGooglePrimaryTypeToPoiType(
                          favorite.poiType,
                        )] ??
                        '',
                    single: controller.single,
                    selected: selected.contains(favorite.id),
                    onToggle: enabled
                        ? () => controller._toggleFavorite(favorite)
                        : null,
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// 清單位置的說明：開始搜尋的提示、沒有結果、載入失敗。
class PlaceListMessage extends StatelessWidget {
  const PlaceListMessage(this.message, {super.key, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TpSpacing.s4,
      TpSpacing.s2,
      TpSpacing.s4,
      TpSpacing.s5,
    ),
    child: Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: TpSpacing.s3),
          TextButton(
            key: const ValueKey('place-list-retry'),
            onPressed: onRetry,
            child: const Text('重試'),
          ),
        ],
      ],
    ),
  );
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    super.key,
    required this.name,
    required this.address,
    required this.typeLabel,
    required this.single,
    required this.selected,
    required this.onToggle,
    this.typePicker,
  });

  final String name;
  final String? address;
  final String typeLabel;
  final bool single;
  final bool selected;
  final VoidCallback? onToggle;
  final Widget? typePicker;

  @override
  Widget build(BuildContext context) {
    final address = this.address?.trim();
    final subtitle = address == null || address.isEmpty ? null : address;
    if (single) {
      return TpFormChoiceRow(
        label: name,
        subtitle: subtitle,
        value: typeLabel,
        selected: selected,
        onSelected: onToggle,
      );
    }
    final type =
        typePicker ??
        ExcludeSemantics(
          child: Text(
            typeLabel,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
    final row = TpFormCheckRow(
      label: name,
      subtitle: subtitle,
      checked: selected,
      onChanged: onToggle == null ? null : (_) => onToggle!(),
    );
    if (isLargeTextScale(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row,
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s10,
              0,
              TpSpacing.s4,
              TpSpacing.s2,
            ),
            child: type,
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: row),
        Padding(
          padding: const EdgeInsets.only(right: TpSpacing.s4),
          child: type,
        ),
      ],
    );
  }
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({required this.selected, required this.onSelected});

  final PlaceCategory selected;
  final ValueChanged<PlaceCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: scaledTapMin(context),
      child: ListView.separated(
        key: const ValueKey('entry-add-category-list'),
        scrollDirection: Axis.horizontal,
        itemCount: _categoryChips.length,
        separatorBuilder: (_, _) => const SizedBox(width: TpSpacing.s2),
        itemBuilder: (context, index) {
          final (category, label) = _categoryChips[index];
          return TpChip(
            key: ValueKey('entry-add-category-${category.name}'),
            selected: selected == category,
            onPressed: () => onSelected(category),
            label: label,
          );
        },
      ),
    );
  }
}

String _normaliseRegion(String? region) {
  final trimmed = region?.trim();
  return trimmed == null || trimmed.isEmpty ? kAllRegions : trimmed;
}

List<String> _regionOptionsFor(String region) =>
    kPopularRegions.contains(region)
    ? kPopularRegions
    : [region, ...kPopularRegions];

bool _matchesCategory(String? rawCategory, PlaceCategory target) {
  final category = rawCategory?.toLowerCase() ?? '';
  return switch (target) {
    PlaceCategory.all => true,
    PlaceCategory.food => RegExp(
      r'restaurant|cafe|food|bar|bakery|餐|食',
    ).hasMatch(category),
    PlaceCategory.hotel => RegExp(
      r'hotel|hostel|guest|inn|住宿|飯店',
    ).hasMatch(category),
    PlaceCategory.shopping => RegExp(r'shop|mall|market|購物').hasMatch(category),
    PlaceCategory.attraction => RegExp(
      r'attract|museum|park|temple|景點|公園',
    ).hasMatch(category),
  };
}
