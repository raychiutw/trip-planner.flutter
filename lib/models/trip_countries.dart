/// 行程國家：常去國家清單（幣別清單裡的國家）與「目的地建議＋使用者增刪」的合成規則。
library;

const kTripCountries = <(String, String)>[
  ('TW', '台灣'),
  ('JP', '日本'),
  ('KR', '韓國'),
  ('HK', '香港'),
  ('MO', '澳門'),
  ('CN', '中國'),
  ('TH', '泰國'),
  ('VN', '越南'),
  ('SG', '新加坡'),
  ('MY', '馬來西亞'),
  ('PH', '菲律賓'),
  ('ID', '印尼'),
  ('KH', '柬埔寨'),
  ('US', '美國'),
  ('GU', '關島'),
  ('MP', '北馬利安納群島'),
  ('PW', '帛琉'),
  ('CA', '加拿大'),
  ('AU', '澳洲'),
  ('NZ', '紐西蘭'),
  ('DE', '德國'),
  ('FR', '法國'),
  ('IT', '義大利'),
  ('ES', '西班牙'),
  ('NL', '荷蘭'),
  ('BE', '比利時'),
  ('AT', '奧地利'),
  ('PT', '葡萄牙'),
  ('GR', '希臘'),
  ('FI', '芬蘭'),
  ('IE', '愛爾蘭'),
  ('LU', '盧森堡'),
  ('SK', '斯洛伐克'),
  ('SI', '斯洛維尼亞'),
  ('EE', '愛沙尼亞'),
  ('LV', '拉脫維亞'),
  ('LT', '立陶宛'),
  ('MT', '馬爾他'),
  ('CY', '賽普勒斯'),
  ('HR', '克羅埃西亞'),
  ('GB', '英國'),
  ('CH', '瑞士'),
  ('CZ', '捷克'),
  ('HU', '匈牙利'),
  ('DK', '丹麥'),
  ('SE', '瑞典'),
  ('NO', '挪威'),
  ('IS', '冰島'),
  ('TR', '土耳其'),
  ('AE', '阿聯'),
  ('IN', '印度'),
  ('MN', '蒙古'),
];

final Map<String, String> _names = {
  for (final (code, name) in kTripCountries) code: name,
};

String? normalizeTripCountry(String? code) {
  if (code == null) return null;
  final upper = code.trim().toUpperCase();
  return _names.containsKey(upper) ? upper : null;
}

String countryName(String code) => _names[code.toUpperCase()] ?? code;

/// 只保留清單內的代碼（轉大寫、去重複）；清單外的舊資料不進可編輯的選擇。
List<String> parseTripCountries(String? value) {
  if (value == null || value.isEmpty) return const [];
  final codes = <String>[];
  for (final raw in value.split(',')) {
    final code = normalizeTripCountry(raw);
    if (code != null && !codes.contains(code)) codes.add(code);
  }
  return List.unmodifiable(codes);
}

/// 使用者手動加入與移除的國家；手動移除的國家，之後的目的地建議也不會加回來。
class CountryChoices {
  const CountryChoices({this.added = const [], this.removed = const []});

  final List<String> added;
  final List<String> removed;

  CountryChoices add(String code) => CountryChoices(
    added: added.contains(code) ? added : [...added, code],
    removed: [
      for (final c in removed)
        if (c != code) c,
    ],
  );

  CountryChoices remove(String code) => CountryChoices(
    added: [
      for (final c in added)
        if (c != code) c,
    ],
    removed: removed.contains(code) ? removed : [...removed, code],
  );

  @override
  bool operator ==(Object other) =>
      other is CountryChoices &&
      _sameList(added, other.added) &&
      _sameList(removed, other.removed);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(added), Object.hashAll(removed));
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 目的地帶得出的國家（清單內、去重複、保持順序）。
List<String> suggestedTripCountries(Iterable<String?> destinationCountries) {
  final codes = <String>[];
  for (final raw in destinationCountries) {
    final code = normalizeTripCountry(raw);
    if (code != null && !codes.contains(code)) codes.add(code);
  }
  return codes;
}

/// 既有國家＋目的地建議＋手動加入，扣掉手動移除。
List<String> resolveTripCountries(
  List<String> base,
  Iterable<String?> destinationCountries,
  CountryChoices choices,
) {
  final all = <String>[];
  for (final code in [
    ...base,
    ...suggestedTripCountries(destinationCountries),
    ...choices.added,
  ]) {
    if (!all.contains(code)) all.add(code);
  }
  return [
    for (final c in all)
      if (!choices.removed.contains(c)) c,
  ];
}

bool _mayHaveDestinationIn(
  String code,
  Iterable<String?> destinationCountries,
) => destinationCountries.any((c) => c == null || c.toUpperCase() == code);

List<String> countriesFromDestinations(
  List<String> countries,
  String? recorded,
  Iterable<String?> destinationCountries,
) {
  final codes = parseTripCountries(recorded);
  return [
    for (final c in countries)
      if (codes.contains(c) && _mayHaveDestinationIn(c, destinationCountries))
        c,
  ];
}

List<String> withoutLeftoverCountries(
  List<String> base,
  List<String> fromDestinations,
  Iterable<String?> destinationCountries,
) => [
  for (final c in base)
    if (!fromDestinations.contains(c) ||
        _mayHaveDestinationIn(c, destinationCountries))
      c,
];

List<String> destinationCountriesToSave(
  List<String> countries,
  List<String> base,
  List<String> fromDestinations,
  CountryChoices choices,
) => [
  for (final c in countries)
    if (!choices.added.contains(c) &&
        (fromDestinations.contains(c) || !base.contains(c)))
      c,
];
