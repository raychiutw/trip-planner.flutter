/// 建立行程狀態機:目的地清單 + 日期模式(固定/彈性)+ 每地天數 + 送出。
/// 送出時衍生 name(見 trip_form_logic)與國家(見 models/trip_countries)。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/draft_session.dart';
import '../../../app/error_message.dart';
import '../../../models/destination_input.dart';
import '../../../models/expense_settings.dart';
import '../../../models/trip_countries.dart';
import '../trip_currencies.dart';
import '../trip_form_logic.dart';

enum TripDateMode { fixed, flexible }

/// 新增成功的行程；分帳設定另外寫入，失敗不擋新增。
typedef CreatedTrip = ({String tripId, bool currenciesSaved});

class CreateTripState {
  CreateTripState({
    List<DestinationInput> destinations = const [],
    this.dateMode = TripDateMode.fixed,
    this.fixedStart,
    this.fixedEnd,
    required this.flexYear,
    required this.flexMonth,
    this.flexDayCount = 5,
    this.name = '',
    this.description = '',
    this.countryChoices = const CountryChoices(),
    this.currencyChoice,
  }) : destinations = List.unmodifiable(destinations);

  final List<DestinationInput> destinations;
  final TripDateMode dateMode;
  final String? fixedStart; // YYYY-MM-DD
  final String? fixedEnd;
  final int flexYear;
  final int flexMonth;
  final int flexDayCount;

  /// 使用者自己取的行程名稱；空白時由目的地衍生。
  final String name;
  final String description;
  final CountryChoices countryChoices;

  /// 使用者手動調整過的幣別；null 時依國家建議。
  final CurrencyDraft? currencyChoice;

  List<String> suggestedCurrencies(List<CurrencyOption> currencies) =>
      suggestCurrencies(countries, currencies, kDefaultHomeCurrency);

  CurrencyDraft currencyDraft(List<CurrencyOption> currencies) =>
      currencyChoice ??
      CurrencyDraft(
        homeCurrency: kDefaultHomeCurrency,
        travelCurrencies: suggestedCurrencies(currencies),
      );

  List<String> get suggestedCountries =>
      suggestedTripCountries(destinations.map((d) => d.country));

  List<String> get countries =>
      resolveTripCountries(const [], suggestedCountries, countryChoices);

  List<String> get countriesFromDestinations =>
      destinationCountriesToSave(countries, const [], const [], countryChoices);

  String? get startDate => dateMode == TripDateMode.fixed
      ? fixedStart
      : flexibleRange(flexYear, flexMonth, flexDayCount).$1;
  String? get endDate => dateMode == TripDateMode.fixed
      ? fixedEnd
      : flexibleRange(flexYear, flexMonth, flexDayCount).$2;

  int get totalDays {
    final s = startDate;
    final e = endDate;
    if (s == null || e == null || !isTripDatesValid(s, e)) return 0;
    return tripDayCount(s, e);
  }

  /// 固定日期兩端都填了卻不合法時的原因；其餘情況回 null。
  String? get dateError {
    if (dateMode != TripDateMode.fixed) return null;
    final s = fixedStart;
    final e = fixedEnd;
    if (s == null || e == null || isTripDatesValid(s, e)) return null;
    return tripDayCount(s, e) < 1 ? '結束日期不可早於開始日期' : '行程最多 30 天，請縮短日期範圍';
  }

  bool get canSubmit =>
      destinations.isNotEmpty &&
      destinations.length <= 30 &&
      startDate != null &&
      endDate != null &&
      isTripDatesValid(startDate!, endDate!);

  CreateTripState copyWith({
    List<DestinationInput>? destinations,
    TripDateMode? dateMode,
    String? fixedStart,
    String? fixedEnd,
    int? flexYear,
    int? flexMonth,
    int? flexDayCount,
    String? name,
    String? description,
    CountryChoices? countryChoices,
    CurrencyDraft? currencyChoice,
  }) {
    return CreateTripState(
      destinations: destinations ?? this.destinations,
      dateMode: dateMode ?? this.dateMode,
      fixedStart: fixedStart ?? this.fixedStart,
      fixedEnd: fixedEnd ?? this.fixedEnd,
      flexYear: flexYear ?? this.flexYear,
      flexMonth: flexMonth ?? this.flexMonth,
      flexDayCount: flexDayCount ?? this.flexDayCount,
      name: name ?? this.name,
      description: description ?? this.description,
      countryChoices: countryChoices ?? this.countryChoices,
      currencyChoice: currencyChoice ?? this.currencyChoice,
    );
  }

  /// 比較目的地、日期與描述，判斷是否仍為同一份行程草稿。
  bool equivalent(CreateTripState other) =>
      listEquals(destinations, other.destinations) &&
      dateMode == other.dateMode &&
      fixedStart == other.fixedStart &&
      fixedEnd == other.fixedEnd &&
      flexYear == other.flexYear &&
      flexMonth == other.flexMonth &&
      flexDayCount == other.flexDayCount &&
      name == other.name &&
      description == other.description &&
      countryChoices == other.countryChoices &&
      currencyChoice == other.currencyChoice;
}

class CreateTripController extends Notifier<CreateTripState> {
  late DraftSession<CreateTripState, CreatedTrip> _session;

  @override
  CreateTripState build() {
    final now = DateTime.now();
    _session = DraftSession<CreateTripState, CreatedTrip>(
      initial: CreateTripState(flexYear: now.year, flexMonth: now.month),
      equivalent: (a, b) => a.equivalent(b),
      write: (snapshot) async {
        final draft = snapshot.draft;
        final result = await ref
            .read(tripRepositoryProvider)
            .createTrip(
              name: draft.name.trim().isEmpty
                  ? deriveTripName(draft.destinations)
                  : draft.name.trim(),
              startDate: draft.startDate!,
              endDate: draft.endDate!,
              description: draft.description.isEmpty ? null : draft.description,
              countries: draft.countries.isEmpty
                  ? null
                  : draft.countries.join(','),
              destinationCountries: draft.countriesFromDestinations.isEmpty
                  ? null
                  : draft.countriesFromDestinations.join(','),
              destinations: draft.destinations,
            );
        final currencies = ref.read(currencyOptionsProvider).value;
        var currenciesSaved = true;
        if (currencies != null) {
          try {
            await ref
                .read(expenseRepositoryProvider)
                .updateSettings(
                  result.tripId,
                  initialSettingsPatch(draft.currencyDraft(currencies)),
                );
          } on Exception {
            currenciesSaved = false;
          }
        }
        return DraftAccepted(
          draft: draft,
          result: (tripId: result.tripId, currenciesSaved: currenciesSaved),
        );
      },
      describeError: (error) => error is ApiError && error.status == 409
          ? '行程新增衝突，請再試一次'
          : tripLimitMessage(error) ?? '新增失敗，請稍後再試',
    );
    // Riverpod 只呈現 session 的草稿，提交與錯誤也由同一 owner 發出通知。
    _session.addListener(() => state = _session.draft);
    ref.onDispose(_session.dispose);
    return _session.draft;
  }

  @override
  bool updateShouldNotify(CreateTripState previous, CreateTripState next) =>
      true;

  bool get hasChanges => _session.dirty;

  /// 目前是否正在送出新增行程請求。
  bool get submitting => _session.submitting;

  /// 最近新增成功的憑證是否仍對應目前草稿。
  bool get isSaved => _session.isSaved;

  /// 送出中或新增成功尚未離頁時，都暫停編輯以避免重複新增。
  bool get editingEnabled => !submitting && !isSaved;

  /// 最近一次新增失敗的說明，由草稿 session 管理。
  String? get error => _session.error;

  /// 草稿符合新增條件，且 session 目前允許送出。
  bool get canSubmit => state.canSubmit && _session.canSubmit;

  void _edit(CreateTripState next) {
    if (editingEnabled) _session.edit(next);
  }

  void addDestination(DestinationInput d) =>
      _edit(state.copyWith(destinations: [...state.destinations, d]));

  void removeDestination(int index) => _edit(
    state.copyWith(destinations: [...state.destinations]..removeAt(index)),
  );

  void reorderDestination(int oldIndex, int newIndex) {
    final list = [...state.destinations];
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    _edit(state.copyWith(destinations: list));
  }

  void setDateMode(TripDateMode m) => _edit(state.copyWith(dateMode: m));
  void setFixedStart(String d) => _edit(state.copyWith(fixedStart: d));
  void setFixedEnd(String d) => _edit(state.copyWith(fixedEnd: d));
  void setFlexMonth(int year, int month) =>
      _edit(state.copyWith(flexYear: year, flexMonth: month));
  void setFlexDayCount(int n) =>
      _edit(state.copyWith(flexDayCount: n.clamp(1, 30)));
  void setName(String s) => _edit(state.copyWith(name: s));
  void setDescription(String s) => _edit(state.copyWith(description: s));

  void addCountry(String code) =>
      _edit(state.copyWith(countryChoices: state.countryChoices.add(code)));
  void removeCountry(String code) =>
      _edit(state.copyWith(countryChoices: state.countryChoices.remove(code)));

  void setCurrencies(CurrencyDraft draft) =>
      _edit(state.copyWith(currencyChoice: draft));

  void setQuota(int index, int n) {
    final list = [...state.destinations];
    list[index] = list[index].copyWith(dayQuota: n);
    _edit(state.copyWith(destinations: list));
  }

  /// 送出當下草稿；只有仍有效的 session 憑證能完成導頁。
  Future<DraftSaved<CreatedTrip>?> submit() async {
    if (!canSubmit) return null;
    return _session.submit();
  }

  /// 憑證必須仍屬於目前 session 的已接受草稿，才能導航。
  bool canFinish(DraftSaved<CreatedTrip> saved) => _session.canFinish(saved);
}

final createTripControllerProvider =
    NotifierProvider.autoDispose<CreateTripController, CreateTripState>(
      CreateTripController.new,
    );
