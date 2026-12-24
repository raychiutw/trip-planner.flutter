import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../api/trip_repository.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/day.dart';
import '../../models/display_format.dart';
import '../../models/poi_note.dart';
import '../../models/poi_search_result.dart';
import '../../models/poi_type.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../ui/tp_button.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_picker_field.dart';
import '../../ui/tp_progress_bar.dart';
import '../../ui/tp_segmented_control.dart';
import '../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import '../favorites/favorites_providers.dart';
import '../map/map_adapter.dart';
import 'entry_mutations.dart';
import 'trip_providers.dart';
import 'widgets/custom_stop_form.dart';
import 'widgets/place_picker.dart';

/// 新增停留點頁的初始模式。
enum EntryAddMode { search, favorites, custom }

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
  late final _places = PlacePickerController(
    pois: () => ref.read(poiRepositoryProvider),
    favorites: () => ref.read(favoritesRepositoryProvider),
    region: widget.initialRegion,
  );
  int? _selectedDayNum;
  bool _submitting = false;
  bool _saved = false;
  String? _submitError;
  // 批次加入進度：已寫入筆數／總筆數（送出期間才有意義）。
  int _submitDone = 0;
  int _submitTotal = 0;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _places.addListener(_changed);
    _custom.addListener(_changed);
    if (_mode == EntryAddMode.favorites) {
      unawaited(_places.loadFavorites());
    }
  }

  @override
  void dispose() {
    _places.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  int _dayNumFor(List<TripDay> days) {
    final selected = _selectedDayNum ?? widget.initialDayNum;
    if (selected != null && days.any((day) => day.dayNum == selected)) {
      return selected;
    }
    return days.first.dayNum;
  }

  /// 搜尋、收藏選到的和填好的自訂停留點一起加入。
  int get _selectedCount => _places.selectedCount + (_custom.canSubmit ? 1 : 0);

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
    final pois = _places.selectedPois;
    final favorites = _places.selectedFavorites;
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
          poiType: _places.poiTypeOf(poi),
          lat: poi.lat,
          lng: poi.lng,
          source: 'google',
        );
        added++;
        if (!mounted) return false;
        _places.removePoi(poi.placeId);
        setState(() => _submitDone = added);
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
        _places.removeFavorite(favorite.id);
        setState(() => _submitDone = added);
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
      unawaited(_places.loadFavorites());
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
      EntryAddMode.search => [
        ?_customNotice(),
        PlaceSearchList(controller: _places, enabled: !_submitting),
      ],
      EntryAddMode.favorites => [
        ?_customNotice(),
        FavoritePlaceList(controller: _places, enabled: !_submitting),
      ],
      EntryAddMode.custom => [
        CustomStopForm(
          controller: _custom,
          initialCenter: placePickerCenter(
            day: days.firstWhere((day) => day.dayNum == dayNum),
            trip: ref.watch(tripDetailProvider(widget.tripId)).value,
          ),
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
}

String? _formatTime(TimeOfDay? time) => time == null
    ? null
    : '${time.hour.toString().padLeft(2, '0')}:'
          '${time.minute.toString().padLeft(2, '0')}';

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
