/// 分帳設定（本國幣別、旅行幣別、結算幣別與匯率）與幣別清單的 model，
/// 以及行程表單送出分帳設定時的 PATCH 內容。
library;

import 'split_core.dart';

const kDefaultHomeCurrency = 'TWD';

/// `GET /api/currencies` 的項目。
class CurrencyOption {
  const CurrencyOption({
    required this.code,
    required this.name,
    required this.decimals,
    this.countries = const [],
  });

  factory CurrencyOption.fromJson(Map<String, dynamic> json) => CurrencyOption(
    code: json['code'] as String,
    name: json['name'] as String? ?? json['code'] as String,
    decimals: (json['decimals'] as num?)?.toInt() ?? 0,
    countries: (json['countries'] as List<dynamic>? ?? []).cast<String>(),
  );

  final String code;
  final String name;
  final int decimals;
  final List<String> countries;

  String get label => '$name $code';

  Currency get core =>
      Currency(code: code, decimals: decimals, countries: countries);
}

/// `GET /api/trips/:id/expense-settings`；沒設定過時 version 為 0。
class ExpenseSettings {
  const ExpenseSettings({
    required this.tripId,
    required this.homeCurrency,
    required this.travelCurrencies,
    required this.settlementCurrency,
    required this.rates,
    required this.version,
  });

  factory ExpenseSettings.fromJson(Map<String, dynamic> json) =>
      ExpenseSettings(
        tripId: json['tripId'] as String,
        homeCurrency: json['homeCurrency'] as String? ?? kDefaultHomeCurrency,
        travelCurrencies: (json['travelCurrencies'] as List<dynamic>? ?? [])
            .cast<String>(),
        settlementCurrency: json['settlementCurrency'] as String?,
        rates: (json['rates'] as Map<String, dynamic>? ?? {}).map(
          (code, rate) => MapEntry(code, rate as String),
        ),
        version: (json['version'] as num?)?.toInt() ?? 0,
      );

  final String tripId;
  final String homeCurrency;
  final List<String> travelCurrencies;
  final String? settlementCurrency;
  final Map<String, String> rates;
  final int version;

  bool get confirmed => version > 0;

  CurrencyDraft get draft => CurrencyDraft(
    homeCurrency: homeCurrency,
    travelCurrencies: travelCurrencies,
  );
}

/// 表單上的幣別選擇：本國幣別與有序的旅行幣別（第一個是預設幣別）。
class CurrencyDraft {
  const CurrencyDraft({
    required this.homeCurrency,
    required this.travelCurrencies,
  });

  final String homeCurrency;
  final List<String> travelCurrencies;

  CurrencyDraft withHome(String code) => CurrencyDraft(
    homeCurrency: code,
    travelCurrencies: [
      for (final c in travelCurrencies)
        if (c != code) c,
    ],
  );

  CurrencyDraft withTravel(List<String> codes) =>
      CurrencyDraft(homeCurrency: homeCurrency, travelCurrencies: codes);

  @override
  bool operator ==(Object other) =>
      other is CurrencyDraft &&
      other.homeCurrency == homeCurrency &&
      _sameList(other.travelCurrencies, travelCurrencies);

  @override
  int get hashCode =>
      Object.hash(homeCurrency, Object.hashAll(travelCurrencies));
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 新行程第一次寫入分帳設定的 PATCH 內容。
Map<String, Object?> initialSettingsPatch(CurrencyDraft draft) => {
  'expectedVersion': 0,
  if (draft.homeCurrency != kDefaultHomeCurrency)
    'homeCurrency': draft.homeCurrency,
  'travelCurrencies': draft.travelCurrencies,
};

sealed class SettingsPatch {
  const SettingsPatch();
}

class SettingsPatchReady extends SettingsPatch {
  const SettingsPatchReady(this.body);

  final Map<String, Object?> body;
}

/// 要移除的幣別是結算幣別：後端會拒絕，要先改結算幣別。
class SettingsPatchBlocked extends SettingsPatch {
  const SettingsPatchBlocked(this.settlementCurrency);

  final String settlementCurrency;
}

/// 已存設定改成 [next] 的 PATCH 內容：只送改到的欄位，移除的幣別一併拿掉匯率。
SettingsPatch buildSettingsPatch(ExpenseSettings saved, CurrencyDraft next) {
  final kept = {next.homeCurrency, ...next.travelCurrencies};
  final settlement = saved.settlementCurrency;
  if (settlement != null && !kept.contains(settlement)) {
    return SettingsPatchBlocked(settlement);
  }
  final rates = {
    for (final MapEntry(:key, :value) in saved.rates.entries)
      if (kept.contains(key)) key: value,
  };
  return SettingsPatchReady({
    'expectedVersion': saved.version,
    if (next.homeCurrency != saved.homeCurrency)
      'homeCurrency': next.homeCurrency,
    if (!saved.confirmed ||
        !_sameList(next.travelCurrencies, saved.travelCurrencies))
      'travelCurrencies': next.travelCurrencies,
    if (rates.length != saved.rates.length) 'rates': rates,
  });
}
