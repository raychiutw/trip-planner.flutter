import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../api/trip_repository.dart';
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/error_message.dart';
import '../../models/day.dart';
import '../../models/display_format.dart';
import '../../models/entry.dart';
import '../../models/poi_favorite.dart';
import '../../models/poi_note.dart';
import '../../models/poi_search_result.dart';
import '../../models/poi_type.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart' show TpMoreMenuButton, closeAppRouteOrSheet;
import '../../ui/tp_button.dart';
import '../../ui/tp_chip.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_picker_field.dart';
import '../../ui/tp_picker_field.dart';
import '../../ui/tp_progress_bar.dart';
import '../../ui/tp_segmented_control.dart';
import '../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import '../favorites/favorites_providers.dart';
import '../map/map_adapter.dart';
import 'entry_mutations.dart';
import 'trip_providers.dart';
import 'widgets/custom_stop_form.dart';

/// 新增停留點頁的初始模式。
enum EntryAddMode { search, favorites, custom }

enum _EntryAddCategory { all, attraction, food, hotel, shopping }

const _entryAddRegionOptions = ['全部地區', '沖繩', '東京', '京都', '首爾', '台北'];
const _entryAddCategoryChips = [
  (_EntryAddCategory.all, '全部'),
  (_EntryAddCategory.attraction, '景點'),
  (_EntryAddCategory.food, '美食'),
  (_EntryAddCategory.hotel, '住宿'),
  (_EntryAddCategory.shopping, '購物'),
];

/// 新增停留點：搜尋、收藏或自訂。搜尋與收藏可以多選，一次加入同一天。
class EntryAddRouteScreen extends ConsumerStatefulWidget {
  const EntryAddRouteScreen({
    super.key,
    required this.tripId,
    this.initialDayNum,
    this.initialMode = EntryAddMode.custom,
    this.initialRegion,
    this.mapBuilder,
  });

  final String tripId;
  final int? initialDayNum;
  final EntryAddMode initialMode;

  /// 搜尋 POI 的初始地區；`null` 或空字串代表全部地區。
  final String? initialRegion;
  final TripMapCanvasBuilder? mapBuilder;

  @override
  ConsumerState<EntryAddRouteScreen> createState() =>
      _EntryAddRouteScreenState();
}

class _EntryAddRouteScreenState extends ConsumerState<EntryAddRouteScreen> {
  late final _custom = CustomStopController(
    repository: () => ref.read(poiRepositoryProvider),
  );
  late EntryAddMode _mode;
  final _searchController = TextEditingController();
  final _favoriteSearchController = TextEditingController();
  int? _selectedDayNum;
  List<PoiSearchResult> _results = const [];
  bool _searching = false;
  int _searchRequest = 0;
  String? _searchError;
  final _selectedPois = <String, PoiSearchResult>{};
  final Map<String, String> _searchPoiTypeOverrides = <String, String>{};
  List<PoiFavorite> _favorites = const [];
  bool _favoritesLoaded = false;
  bool _favoritesLoading = false;
  String? _favoritesError;
  final Set<int> _selectedFavoriteIds = <int>{};
  bool _submitting = false;
  bool _saved = false;
  String? _submitError;
  // 批次加入進度：已寫入筆數／總筆數（送出期間才有意義）。
  int _submitDone = 0;
  int _submitTotal = 0;
  late String _region;
  _EntryAddCategory _category = _EntryAddCategory.all;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _region = _normaliseRegion(widget.initialRegion);
    _custom.addListener(_customChanged);
    if (_mode == EntryAddMode.favorites) {
      unawaited(_loadFavorites());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _favoriteSearchController.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _customChanged() => setState(() {});

  int _dayNumFor(List<TripDay> days) {
    final selected = _selectedDayNum ?? widget.initialDayNum;
    if (selected != null && days.any((day) => day.dayNum == selected)) {
      return selected;
    }
    return days.first.dayNum;
  }

  Future<void> _searchPois() async {
    final q = _searchController.text.trim();
    final request = ++_searchRequest;
    if (q.length < 2) {
      setState(() {
        _results = const [];
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await ref
          .read(poiRepositoryProvider)
          .searchPois(q: q, limit: 20, region: _regionForSearch(_region));
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _results = results;
        _searching = false;
        _searchError = results.isEmpty ? '找不到符合的地點，可以改用「自訂」。' : null;
      });
    } on Exception catch (error) {
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _searching = false;
        _searchError = mapsQuotaMessage(error) ?? '搜尋失敗，請稍後再試';
      });
    }
  }

  Future<void> _loadFavorites({bool force = false}) async {
    if (_favoritesLoading || (_favoritesLoaded && !force)) return;
    setState(() {
      _favoritesLoading = true;
      _favoritesError = null;
    });
    try {
      final favorites = await ref
          .read(favoritesRepositoryProvider)
          .fetchFavorites();
      if (!mounted) return;
      setState(() {
        _favorites = favorites;
        _favoritesLoaded = true;
        _favoritesLoading = false;
        _favoritesError = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _favoritesLoading = false;
        _favoritesError = '載入收藏失敗，請稍後再試';
      });
    }
  }

  void _togglePoiSelection(PoiSearchResult poi) => setState(() {
    if (_selectedPois.remove(poi.placeId) == null) {
      _selectedPois[poi.placeId] = poi;
    } else {
      _searchPoiTypeOverrides.remove(poi.placeId);
    }
  });

  void _toggleFavoriteSelection(PoiFavorite favorite) => setState(() {
    if (!_selectedFavoriteIds.remove(favorite.id)) {
      _selectedFavoriteIds.add(favorite.id);
    }
  });

  /// 搜尋、收藏選到的和填好的自訂停留點一起加入。
  int get _selectedCount =>
      _selectedPois.length +
      _selectedFavoriteIds.length +
      (_custom.canSubmit ? 1 : 0);

  bool get _hasChanges => !_saved && (_selectedCount > 0 || _custom.isDirty);

  Future<void> _submit(int dayNum) async {
    if (_submitting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _submitError = null;
      _submitDone = 0;
      _submitTotal = 0;
    });
    final saved = await _addAll(dayNum);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _saved = saved;
    });
    if (!saved) return;
    HapticFeedback.lightImpact();
    // 等離開保護依最新狀態重建，再真的離開。
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) unawaited(closeAppRouteOrSheet(context));
  }

  Future<bool> _addAll(int dayNum) async {
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    final repo = ref.read(tripRepositoryProvider);
    final pois = _selectedPois.values.toList(growable: false);
    final favorites = _favorites
        .where((favorite) => _selectedFavoriteIds.contains(favorite.id))
        .toList(growable: false);
    final hasPlaces = pois.isNotEmpty || favorites.isNotEmpty;
    final hasCustom = _custom.canSubmit;
    setState(() => _submitTotal = _selectedCount);
    var added = 0;
    var current = '';
    try {
      for (final poi in pois) {
        current = poi.name;
        await repo.addEntryToDay(
          tripId: widget.tripId,
          dayNum: dayNum,
          title: poi.name,
          note: await _buildSearchPoiNote(poi),
          poiType: _poiTypeOf(poi),
          lat: poi.lat,
          lng: poi.lng,
          source: 'google',
        );
        added++;
        if (!mounted) return false;
        setState(() {
          _selectedPois.remove(poi.placeId);
          _searchPoiTypeOverrides.remove(poi.placeId);
          _submitDone = added;
        });
      }
      for (final favorite in favorites) {
        current = favorite.displayName;
        await repo.addEntryToDay(
          tripId: widget.tripId,
          dayNum: dayNum,
          title: favorite.displayName,
          note: favorite.poiAddress,
          poiType: mapGooglePrimaryTypeToPoiType(favorite.poiType),
          lat: favorite.poiLat,
          lng: favorite.poiLng,
          source: 'favorite',
        );
        added++;
        if (!mounted) return false;
        setState(() {
          _selectedFavoriteIds.remove(favorite.id);
          _submitDone = added;
        });
      }
      if (hasCustom) {
        current = _custom.name.text.trim();
        await _addCustom(repo, dayNum);
        added++;
        if (!mounted) return false;
        _custom.clear();
        setState(() => _submitDone = added);
      }
      return true;
    } on Exception {
      final left = _submitTotal - added;
      final kept = [if (hasPlaces) '選的地點', if (hasCustom) '填的內容'].join('和');
      _submitError = added == 0
          ? '加入失敗，請稍後再試。你$kept都還在。'
          : left == 1
          ? '已加入 $added 個，「$current」沒有加入。'
          : '已加入 $added 個，還有 $left 個沒有加入。';
      return false;
    } finally {
      // 只加入一部分也要重算並重抓，否則時間軸看不到已加入的停留點。
      if (added > 0) {
        await mutations.record(EntryMutation.added, dayNum: dayNum);
      }
    }
  }

  Future<void> _addCustom(TripRepository repo, int dayNum) {
    final position = _custom.position!;
    final note = _custom.note.text.trim();
    return repo.addEntryToDay(
      tripId: widget.tripId,
      dayNum: dayNum,
      title: _custom.name.text.trim(),
      note: note.isEmpty ? null : note,
      poiType: _custom.poiType,
      lat: position.latitude,
      lng: position.longitude,
      startTime: _formatTime(_custom.start),
      endTime: _formatTime(_custom.end),
      source: 'custom',
    );
  }

  String _poiTypeOf(PoiSearchResult poi) =>
      _searchPoiTypeOverrides[poi.placeId] ??
      mapGooglePrimaryTypeToPoiType(poi.category);

  Future<String?> _buildSearchPoiNote(PoiSearchResult poi) async {
    try {
      final details = await ref
          .read(poiRepositoryProvider)
          .resolvePlace(poi.placeId);
      return buildPoiNote(
        hoursRaw: details.hours,
        priceLevel: details.priceLevel,
        address: poi.address,
      );
    } on Exception {
      return buildPoiNote(address: poi.address);
    }
  }

  void _setMode(EntryAddMode mode) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _mode = mode;
      _submitError = null;
    });
    if (mode == EntryAddMode.favorites) {
      unawaited(_loadFavorites());
    }
  }

  @override
  Widget build(BuildContext context) {
    final daysAsync = ref.watch(tripDaysProvider(widget.tripId));
    final days = daysAsync.hasValue
        ? daysAsync.requireValue
        : const <TripDay>[];
    final dayNum = days.isEmpty ? null : _dayNumFor(days);
    final ready = _selectedCount > 0 && _custom.incompleteReason == null;
    final submit = dayNum == null || !ready || _submitting
        ? null
        : () => unawaited(_submit(dayNum));

    return AppFormPage(
      title: _selectedCount == 0 ? '新增停留點' : '新增 $_selectedCount 個停留點',
      action: AppFormAction(
        key: const ValueKey('entry-add-submit'),
        label: '加入',
        busyLabel: '加入中',
        onPressed: submit,
      ),
      hasChanges: _hasChanges,
      busy: _submitting,
      error: _submitError,
      onRetry: submit,
      body: dayNum != null ? null : _emptyBody(daysAsync),
      children: dayNum == null
          ? const []
          : _form(daysAsync, days: days, dayNum: dayNum),
    );
  }

  Widget _emptyBody(AsyncValue<List<TripDay>> daysAsync) => SafeArea(
    child: daysAsync.isLoading && !daysAsync.hasError
        ? const AppListLoadingSkeleton(key: ValueKey('entry-add-loading'))
        : Center(
            child: daysAsync.hasError
                ? _DayLoadError(onRetry: _retryDays)
                : const Padding(
                    padding: EdgeInsets.all(TpSpacing.s6),
                    child: Text('此行程尚無日期，請先回行程頁建立日期。'),
                  ),
          ),
  );

  void _retryDays() =>
      unawaited(ref.read(tripDaysRetryProvider(widget.tripId)).retry());

  List<Widget> _form(
    AsyncValue<List<TripDay>> daysAsync, {
    required List<TripDay> days,
    required int dayNum,
  }) => [
    if (daysAsync.hasError) _DayLoadError(onRetry: _retryDays),
    if (daysAsync.isLoading) const TpProgressBar(),
    if (_submitting && _submitTotal > 0)
      _BatchProgress(done: _submitDone, total: _submitTotal),
    _DayPicker(
      days: days,
      selectedDayNum: dayNum,
      enabled: !_submitting,
      onSelected: (next) => setState(() => _selectedDayNum = next),
    ),
    TpSegmentedControl<EntryAddMode>(
      value: _mode,
      options: const {
        EntryAddMode.search: '搜尋',
        EntryAddMode.favorites: '收藏',
        EntryAddMode.custom: '自訂',
      },
      onChanged: _submitting ? null : _setMode,
    ),
    const SizedBox(height: TpSpacing.s4),
    ...switch (_mode) {
      EntryAddMode.search => [?_customNotice(), ..._searchForm()],
      EntryAddMode.favorites => [?_customNotice(), ..._favoritesForm()],
      EntryAddMode.custom => [
        CustomStopForm(
          controller: _custom,
          initialCenter: _initialCenter(days, dayNum),
          enabled: !_submitting,
          mapBuilder: widget.mapBuilder,
        ),
        ?_customNotice(),
      ],
    },
  ];

  /// 自訂停留點還缺什麼，或在其他分頁說明它也會一起加入。
  Widget? _customNotice() {
    if (!_custom.isDirty) return null;
    final editing = _mode == EntryAddMode.custom;
    final reason = _custom.incompleteReason;
    return _CustomNotice(
      message: reason != null
          ? '自訂停留點還沒填完：$reason。補完或清除後才能加入。'
          : editing
          ? null
          : '自訂停留點「${_custom.name.text.trim()}」也會一起加入。',
      editLabel: editing
          ? null
          : reason == null
          ? '編輯'
          : '繼續填寫',
      onEdit: _submitting ? null : () => _setMode(EntryAddMode.custom),
      onClear: _submitting ? null : _custom.clear,
    );
  }

  /// 這天最後一個停留點 → 行程目的地 → 東京車站，與 Web 相同。
  TripMapPoint _initialCenter(List<TripDay> days, int dayNum) {
    final day = days.firstWhere((day) => day.dayNum == dayNum);
    for (final entry in day.timeline.reversed) {
      if (entry.master case EntryPoiInfo(:final lat?, :final lng?)) {
        return TripMapPoint(lat, lng);
      }
    }
    final trip = ref.watch(tripDetailProvider(widget.tripId)).value;
    for (final destination in trip?.destinations ?? const <TripDestination>[]) {
      if (destination case TripDestination(:final lat?, :final lng?)) {
        return TripMapPoint(lat, lng);
      }
    }
    return const TripMapPoint(35.6812, 139.7671);
  }

  List<Widget> _searchForm() {
    final visible = _results
        .where((poi) => _matchesCategory(poi.category, _category))
        .toList(growable: false);
    final visibleIds = {for (final poi in visible) poi.placeId};
    final earlier = _selectedPois.values
        .where((poi) => !visibleIds.contains(poi.placeId))
        .toList(growable: false);
    final selectedHere = visible
        .where((poi) => _selectedPois.containsKey(poi.placeId))
        .length;
    return [
      AppSearchField(
        fieldKey: const ValueKey('entry-add-search-field'),
        controller: _searchController,
        placeholder: '搜尋地點',
        enabled: !_submitting,
        debounce: const Duration(milliseconds: 300),
        onChanged: (_) => _searchPois(),
        onSubmitted: (_) => _searchPois(),
      ),
      if (_searching) ...[
        const SizedBox(height: TpSpacing.s1),
        const TpProgressBar(height: 2, semanticLabel: '搜尋中'),
      ],
      const SizedBox(height: TpSpacing.s2),
      _regionMenu(),
      _categoryFilter(),
      const SizedBox(height: TpSpacing.s3),
      if (_searchError case final error?)
        _ListMessage(error)
      else if (_results.isEmpty && !_searching)
        const _ListMessage('輸入至少 2 個字開始搜尋，可以一次選好幾個。')
      else if (visible.isEmpty && !_searching)
        const _ListMessage('沒有符合分類的搜尋結果'),
      if (visible.isNotEmpty)
        TpFormSection(
          title: selectedHere == 0 ? '搜尋結果' : '已選 $selectedHere 個',
          children: [for (final poi in visible) _poiRow(poi)],
        ),
      if (earlier.isNotEmpty)
        TpFormSection(
          title: '其他已選的地點',
          children: [for (final poi in earlier) _poiRow(poi)],
        ),
    ];
  }

  Widget _poiRow(PoiSearchResult poi) {
    final selected = _selectedPois.containsKey(poi.placeId);
    final type = _poiTypeOf(poi);
    return _PlaceRow(
      key: ValueKey('entry-add-poi-${poi.placeId}'),
      name: poi.name,
      address: poi.address,
      typeLabel: kPoiTypeLabels[type] ?? type,
      selected: selected,
      onToggle: _submitting ? null : () => _togglePoiSelection(poi),
      typePicker: selected
          ? TpPickerField<String>(
              key: ValueKey('entry-add-poi-type-${poi.placeId}'),
              label: '類型',
              compact: true,
              value: type,
              options: kPoiTypeLabels,
              onChanged: _submitting
                  ? null
                  : (next) => setState(
                      () => _searchPoiTypeOverrides[poi.placeId] = next,
                    ),
            )
          : null,
    );
  }

  List<Widget> _favoritesForm() {
    final query = _favoriteSearchController.text.trim().toLowerCase();
    final visible = _favorites
        .where(
          (favorite) =>
              _matchesCategory(favorite.poiType, _category) &&
              '${favorite.displayName} ${favorite.poiAddress ?? ''}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList(growable: false);
    final loading = _favoritesLoading && !_favoritesLoaded;
    return [
      AppSearchField(
        fieldKey: const ValueKey('entry-add-favorite-search'),
        controller: _favoriteSearchController,
        placeholder: '搜尋收藏',
        enabled: !_submitting,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: TpSpacing.s2),
      _categoryFilter(),
      const SizedBox(height: TpSpacing.s3),
      if (loading)
        const SizedBox(
          height: 180,
          child: AppListLoadingSkeleton(
            key: ValueKey('entry-favorites-loading'),
            itemCount: 1,
          ),
        )
      else if (_favoritesError case final error?)
        _ListMessage(error, onRetry: () => _loadFavorites(force: true))
      else if (visible.isEmpty)
        _ListMessage(
          _favorites.isEmpty
              ? '還沒有收藏的地點'
              : query.isEmpty
              ? '沒有符合分類的收藏'
              : '找不到符合的收藏',
        ),
      if (visible.isNotEmpty)
        TpFormSection(
          title: _selectedFavoriteIds.isEmpty
              ? '收藏的地點'
              : '已選 ${_selectedFavoriteIds.length} 個',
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
                selected: _selectedFavoriteIds.contains(favorite.id),
                onToggle: _submitting
                    ? null
                    : () => _toggleFavoriteSelection(favorite),
              ),
          ],
        ),
    ];
  }

  Widget _regionMenu() => Align(
    alignment: Alignment.centerLeft,
    child: TpMoreMenuButton<String>(
      tooltip: '切換搜尋地區',
      onSelected: (region) => setState(() => _region = region),
      // 地區是值選項：只以勾選標示目前地區，不配圖示。
      items: [
        for (final option in _regionOptionsFor(_region))
          TpActionItem(
            value: option,
            label: option,
            selected: option == _region,
          ),
      ],
      triggerBuilder: (context, onPressed) => TextButton.icon(
        onPressed: _submitting ? null : onPressed,
        icon: const Icon(CupertinoIcons.location_solid, size: 16),
        label: Text(_region),
      ),
    ),
  );

  Widget _categoryFilter() => _EntryAddCategoryFilter(
    selected: _category,
    onSelected: (category) => setState(() => _category = category),
  );
}

String? _formatTime(TimeOfDay? time) => time == null
    ? null
    : '${time.hour.toString().padLeft(2, '0')}:'
          '${time.minute.toString().padLeft(2, '0')}';

/// 清單位置的說明：開始搜尋的提示、沒有結果、載入失敗。
class _ListMessage extends StatelessWidget {
  const _ListMessage(this.message, {this.onRetry});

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
          TextButton(onPressed: onRetry, child: const Text('重試')),
        ],
      ],
    ),
  );
}

/// 多選清單的一列：圓形勾選、名稱與地址在左，分類在右；選取後可改分類。
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    super.key,
    required this.name,
    required this.address,
    required this.typeLabel,
    required this.selected,
    required this.onToggle,
    this.typePicker,
  });

  final String name;
  final String? address;
  final String typeLabel;
  final bool selected;
  final VoidCallback? onToggle;
  final Widget? typePicker;

  @override
  Widget build(BuildContext context) {
    final address = this.address?.trim();
    final subtitle = address == null || address.isEmpty ? null : address;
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

/// 批次加入進度：第 n／m 筆，供 VoiceOver 朗讀。
class _CustomNotice extends StatelessWidget {
  const _CustomNotice({
    required this.message,
    required this.editLabel,
    required this.onEdit,
    required this.onClear,
  });

  final String? message;
  final String? editLabel;
  final VoidCallback? onEdit;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('entry-add-custom-notice'),
    padding: const EdgeInsets.fromLTRB(
      TpSpacing.s4,
      0,
      TpSpacing.s4,
      TpSpacing.s4,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message case final message?) ...[
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(height: TpSpacing.s2),
        ],
        Wrap(
          spacing: TpSpacing.s2,
          runSpacing: TpSpacing.s1,
          children: [
            if (editLabel case final label?)
              TpButton(
                key: const ValueKey('entry-add-custom-edit'),
                label: label,
                onPressed: onEdit,
                size: TpButtonSize.inline,
                role: TpButtonRole.secondary,
              ),
            TpButton(
              key: const ValueKey('entry-add-custom-clear'),
              label: '清除自訂內容',
              onPressed: onClear,
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
            ),
          ],
        ),
      ],
    ),
  );
}

class _BatchProgress extends StatelessWidget {
  const _BatchProgress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    // 進行中的是「下一筆」，全部寫完前不超過 total。
    final current = (done + 1).clamp(1, total);
    final label = '正在加入第 $current／$total 筆…';
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s3),
      child: Semantics(
        key: const ValueKey('entry-add-progress'),
        label: label,
        container: true,
        excludeSemantics: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TpProgressBar(value: done / total, semanticLabel: null),
            const SizedBox(height: TpSpacing.s2),
            Text(label),
          ],
        ),
      ),
    );
  }
}

class _DayLoadError extends StatelessWidget {
  const _DayLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(TpSpacing.s6),
    child: Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('日期載入失敗，請檢查網路後再試', textAlign: TextAlign.center),
          const SizedBox(height: TpSpacing.s4),
          TextButton(onPressed: onRetry, child: const Text('重試')),
        ],
      ),
    ),
  );
}

class _EntryAddCategoryFilter extends StatelessWidget {
  const _EntryAddCategoryFilter({
    required this.selected,
    required this.onSelected,
  });

  final _EntryAddCategory selected;
  final ValueChanged<_EntryAddCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: scaledTapMin(context),
      child: ListView.separated(
        key: const ValueKey('entry-add-category-list'),
        scrollDirection: Axis.horizontal,
        itemCount: _entryAddCategoryChips.length,
        separatorBuilder: (_, _) => const SizedBox(width: TpSpacing.s2),
        itemBuilder: (context, index) {
          final (category, label) = _entryAddCategoryChips[index];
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

class _DayPicker extends StatefulWidget {
  const _DayPicker({
    required this.days,
    required this.selectedDayNum,
    required this.enabled,
    required this.onSelected,
  });

  final List<TripDay> days;
  final int selectedDayNum;
  final bool enabled;
  final ValueChanged<int> onSelected;

  @override
  State<_DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<_DayPicker> {
  final _group = TpTimeFieldGroup();

  @override
  void dispose() {
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.days.firstWhere(
      (day) => day.dayNum == widget.selectedDayNum,
      orElse: () => widget.days.first,
    );
    return TpFormSection(
      children: [
        TpInlinePickerField(
          label: '加到',
          display: _dayLabel(selected),
          pickerName: '日期',
          buttonKey: const ValueKey('entry-add-day-picker'),
          group: _group,
          enabled: widget.enabled,
          rowPadding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s4,
            vertical: TpSpacing.s1,
          ),
          pickerBuilder: (context) => Column(
            children: [
              for (final day in widget.days)
                Semantics(
                  container: true,
                  button: true,
                  selected: day == selected,
                  child: InkWell(
                    key: ValueKey('entry-add-day-${day.dayNum}'),
                    onTap: () {
                      _group.value = null;
                      widget.onSelected(day.dayNum);
                    },
                    child: TpFormRowLayout(
                      label: _dayLabel(day),
                      trailing: day == selected
                          ? Icon(
                              CupertinoIcons.check_mark,
                              size: 18,
                              color: scheme.primary,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String _dayLabel(TripDay day) => dayLabel(day.dayNum, title: day.displayTitle);

String _normaliseRegion(String? region) {
  final trimmed = region?.trim();
  if (trimmed == null || trimmed.isEmpty) return '全部地區';
  return trimmed;
}

String? _regionForSearch(String region) {
  final trimmed = region.trim();
  if (trimmed.isEmpty || trimmed == '全部地區') return null;
  return trimmed;
}

List<String> _regionOptionsFor(String region) {
  final normalised = _normaliseRegion(region);
  if (_entryAddRegionOptions.contains(normalised)) {
    return _entryAddRegionOptions;
  }
  return [normalised, ..._entryAddRegionOptions];
}

bool _matchesCategory(String? rawCategory, _EntryAddCategory target) {
  if (target == _EntryAddCategory.all) return true;
  final category = rawCategory?.toLowerCase() ?? '';
  return switch (target) {
    _EntryAddCategory.food => RegExp(
      r'restaurant|cafe|food|bar|bakery|餐|食',
    ).hasMatch(category),
    _EntryAddCategory.hotel => RegExp(
      r'hotel|hostel|guest|inn|住宿|飯店',
    ).hasMatch(category),
    _EntryAddCategory.shopping => RegExp(
      r'shop|mall|market|購物',
    ).hasMatch(category),
    _EntryAddCategory.attraction => RegExp(
      r'attract|museum|park|temple|景點|公園',
    ).hasMatch(category),
    _EntryAddCategory.all => true,
  };
}
