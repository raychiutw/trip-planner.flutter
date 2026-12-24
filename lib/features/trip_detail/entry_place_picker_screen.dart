import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../api/trip_repository.dart' show CustomEntryPoi;
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../models/day.dart';
import '../../models/entry.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../ui/tp_form.dart';
import '../../ui/tp_segmented_control.dart';
import '../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import '../favorites/favorites_providers.dart';
import '../map/map_adapter.dart';
import 'entry_mutations.dart';
import 'trip_providers.dart';
import 'widgets/custom_stop_form.dart';
import 'widgets/place_picker.dart';

enum EntryPlacePurpose {
  changeMaster('換景點', '換成這個地點', '已換景點'),
  addAlternate('加入備選', '加入備選', '已加入備選');

  const EntryPlacePurpose(this.title, this.submitLabel, this.doneNotice);

  final String title;
  final String submitLabel;
  final String doneNotice;
}

enum _PlaceSource { search, favorites, custom }

class EntryPlacePickerScreen extends ConsumerStatefulWidget {
  const EntryPlacePickerScreen({
    super.key,
    required this.tripId,
    required this.entryId,
    required this.purpose,
  });

  final String tripId;
  final int entryId;
  final EntryPlacePurpose purpose;

  @override
  ConsumerState<EntryPlacePickerScreen> createState() =>
      _EntryPlacePickerScreenState();
}

class _EntryPlacePickerScreenState
    extends ConsumerState<EntryPlacePickerScreen> {
  late final _places = PlacePickerController(
    pois: () => ref.read(poiRepositoryProvider),
    favorites: () => ref.read(favoritesRepositoryProvider),
    single: true,
  );
  late final _custom = CustomStopController(
    repository: () => ref.read(poiRepositoryProvider),
  );
  _PlaceSource _source = _PlaceSource.search;
  bool _submitting = false;
  bool _saved = false;
  String? _error;

  ({String tripId, int entryId}) get _key =>
      (tripId: widget.tripId, entryId: widget.entryId);

  bool get _changesMaster => widget.purpose == EntryPlacePurpose.changeMaster;

  bool get _hasChoice => _source == _PlaceSource.custom
      ? _custom.canSubmit
      : _places.selectedCount > 0;

  @override
  void initState() {
    super.initState();
    _places.addListener(_changed);
    _custom.addListener(_changed);
  }

  @override
  void dispose() {
    _places.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _setSource(_PlaceSource source) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _source = source;
      _error = null;
    });
    if (source == _PlaceSource.favorites) unawaited(_places.loadFavorites());
  }

  Future<void> _submit(TimelineEntry entry, int? dayNum) async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    String? error;
    try {
      await _send(entry);
      await mutations.record(
        _changesMaster
            ? EntryMutation.masterSelected
            : EntryMutation.poiUpdated,
        dayNum: dayNum,
        entryId: widget.entryId,
      );
    } on ApiError catch (failure) {
      if (failure.status == 409 && failure.code == 'DUPLICATE_POI') {
        error = '這個地點已經在這個停留點裡了，請選別的地點。';
      } else if (failure.status == 409) {
        mutations.refreshAfter({TripChange.entry}, entryId: widget.entryId);
        error = '這個停留點的地點剛被更新，已重新載入。你的選擇還在，請再按一次 ✓。';
      } else {
        error = _failed;
      }
    } on Exception {
      error = _failed;
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
      _saved = error == null;
    });
    if (error != null) return;
    unawaited(HapticFeedback.lightImpact());
    showAppNotice(context, widget.purpose.doneNotice);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  String get _failed => '${widget.purpose.title}失敗，請稍後再試。你的選擇還在。';

  Future<void> _send(TimelineEntry entry) {
    final repo = ref.read(tripRepositoryProvider);
    final custom = _source == _PlaceSource.custom;
    final position = _custom.position;
    final customPoi = custom && position != null
        ? CustomEntryPoi(
            name: _custom.name.text.trim(),
            lat: position.latitude,
            lng: position.longitude,
            poiType: _custom.poiType,
          )
        : null;
    final poi = custom ? null : _places.selectedPois.firstOrNull;
    final poiId = custom ? null : _places.selectedFavorites.firstOrNull?.poiId;
    return _changesMaster
        ? repo.changeEntryPoi(
            tripId: widget.tripId,
            entryId: widget.entryId,
            poiId: poiId,
            poi: poi,
            customPoi: customPoi,
            entryPoisVersion: entry.entryPoisVersion,
          )
        : repo.addEntryAlternate(
            tripId: widget.tripId,
            entryId: widget.entryId,
            poiId: poiId,
            poi: poi,
            customPoi: customPoi,
            entryPoisVersion: entry.entryPoisVersion,
          );
  }

  @override
  Widget build(BuildContext context) {
    final entryAsync = ref.watch(entryDetailProvider(_key));
    final entry = entryAsync.value;
    final (day: day, notice: dayNotice) = ref
        .watch(tripDaysProvider(widget.tripId))
        .when(
          skipLoadingOnReload: true,
          skipError: true,
          data: (days) => (
            day: days
                .where(
                  (day) =>
                      day.timeline.any((item) => item.id == widget.entryId),
                )
                .firstOrNull,
            notice: null,
          ),
          loading: () => (
            day: null,
            notice: const PlaceListMessage('正在載入這一天的地點，地圖稍後會移過去。'),
          ),
          error: (_, _) => (
            day: null,
            notice: PlaceListMessage(
              '這一天的地點讀取失敗，請自行移動地圖。',
              onRetry: () => unawaited(
                ref.read(tripDaysRetryProvider(widget.tripId)).retry(),
              ),
            ),
          ),
        );
    final submit =
        entry == null ||
            entryAsync.isLoading ||
            !_hasChoice ||
            _submitting ||
            _saved
        ? null
        : () => unawaited(_submit(entry, day?.dayNum));
    final loadFailed = entry == null && entryAsync.hasError;
    return AppFormPage(
      title: widget.purpose.title,
      action: AppFormAction(
        key: const ValueKey('place-picker-submit'),
        label: widget.purpose.submitLabel,
        busyLabel: '儲存中',
        onPressed: submit,
      ),
      hasChanges: !_saved && (_places.selectedCount > 0 || _custom.isDirty),
      busy: _submitting,
      error: loadFailed ? '無法載入這個停留點，請稍後再試。' : _error,
      onRetry: loadFailed
          ? () => ref.invalidate(entryDetailProvider(_key))
          : submit,
      children: [
        if (_changesMaster && entry != null) _current(entry),
        TpSegmentedControl<_PlaceSource>(
          value: _source,
          options: const {
            _PlaceSource.search: '搜尋',
            _PlaceSource.favorites: '收藏',
            _PlaceSource.custom: '自訂',
          },
          onChanged: _submitting ? null : _setSource,
        ),
        const SizedBox(height: TpSpacing.s4),
        ...switch (_source) {
          _PlaceSource.search => [
            PlaceSearchList(controller: _places, enabled: !_submitting),
          ],
          _PlaceSource.favorites => [
            FavoritePlaceList(controller: _places, enabled: !_submitting),
          ],
          _PlaceSource.custom => [
            if (entry?.master?.lat == null) ?dayNotice,
            CustomStopForm(
              controller: _custom,
              initialCenter: _center(entry, day),
              enabled: !_submitting,
              placeOnly: true,
              mapBuilder: ref.watch(tripMapCanvasBuilderProvider),
            ),
            if (_custom.incompleteReason case final reason?)
              PlaceListMessage('自訂地點還沒填完：$reason。'),
          ],
        },
      ],
    );
  }

  TripMapPoint _center(TimelineEntry? entry, TripDay? day) =>
      switch (entry?.master) {
        EntryPoiInfo(:final lat?, :final lng?) => TripMapPoint(lat, lng),
        _ => placePickerCenter(
          day: day,
          trip: ref.watch(tripDetailProvider(widget.tripId)).value,
        ),
      };

  Widget _current(TimelineEntry entry) {
    final time = [
      entry.startTime,
      entry.endTime,
    ].nonNulls.where((value) => value.isNotEmpty).join('–');
    return TpFormSection(
      title: '目前',
      children: [
        TpFormRow(
          label: entry.master == null
              ? '還沒有選地點'
              : entry.master!.name ?? '未命名地點',
          emphasized: true,
          subtitle: time.isEmpty ? null : '$time · 時間不變',
        ),
      ],
    );
  }
}
