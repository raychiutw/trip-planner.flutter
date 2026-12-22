/// 行程倒數狀態（出發前／行程中／已結束），與 Web 版同一組規則與案例。
library;

sealed class TripCountdown {
  const TripCountdown();
}

class TripCountdownUpcoming extends TripCountdown {
  const TripCountdownUpcoming(this.days);

  final int days;
}

class TripCountdownOngoing extends TripCountdown {
  const TripCountdownOngoing(this.dayNum);

  final int dayNum;
}

class TripCountdownEnded extends TripCountdown {
  const TripCountdownEnded();
}

/// 依行程起迄日（YYYY-MM-DD）與行程時區的今天算出狀態；沒有起日或格式錯誤回 null。
TripCountdown? tripCountdown({
  required String? startDate,
  required String? endDate,
  required String today,
}) {
  final start = _parseDate(startDate);
  final now = _parseDate(today);
  if (start == null || now == null) return null;
  final end = _parseDate(endDate) ?? start;
  if (now.isBefore(start)) {
    return TripCountdownUpcoming(start.difference(now).inDays);
  }
  if (now.isAfter(end)) return const TripCountdownEnded();
  return TripCountdownOngoing(now.difference(start).inDays + 1);
}

/// hero 統計格的標籤與數值。
({String label, String value}) tripCountdownStat(TripCountdown status) =>
    switch (status) {
      TripCountdownUpcoming(:final days) => (label: '出發倒數', value: '$days 天'),
      TripCountdownOngoing(:final dayNum) => (
        label: '行程中',
        value: '第 $dayNum 天',
      ),
      TripCountdownEnded() => (label: '行程', value: '已結束'),
    };

const _zoneOffsets = <String, Duration>{
  'Asia/Tokyo': Duration(hours: 9),
  'Asia/Seoul': Duration(hours: 9),
  'Asia/Taipei': Duration(hours: 8),
};

const _tripIdPrefixZones = <String, String>{
  'okinawa': 'Asia/Tokyo',
  'kyoto': 'Asia/Tokyo',
  'busan': 'Asia/Seoul',
  'banqiao': 'Asia/Taipei',
};

const _countryZones = <String, String>{
  'JP': 'Asia/Tokyo',
  'KR': 'Asia/Seoul',
  'TW': 'Asia/Taipei',
};

/// 行程時區：tripId 前綴（同 Web `TRIP_TIMEZONE`）優先，其次單一國家；都沒有回 null。
TripCountdown? tripCountdownAt(
  DateTime now, {
  required String tripId,
  String? startDate,
  String? endDate,
  String? countries,
}) => tripCountdown(
  startDate: startDate,
  endDate: endDate,
  today: tripLocalToday(
    now,
    timeZone: tripTimeZone(tripId: tripId, countries: countries),
  ),
);

String? tripTimeZone({required String tripId, String? countries}) {
  final byPrefix = _tripIdPrefixZones[tripId.split('-').first];
  if (byPrefix != null) return byPrefix;
  final codes = (countries ?? '')
      .split(',')
      .map((c) => c.trim().toUpperCase())
      .where((c) => c.isNotEmpty)
      .toList();
  return codes.length == 1 ? _countryZones[codes.single] : null;
}

/// [now] 在行程時區的日期（YYYY-MM-DD）；時區未知時用裝置本地日期。
String tripLocalToday(DateTime now, {String? timeZone}) {
  final offset = _zoneOffsets[timeZone];
  final local = offset == null ? now.toLocal() : now.toUtc().add(offset);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
}

final _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

DateTime? _parseDate(String? value) {
  final match = _isoDate.firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  return DateTime.utc(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
}
