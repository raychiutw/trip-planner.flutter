/// 編輯行程狀態機:一次性 fetchTrip 帶入初值 → 使用者改 → diff-only PUT。
/// 即時儲存:畫面在失焦、按「完成」或切換類操作當下呼叫 [save]／[flush];打字不送。
/// 既有國家照載入值保留，只依新加入的目的地建議國家；由目的地帶入的國家在目的地移除後跟著移除。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/cache_read_policy.dart';
import '../../../api/providers.dart';
import '../../../api/trip_repository.dart';
import '../../../app/draft_session.dart';
import '../../../models/day.dart';
import '../../../models/destination_input.dart';
import '../../../models/trip_countries.dart';
import '../../trip_detail/trip_providers.dart';
import '../../../app/my_trips.dart';

class EditTripState {
  const EditTripState({
    this.loading = true,
    this.loadFailed = false,
    this.title = '',
    this.description = '',
    this.lang = 'zh-TW',
    this.published = false,
    this.startDate,
    this.endDate,
    this.days = const [],
    this.destinations = const [],
    this.countries = const [],
    this.suggestedCountries = const [],
    this.saving = false,
    this.shifting = false,
    this.daysMutating = false,
    this.error,
    this.saved = false,
    this.titleBlank = false,
  });

  final bool loading;

  /// 初始載入失敗:此時沒有可編輯的 baseline,畫面只能顯示錯誤頁與重試。
  final bool loadFailed;
  final String title;
  final String description;
  final String lang;
  final bool published;
  final String? startDate;
  final String? endDate;
  final List<TripDay> days;
  final List<DestinationInput> destinations;
  final List<String> countries;
  final List<String> suggestedCountries;
  final bool saving;
  final bool shifting;
  final bool daysMutating;
  final String? error;

  /// 目前欄位已與 baseline 一致，不是允許關閉的提交憑證。
  final bool saved;

  /// 標題欄位目前是空白:不送出,畫面就地提示。放在 state 裡才會觸發重建。
  final bool titleBlank;

  EditTripState copyWith({
    bool? loading,
    bool? loadFailed,
    Object? startDate = _sentinel,
    Object? endDate = _sentinel,
    List<TripDay>? days,
    bool? shifting,
    bool? daysMutating,
    Object? error = _sentinel,
    bool? titleBlank,
  }) {
    return EditTripState(
      loading: loading ?? this.loading,
      loadFailed: loadFailed ?? this.loadFailed,
      title: title,
      description: description,
      lang: lang,
      published: published,
      startDate: startDate == _sentinel ? this.startDate : startDate as String?,
      endDate: endDate == _sentinel ? this.endDate : endDate as String?,
      days: days ?? this.days,
      destinations: destinations,
      countries: countries,
      suggestedCountries: suggestedCountries,
      saving: saving,
      shifting: shifting ?? this.shifting,
      daysMutating: daysMutating ?? this.daysMutating,
      error: error == _sentinel ? this.error : error as String?,
      saved: saved,
      titleBlank: titleBlank ?? this.titleBlank,
    );
  }

  // metadata 與提交狀態只從 session 單向投影，Day 操作不寫入草稿。
  EditTripState _withSession(DraftSession<_TripMetadata, void> session) {
    final draft = session.draft;
    return EditTripState(
      loading: loading,
      loadFailed: loadFailed,
      title: draft.title,
      description: draft.description,
      lang: draft.lang,
      published: draft.published,
      destinations: draft.destinations,
      countries: draft.countries,
      suggestedCountries: draft.suggestedCountries,
      saving: session.submitting,
      saved: !session.dirty && !session.submitting,
      startDate: startDate,
      endDate: endDate,
      days: days,
      shifting: shifting,
      daysMutating: daysMutating,
      error: error,
      titleBlank: titleBlank,
    );
  }

  static const _sentinel = Object();
}

/// 只含需按儲存的欄位；日期與 Day 結構另由即時操作管理。
class _TripMetadata {
  _TripMetadata({
    required this.title,
    required this.description,
    required this.lang,
    required this.published,
    required List<DestinationInput> destinations,
    this.loadedDestinations = const [],
    this.baseCountries = const [],
    this.baseFromDestinations = const [],
    this.countryChoices = const CountryChoices(),
  }) : destinations = List.unmodifiable(destinations);

  final String title;
  final String description;
  final String lang;
  final bool published;
  final List<DestinationInput> destinations;
  final List<DestinationInput> loadedDestinations;
  final List<String> baseCountries;
  final List<String> baseFromDestinations;
  final CountryChoices countryChoices;

  List<String> get _newCountries => suggestedTripCountries([
    for (final d in destinations)
      if (!loadedDestinations.contains(d)) d.country,
  ]);

  List<String> get suggestedCountries =>
      {...fromDestinations, ..._newCountries}.toList();

  List<String> get countries => resolveTripCountries(
    withoutLeftoverCountries(
      baseCountries,
      baseFromDestinations,
      destinations.map((d) => d.country),
    ),
    _newCountries,
    countryChoices,
  );

  List<String> get fromDestinations => destinationCountriesToSave(
    countries,
    baseCountries,
    baseFromDestinations,
    countryChoices,
  );

  String get countriesValue => countries.join(',');
  String get fromDestinationsValue => fromDestinations.join(',');

  bool sameCountries(_TripMetadata other) =>
      countriesValue == other.countriesValue &&
      fromDestinationsValue == other.fromDestinationsValue;

  _TripMetadata copyWith({
    String? title,
    String? description,
    String? lang,
    bool? published,
    List<DestinationInput>? destinations,
    CountryChoices? countryChoices,
  }) => _TripMetadata(
    title: title ?? this.title,
    description: description ?? this.description,
    lang: lang ?? this.lang,
    published: published ?? this.published,
    destinations: destinations ?? this.destinations,
    loadedDestinations: loadedDestinations,
    baseCountries: baseCountries,
    baseFromDestinations: baseFromDestinations,
    countryChoices: countryChoices ?? this.countryChoices,
  );

  // 沿用目的地名稱與順序的 diff 契約。
  bool sameDestinations(_TripMetadata other) => listEquals(
    [for (final destination in destinations) destination.name],
    [for (final destination in other.destinations) destination.name],
  );

  // 空白標題永遠不送,所以不算變更;baseline 保留上次成功的標題。
  bool equivalent(_TripMetadata other) =>
      (title.trim().isEmpty || title == other.title) &&
      description == other.description &&
      lang == other.lang &&
      published == other.published &&
      sameDestinations(other) &&
      sameCountries(other);
}

/// 即時儲存的欄位;[label] 用在「有變更尚未送出」攔截文字。
enum EditField {
  title('行程名稱'),
  destinations('目的地'),
  countries('國家'),
  published('發布狀態'),
  description('描述'),
  lang('語言');

  const EditField(this.label);
  final String label;
}

enum DayDeletionResolution {
  committed,
  targetStillPresent,
  verificationRequired,
}

typedef DayDeletionResult = ({
  DayDeletionResolution resolution,
  int? removedEntryCount,
});

class _PendingDayDeletion {
  const _PendingDayDeletion({
    required this.targetId,
    required this.commitKnown,
    this.removedEntryCount,
  });

  final int targetId;
  final bool commitKnown;
  final int? removedEntryCount;
}

class EditTripController extends Notifier<EditTripState> {
  EditTripController(this.tripId);

  final String tripId;

  bool _disposed = false;
  _PendingDayDeletion? _pendingDayDeletion;
  bool _dayDeletionResolutionInFlight = false;
  DraftSession<_TripMetadata, void>? _session;

  @override
  EditTripState build() {
    ref.onDispose(() {
      _disposed = true;
      _session?.dispose();
    });
    unawaited(_load());
    return const EditTripState(loading: true);
  }

  TripRepository get _repo => ref.read(tripRepositoryProvider);

  /// 載入失敗後重試:回到 loading 骨架再跑一次 [_load]。
  void retryLoad() {
    if (!state.loadFailed) return;
    state = const EditTripState(loading: true);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      // 表單種子用一次性 fetch(非 SWR stream),避免依賴會 autoDispose 的
      // tripDetailProvider.future(無 listener 時 stream 未 emit 即被回收)。
      // 仍享 ApiClient 透明快取/離線回退。
      final trip = await _repo.fetchTrip(tripId);
      final days = await _repo.fetchDays(tripId);
      if (_disposed) return;
      final destinations = [
        for (final d in trip.destinations)
          DestinationInput(
            name: d.name,
            lat: d.lat,
            lng: d.lng,
            country: d.country,
          ),
      ];
      final baseCountries = parseTripCountries(trip.countries);
      final session = DraftSession<_TripMetadata, void>(
        initial: _TripMetadata(
          title: trip.title ?? '',
          description: trip.description ?? '',
          lang: trip.lang ?? 'zh-TW',
          published: trip.published,
          destinations: destinations,
          loadedDestinations: destinations,
          baseCountries: baseCountries,
          baseFromDestinations: countriesFromDestinations(
            baseCountries,
            trip.destinationCountries,
            destinations.map((d) => d.country),
          ),
        ),
        equivalent: (a, b) => a.equivalent(b),
        write: _writeMetadata,
      );
      _session = session;
      session.addListener(() => state = state._withSession(session));
      state = EditTripState(
        loading: false,
        startDate: trip.startDate ?? _firstDate(days),
        endDate: trip.endDate ?? _lastDate(days),
        days: days,
      )._withSession(session);
    } on Exception {
      if (_disposed) return;
      state = state.copyWith(loading: false, loadFailed: true);
    }
  }

  void setTitle(String v) {
    state = state.copyWith(titleBlank: v.trim().isEmpty);
    _session?.edit(_session!.draft.copyWith(title: v));
  }

  /// 標題欄位還原成上次成功儲存的值(按「完成」時用)。
  void restoreTitle() {
    final s = _session;
    if (s == null) return;
    state = state.copyWith(titleBlank: false);
    s.edit(s.draft.copyWith(title: s.baseline.title));
  }

  void setDescription(String v) =>
      _session?.edit(_session!.draft.copyWith(description: v));
  void setLang(String v) => _session?.edit(_session!.draft.copyWith(lang: v));
  void setPublished(bool v) =>
      _session?.edit(_session!.draft.copyWith(published: v));

  /// 目的地和打開時不同（不論存了沒）。
  bool get destinationsChanged {
    final draft = _session?.draft;
    return draft != null &&
        !listEquals(
          [for (final d in draft.destinations) d.name],
          [for (final d in draft.loadedDestinations) d.name],
        );
  }

  void addDestination(DestinationInput d) => _session?.edit(
    _session!.draft.copyWith(destinations: [...state.destinations, d]),
  );
  void removeDestination(int index) => _session?.edit(
    _session!.draft.copyWith(
      destinations: [...state.destinations]..removeAt(index),
    ),
  );
  void reorderDestination(int oldIndex, int newIndex) {
    final list = [...state.destinations];
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    _session?.edit(_session!.draft.copyWith(destinations: list));
  }

  void addCountry(String code) => _session?.edit(
    _session!.draft.copyWith(
      countryChoices: _session!.draft.countryChoices.add(code),
    ),
  );
  void removeCountry(String code) => _session?.edit(
    _session!.draft.copyWith(
      countryChoices: _session!.draft.countryChoices.remove(code),
    ),
  );

  /// 需明確儲存的欄位是否仍有變更，不含已生效的 Day 操作。
  bool get hasChanges => _session?.dirty ?? false;

  /// 目前與 baseline 不同、還沒送出成功的欄位(空白標題不算)。
  Set<EditField> get unsentFields {
    final s = _session;
    if (s == null) return const {};
    final d = s.draft;
    final b = s.baseline;
    return {
      if (d.title.trim().isNotEmpty && d.title != b.title) EditField.title,
      if (!d.sameDestinations(b)) EditField.destinations,
      if (!d.sameCountries(b)) EditField.countries,
      if (d.description != b.description) EditField.description,
      if (d.lang != b.lang) EditField.lang,
      if (d.published != b.published) EditField.published,
    };
  }

  /// 欄位提交失敗的持續性訊息，與 Day 操作錯誤分開呈現。
  String? get saveError => _session?.error;

  /// diff-only PUT 使用送出快照，成功只更新該快照的 baseline。
  Future<DraftAccepted<_TripMetadata, void>> _writeMetadata(
    DraftSnapshot<_TripMetadata> snapshot,
  ) async {
    final baseline = snapshot.baseline;
    final draft = snapshot.draft.title.trim().isEmpty
        ? snapshot.draft.copyWith(title: baseline.title)
        : snapshot.draft;
    await _repo.updateTrip(
      tripId,
      title: draft.title != baseline.title ? draft.title : null,
      description: draft.description != baseline.description
          ? draft.description
          : null,
      lang: draft.lang != baseline.lang ? draft.lang : null,
      countries: draft.sameCountries(baseline) ? null : draft.countriesValue,
      destinationCountries: draft.sameCountries(baseline)
          ? null
          : draft.fromDestinationsValue,
      published: draft.published != baseline.published
          ? (draft.published ? 1 : 0)
          : null,
      destinations: !draft.sameDestinations(baseline)
          ? draft.destinations
          : null,
    );
    if (!_disposed) {
      ref.invalidate(myTripsProvider);
      ref.invalidate(tripDetailProvider(tripId));
    }
    return DraftAccepted(draft: draft, result: null);
  }

  /// 無變更不送空 body；提交中的再次操作交由 session 擋下。
  Future<DraftSaved<void>?> save() async => _session?.submit();

  /// flush 最多重送幾輪:送出期間使用者又改了欄位會再髒,超過就放棄回報未完成。
  static const _flushMaxRounds = 5;

  /// 按「完成」:等進行中的送出結束,再把剩下的變更送完。true=全部已生效,
  /// false=有欄位送出失敗(輸入仍保留,錯誤由 [saveError] 提供)。
  Future<bool> flush() async {
    final s = _session;
    if (s == null) return true;
    for (var i = 0; i < _flushMaxRounds; i++) {
      if (s.submitting) {
        final idle = Completer<void>();
        void listener() {
          if (!s.submitting && !idle.isCompleted) idle.complete();
        }

        s.addListener(listener);
        await idle.future;
        s.removeListener(listener);
      }
      if (!s.dirty) return true;
      if (await s.submit() == null) return false;
    }
    return !s.dirty;
  }

  /// 關閉當下重新檢查，較新的輸入不能被舊成功結果帶離畫面。
  bool canFinish(DraftSaved<void> saved) => _session?.canFinish(saved) ?? false;

  /// POST /trips/:id/days/shift，整體平移所有 day/date。
  Future<bool> shiftStartDate(String startDate) async {
    if (state.loading || state.shifting) return false;
    final nextStartDate = startDate.trim();
    if (!_isIsoDate(nextStartDate)) {
      state = state.copyWith(error: '請輸入 YYYY-MM-DD 日期');
      return false;
    }
    state = state.copyWith(shifting: true, error: null);
    final ({String newStartDate, String? newEndDate, int daysShifted}) result;
    try {
      result = await _repo.shiftDays(tripId: tripId, startDate: nextStartDate);
    } on Exception {
      if (_disposed) return false;
      state = state.copyWith(shifting: false, error: '平移失敗，請稍後再試');
      return false;
    }
    List<TripDay> days;
    try {
      days = await _repo.fetchDays(tripId);
    } on Exception {
      if (_disposed) return false;
      final from = DateTime.tryParse(_firstDate(state.days) ?? '');
      final delta = from == null
          ? 0
          : DateTime.parse(result.newStartDate).difference(from).inHours;
      days = [for (final day in state.days) day.shifted((delta / 24).round())];
    }
    if (_disposed) return false;
    _invalidateTripDays();
    state = state.copyWith(
      shifting: false,
      days: days,
      startDate: result.newStartDate,
      endDate: result.newEndDate,
      error: null,
    );
    return true;
  }

  /// POST /trips/:id/days，在最前或最後新增一天。
  Future<bool> addDay(String position) async {
    if (state.loading || state.daysMutating || state.shifting) return false;
    if (position != 'start' && position != 'end') return false;
    state = state.copyWith(daysMutating: true, error: null);
    try {
      await _repo.createDay(tripId: tripId, position: position);
      final days = await _repo.fetchDays(tripId);
      if (_disposed) return false;
      _invalidateTripDays();
      state = state.copyWith(
        daysMutating: false,
        days: days,
        startDate: _firstDate(days) ?? state.startDate,
        endDate: _lastDate(days) ?? state.endDate,
        error: null,
      );
      return true;
    } on Exception {
      if (_disposed) return false;
      state = state.copyWith(daysMutating: false, error: '新增天數失敗，請稍後再試');
      return false;
    }
  }

  /// POST /trips/:id/days，以 insert/date 新增中間缺少的日期。
  Future<bool> addMissingDay(String date) async {
    if (state.loading || state.daysMutating || state.shifting) return false;
    final missingDate = date.trim();
    if (!_isIsoDate(missingDate)) {
      state = state.copyWith(error: '請輸入 YYYY-MM-DD 日期');
      return false;
    }
    state = state.copyWith(daysMutating: true, error: null);
    try {
      await _repo.createDay(
        tripId: tripId,
        position: 'insert',
        date: missingDate,
      );
      final days = await _repo.fetchDays(tripId);
      if (_disposed) return false;
      _invalidateTripDays();
      state = state.copyWith(
        daysMutating: false,
        days: days,
        startDate: _firstDate(days) ?? state.startDate,
        endDate: _lastDate(days) ?? state.endDate,
        error: null,
      );
      return true;
    } on Exception {
      if (_disposed) return false;
      state = state.copyWith(daysMutating: false, error: '新增缺少日期失敗，請稍後再試');
      return false;
    }
  }

  /// DELETE /trips/:id/days/:num，並以 stable Day id 解決 response ambiguity。
  ///
  /// request 例外不代表 server 未 commit；此時只以 network-only summaries 驗證
  /// target id 是否仍存在，不會自動重送 positional dayNum DELETE。
  Future<DayDeletionResult?> deleteDay(TripDay target) async {
    if (state.loading || state.daysMutating || state.shifting) return null;
    state = state.copyWith(daysMutating: true, error: null);
    try {
      final removed = await _repo.deleteDay(
        tripId: tripId,
        dayNum: target.dayNum,
      );
      _pendingDayDeletion = _PendingDayDeletion(
        targetId: target.id,
        commitKnown: true,
        removedEntryCount: removed,
      );
      _invalidateTripDays();
    } on Exception {
      _pendingDayDeletion = _PendingDayDeletion(
        targetId: target.id,
        commitKnown: false,
      );
    }
    if (_disposed) return null;
    return resolvePendingDayDeletion();
  }

  /// 只用 network-only summaries 解決待確認刪除；絕不重送 DELETE。
  Future<DayDeletionResult?> resolvePendingDayDeletion() async {
    final pending = _pendingDayDeletion;
    if (pending == null || _dayDeletionResolutionInFlight) {
      return null;
    }
    _dayDeletionResolutionInFlight = true;
    if (!_disposed) {
      state = state.copyWith(daysMutating: true, error: null);
    }
    try {
      final days = await _repo.fetchDays(
        tripId,
        policy: CacheReadPolicy.networkOnly,
      );
      if (_disposed) return null;
      final targetStillPresent = days.any((day) => day.id == pending.targetId);
      if (pending.commitKnown && targetStillPresent) {
        state = state.copyWith(
          daysMutating: true,
          error: '行程日已刪除，但 server 尚未回傳更新後的行程日',
        );
        return (
          resolution: DayDeletionResolution.verificationRequired,
          removedEntryCount: pending.removedEntryCount,
        );
      }

      _pendingDayDeletion = null;
      state = state.copyWith(
        daysMutating: false,
        days: days,
        startDate: _firstDate(days) ?? state.startDate,
        endDate: _lastDate(days) ?? state.endDate,
        error: null,
      );
      if (targetStillPresent) {
        return (
          resolution: DayDeletionResolution.targetStillPresent,
          removedEntryCount: null,
        );
      }
      if (!pending.commitKnown) _invalidateTripDays();
      return (
        resolution: DayDeletionResolution.committed,
        removedEntryCount: pending.removedEntryCount,
      );
    } on Exception {
      if (_disposed) return null;
      state = state.copyWith(
        daysMutating: true,
        error: pending.commitKnown
            ? '行程日已刪除，但重新整理失敗，請再試一次'
            : '無法確認行程日是否已刪除，請再試一次',
      );
      return (
        resolution: DayDeletionResolution.verificationRequired,
        removedEntryCount: pending.removedEntryCount,
      );
    } finally {
      _dayDeletionResolutionInFlight = false;
    }
  }

  TripDay? dayById(int id) {
    for (final day in state.days) {
      if (day.id == id) return day;
    }
    return null;
  }

  /// 重新確認 stable Day id 時只讀取 server 最新狀態，不送出 DELETE。
  Future<bool> refreshDaysForDeletionRetry() async {
    if (state.loading || state.daysMutating || state.shifting) return false;
    state = state.copyWith(daysMutating: true, error: null);
    try {
      final days = await _repo.fetchDays(
        tripId,
        policy: CacheReadPolicy.networkOnly,
      );
      if (_disposed) return false;
      state = state.copyWith(
        daysMutating: false,
        days: days,
        startDate: _firstDate(days) ?? state.startDate,
        endDate: _lastDate(days) ?? state.endDate,
        error: null,
      );
      return true;
    } on Exception {
      if (_disposed) return false;
      state = state.copyWith(daysMutating: false, error: '無法重新確認行程日，請再試一次');
      return false;
    }
  }

  void _invalidateTripDays() {
    ref.invalidate(myTripsProvider);
    ref.invalidate(tripDetailProvider(tripId));
    ref.invalidate(tripDaysProvider(tripId));
  }
}

final editTripControllerProvider = NotifierProvider.autoDispose
    .family<EditTripController, EditTripState, String>(EditTripController.new);

bool _isIsoDate(String value) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);

String? _firstDate(List<TripDay> days) {
  for (final day in days) {
    final date = day.date;
    if (date != null && date.isNotEmpty) return date;
  }
  return null;
}

String? _lastDate(List<TripDay> days) {
  for (final day in days.reversed) {
    final date = day.date;
    if (date != null && date.isNotEmpty) return date;
  }
  return null;
}
