/// 收藏或外部地點加入行程：選擇目的行程、日期與時間，並保留可恢復的表單狀態。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouter;

import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../models/add_to_trip.dart';
import '../../../models/day.dart';
import '../../../models/poi_note.dart';
import '../../../models/poi_search_result.dart';
import '../../../models/poi_type.dart';
import '../../../models/trip.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_picker_field.dart';
import '../../../ui/tp_state_view.dart';
import '../../trip_detail/trip_providers.dart';
import '../../trips/trip_card.dart';
import '../../../app/my_trips.dart';
import '../explore/explore_controller.dart' show poiRepositoryProvider;
import '../favorites_providers.dart';
import '../poi_type_badge.dart';
import '../../../models/display_format.dart';

/// 時間區間有效性：結束須晚於開始。抽為頂層純函式以利單元測試。
bool isAddToTripTimeValid(TimeOfDay start, TimeOfDay end) =>
    end.hour * 60 + end.minute > start.hour * 60 + start.minute;

final addToTripFavoriteArgsProvider =
    FutureProvider.family<AddToTripFavorite, int>((ref, favoriteId) async {
      final favorites = await ref
          .read(favoritesRepositoryProvider)
          .fetchFavorites();
      for (final favorite in favorites) {
        if (favorite.id == favoriteId) {
          return AddToTripFavorite(
            favoriteId: favorite.id,
            displayName: favorite.displayName,
          );
        }
      }
      throw StateError('找不到該收藏（可能已被刪除）');
    });

/// 加入行程 route loader：支援 extra、favorite id 深連結與 direct query。
class AddToTripRouteScreen extends ConsumerWidget {
  const AddToTripRouteScreen({
    super.key,
    this.args,
    this.favoriteId,
    this.favoriteMode = false,
    required this.uri,
  });

  final AddToTripArgs? args;
  final int? favoriteId;
  final bool favoriteMode;
  final Uri uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providedArgs = args;
    if (providedArgs != null) return AddToTripScreen(args: providedArgs);

    if (favoriteMode) {
      final id = favoriteId;
      if (id == null || id <= 0) {
        return const _AddToTripRouteState(message: '收藏 ID 無效');
      }
      final favoriteArgs = ref.watch(addToTripFavoriteArgsProvider(id));
      return favoriteArgs.when(
        loading: () => const _AddToTripRouteState(loading: true),
        error: (error, _) =>
            _AddToTripRouteState(message: _routeErrorMessage(error)),
        data: (value) => AddToTripScreen(args: value),
      );
    }

    final directArgs = _directArgsFromUri(uri);
    if (directArgs != null) return AddToTripScreen(args: directArgs);

    return const _AddToTripRouteState(message: '景點資料缺漏，請從探索頁重新進入');
  }
}

enum _Phase { loading, failed, ready }

_Phase _phase(AsyncValue<Object?> value) => value.when(
  skipLoadingOnReload: value.retrying,
  skipError: value.hasValue,
  loading: () => _Phase.loading,
  error: (_, _) => _Phase.failed,
  data: (_) => _Phase.ready,
);

/// 加入行程（填表視窗）：選 trip/day/時間 → 送出（favorite / direct mode）。
class AddToTripScreen extends ConsumerStatefulWidget {
  const AddToTripScreen({super.key, required this.args, this.poiType});

  final AddToTripArgs args;

  /// 收藏的分類；直接加入時用地點自己的分類。
  final String? poiType;

  @override
  ConsumerState<AddToTripScreen> createState() => _AddToTripScreenState();
}

class _AddToTripScreenState extends ConsumerState<AddToTripScreen> {
  /// 起訖兩顆共用一個群組：展開其中一顆，另一顆自動收起。
  final _timeFieldGroup = TpTimeFieldGroup();
  String? _tripId;
  int? _dayNum;
  TimeOfDay _start = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 11, minute: 0);
  bool _submitting = false;
  bool _dirty = false;
  String? _error;

  @override
  void dispose() {
    _timeFieldGroup.dispose();
    super.dispose();
  }

  String get _title => switch (widget.args) {
    AddToTripFavorite(:final displayName) => displayName,
    AddToTripDirect(:final poi) => poi.name,
  };

  String get _poiType => mapGooglePrimaryTypeToPoiType(switch (widget.args) {
    AddToTripFavorite() => widget.poiType ?? 'other',
    AddToTripDirect(:final poi) => poi.category,
  });

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// 結束須晚於開始（避免零長度或負區間 entry）。
  bool get _timeValid => isAddToTripTimeValid(_start, _end);

  Future<void> _recomputeDay(String tripId, int dayNum) async {
    try {
      await ref
          .read(tripRepositoryProvider)
          .recomputeTravel(tripId: tripId, day: '$dayNum');
    } on Exception {
      // 交通重算失敗不影響加入行程結果。
    }
  }

  void _pickTime(bool isStart, TimeOfDay picked) {
    setState(() {
      isStart ? _start = picked : _end = picked;
      _dirty = true;
    });
  }

  Future<void> _submit(String tripId, int dayNum) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      switch (widget.args) {
        case AddToTripFavorite(:final favoriteId):
          await ref
              .read(favoritesRepositoryProvider)
              .addFavoriteToTrip(
                favoriteId: favoriteId,
                tripId: tripId,
                dayNum: dayNum,
                startTime: _fmt(_start),
                endTime: _fmt(_end),
              );
        case AddToTripDirect(:final poi):
          String? note;
          try {
            final details = await ref
                .read(poiRepositoryProvider)
                .resolvePlace(poi.placeId);
            note = buildPoiNote(
              hoursRaw: details.hours,
              priceLevel: details.priceLevel,
              address: poi.address ?? details.address,
            );
          } on Exception {
            note = buildPoiNote(address: poi.address);
          }
          await ref
              .read(tripRepositoryProvider)
              .addEntryToDay(
                tripId: tripId,
                dayNum: dayNum,
                title: poi.name,
                note: note,
                poiType: mapGooglePrimaryTypeToPoiType(poi.category),
                lat: poi.lat,
                lng: poi.lng,
                startTime: _fmt(_start),
                endTime: _fmt(_end),
                source: 'google',
              );
      }
      await _recomputeDay(tripId, dayNum);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      showAppNotice(context, '已加入行程');
      setState(() {
        _dirty = false;
        _submitting = false;
      });
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await closeAppRouteOrSheet(context);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (error is ApiError && error.status == 409) {
        final raw = error.payload?['conflictWith'];
        if (raw is Map) {
          await _showConflict(
            TripEntryConflict.fromJson(Map<String, dynamic>.from(raw)),
          );
          return;
        }
      }
      setState(() => _error = '加入行程失敗，請稍後再試');
    }
  }

  Future<void> _showConflict(TripEntryConflict conflict) {
    // 時間字串與後面的中文之間才需要空格；「該時段」本身是中文，不加。
    final lead = conflict.time == null ? '該時段' : '${conflict.time} ';
    return showAppAlert(
      context,
      title: '時段衝突',
      message: '$lead已有「${conflict.title}」，請改選其他時間。',
      actionLabel: '知道了',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripsAsync = ref.watch(myTripsProvider);
    final trips = tripsAsync.hasValue
        ? tripsAsync.requireValue
        : const <TripSummary>[];
    final tripId = trips.any((trip) => trip.tripId == _tripId)
        ? _tripId
        : trips.firstOrNull?.tripId;
    final daysAsync = tripId == null
        ? null
        : ref.watch(tripDaysProvider(tripId));
    final days = daysAsync?.hasValue ?? false
        ? daysAsync!.requireValue
        : const <TripDay>[];
    // 日期選擇只屬於原行程；清單刷新移除該行程時不能帶到另一個 family。
    final dayNum = _tripId == tripId && days.any((day) => day.dayNum == _dayNum)
        ? _dayNum
        : days.firstOrNull?.dayNum;
    final canSubmit =
        !_submitting && _timeValid && tripId != null && dayNum != null;

    final tripsPhase = _phase(tripsAsync);
    final daysPhase = daysAsync == null ? null : _phase(daysAsync);
    return AppFormPage(
      title: '加入行程',
      hasChanges: _dirty,
      busy: _submitting,
      error: _error,
      onRetry: canSubmit ? () => _submit(tripId, dayNum) : null,
      action: AppFormAction(
        label: '加入',
        busyLabel: '正在加入行程',
        key: const ValueKey('add-to-trip-submit'),
        onPressed: canSubmit ? () => _submit(tripId, dayNum) : null,
      ),
      body: tripsPhase == _Phase.loading
          ? const AppListLoadingSkeleton(key: ValueKey('add-to-trip-loading'))
          : null,
      children: [
        TpFormSection(
          children: [
            TpFormRow(
              key: const ValueKey('add-to-trip-place'),
              label: _title,
              subtitle: kPoiTypeLabels[_poiType],
              leading: PoiTypeBadge(poiType: _poiType),
            ),
          ],
        ),
        if (tripsPhase != _Phase.loading && tripsAsync.hasError)
          _RetryState(
            title: '無法載入行程清單',
            onRetry: () => ref.read(myTripsRetryProvider).retry(),
          ),
        if (daysPhase != _Phase.loading && (daysAsync?.hasError ?? false))
          _RetryState(
            key: ValueKey(tripId),
            title: '無法載入日期',
            onRetry: () => ref.read(tripDaysRetryProvider(tripId!)).retry(),
          ),
        if (tripsPhase == _Phase.ready) ...[
          TpFormSection(
            children: [
              TpPickerField<String>(
                key: const ValueKey('add-to-trip-trip'),
                grouped: true,
                label: '行程',
                value: tripId,
                placeholder: '尚無行程',
                options: {
                  for (final trip in trips) trip.tripId: trip.displayTitle,
                },
                onChanged: _submitting || trips.isEmpty
                    ? null
                    : (picked) {
                        if (picked == tripId) return;
                        setState(() {
                          _tripId = picked;
                          _dayNum = null;
                          _dirty = true;
                        });
                      },
              ),
              TpPickerField<int>(
                key: const ValueKey('add-to-trip-day'),
                grouped: true,
                label: '日期',
                value: dayNum,
                placeholder: daysPhase == _Phase.loading ? '載入中…' : '尚無日期',
                options: {
                  for (final day in days)
                    day.dayNum: dayLabel(day.dayNum, title: day.displayTitle),
                },
                onChanged: _submitting || days.isEmpty
                    ? null
                    : (picked) {
                        if (picked == dayNum) return;
                        setState(() {
                          _tripId = tripId;
                          _dayNum = picked;
                          _dirty = true;
                        });
                      },
              ),
            ],
          ),
          TpFormSection(
            title: '時間',
            error: _timeValid ? null : '結束時間需晚於開始時間',
            noteKey: const ValueKey('add-to-trip-time-error'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s4,
                  vertical: TpSpacing.s1,
                ),
                child: TpCompactTimeField(
                  key: const ValueKey('add-to-trip-start-group'),
                  buttonKey: const ValueKey('add-to-trip-start'),
                  label: '開始',
                  value: _start,
                  group: _timeFieldGroup,
                  enabled: !_submitting,
                  onChanged: (picked) => _pickTime(true, picked),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s4,
                  vertical: TpSpacing.s1,
                ),
                child: TpCompactTimeField(
                  key: const ValueKey('add-to-trip-end-group'),
                  buttonKey: const ValueKey('add-to-trip-end'),
                  label: '結束',
                  value: _end,
                  group: _timeFieldGroup,
                  enabled: !_submitting,
                  onChanged: (picked) => _pickTime(false, picked),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 僅呈現此錯誤入口的操作進度；資料與請求去重仍由原 provider 負責。
class _RetryState extends StatefulWidget {
  const _RetryState({super.key, required this.title, required this.onRetry});

  final String title;
  final Future<void> Function() onRetry;

  @override
  State<_RetryState> createState() => _RetryStateState();
}

class _RetryStateState extends State<_RetryState> {
  bool _pending = false;

  Future<void> _retry() async {
    if (_pending) return;
    setState(() => _pending = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: TpStateView(
      kind: TpStateKind.error,
      title: widget.title,
      message: _pending ? '重試中…' : null,
      actionLabel: _pending ? null : '重試',
      onAction: _pending ? null : _retry,
    ),
  );
}

class _AddToTripRouteState extends StatelessWidget {
  const _AddToTripRouteState({this.message, this.loading = false});

  final String? message;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return AppFormPage(
      title: '加入行程',
      hasChanges: false,
      action: const AppFormAction(label: '加入', onPressed: null),
      body: loading
          ? const AppListLoadingSkeleton(
              key: ValueKey('add-to-trip-route-loading'),
            )
          : Semantics(
              liveRegion: true,
              container: true,
              // 重用專案的錯誤態元件（圖示、原因、下一步動作），不讓人卡在只有一行字的死路。
              child: TpStateView(
                kind: TpStateKind.error,
                title: message ?? '載入失敗',
                actionLabel: '返回',
                onAction: () => _leave(context),
              ),
            ),
    );
  }

  /// 有上一頁就 pop；直接開啟（深連結）沒有上一頁時回收藏，避免按鈕沒反應。
  static void _leave(BuildContext context) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      GoRouter.maybeOf(context)?.go('/favorites');
    }
  }
}

AddToTripDirect? _directArgsFromUri(Uri uri) {
  final query = uri.queryParameters;
  final placeId =
      _queryValue(query, 'place_id') ?? _queryValue(query, 'placeId');
  final name = _queryValue(query, 'name');
  final lat = double.tryParse(query['lat'] ?? '');
  final lng = double.tryParse(query['lng'] ?? '');
  if (placeId == null || name == null || lat == null || lng == null) {
    return null;
  }
  return AddToTripDirect(
    poi: PoiSearchResult(
      placeId: placeId,
      name: name,
      address: _queryValue(query, 'address'),
      lat: lat,
      lng: lng,
      category: _queryValue(query, 'category'),
    ),
  );
}

String? _queryValue(Map<String, String> query, String key) {
  final value = query[key]?.trim();
  if (value == null || value.isEmpty) return null;
  return value;
}

String _routeErrorMessage(Object error) {
  final message = error.toString();
  const prefix = 'Bad state: ';
  return message.startsWith(prefix)
      ? message.substring(prefix.length)
      : message;
}
