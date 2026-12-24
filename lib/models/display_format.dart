/// 跨畫面共用的顯示字串格式:時間範圍與 Day 標籤只在這裡定義,各畫面不各寫一套。
library;

/// 起訖時間範圍,例如 `09:30 - 11:00`(半形冒號、半形連字號,搭配等寬數字)。
///
/// 曾經定版全形冒號,但 CJK 字型 fallback 讓冒號兩側留白過寬,於 0.33.0 改回半形。
///
/// 只有一端時回單一時間,兩端皆空回空字串(佔位文字如「未設定時間」由呼叫端決定)。
String formatTimeRange(String? start, String? end) {
  final from = _normalizeTime(start);
  final to = _normalizeTime(end);
  if (from.isEmpty && to.isEmpty) return '';
  if (from.isEmpty) return to;
  if (to.isEmpty) return from;
  return '$from - $to';
}

/// 停留點的時間欄：起訖都有顯示範圍；只有一端時優先用自由文字 [time]，
/// 沒有才退回該端。列印與 PDF 共用，兩邊不各寫一套。
String formatEntryTime(String? start, String? end, String? time) {
  final from = (start ?? '').trim();
  final to = (end ?? '').trim();
  if (from.isNotEmpty && to.isNotEmpty) return formatTimeRange(from, to);
  final free = (time ?? '').trim();
  if (free.isNotEmpty) return free;
  return from.isNotEmpty ? from : to;
}

String _normalizeTime(String? value) =>
    (value ?? '').trim().replaceAll('：', ':');

String formatTravelDistance(int meters) {
  if (meters < 1000) return '${(meters / 50).round() * 50} m';
  if (meters >= 10000) return '${(meters / 1000).round()} km';
  final km = (meters / 1000).toStringAsFixed(1);
  return '${km.endsWith('.0') ? km.substring(0, km.length - 2) : km} km';
}

/// Day 標籤,例如 `Day 2` 或 `Day 2 · 首里城`。
///
/// [title] 為空或本身就是預設的 `Day N` 時不重複顯示。
String dayLabel(int dayNum, {String? title}) {
  final base = 'Day $dayNum';
  final text = title?.trim();
  if (text == null || text.isEmpty || text == base) return base;
  return '$base · $text';
}

/// 後端 `datetime('now')` 寫的 `YYYY-MM-DD HH:MM:SS` 是 UTC 但沒有時區標記，
/// 直接截字串顯示會差一個時區。這裡視為 UTC 換成本地時間，輸出 `YYYY-MM-DD HH:MM`。
///
/// 已帶 `Z` 或 `±hh:mm` 的 ISO 字串照該時區換算；解析不了就原樣回傳。
/// [localOffset] 供測試固定時區，正式使用留空走裝置時區。
String formatUtcTimestamp(String value, {Duration? localOffset}) {
  final utc = parseUtcTimestamp(value);
  if (utc == null) return value;
  final local = localOffset == null ? utc.toLocal() : utc.add(localOffset);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

DateTime? parseUtcTimestamp(String value) {
  final iso = value.trim().replaceFirst(' ', 'T');
  final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(iso);
  return DateTime.tryParse(hasZone ? iso : '${iso}Z')?.toUtc();
}

String formatClock(int hour, int minute) =>
    '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

String weekdayLabel(DateTime date) => _weekdays[date.weekday - 1];

String? formatMonthDayWeekday(String? value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value ?? '');
  if (match == null) return null;
  final date = DateTime.utc(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
  return '${date.month}/${date.day}（${weekdayLabel(date)}）';
}

/// `2026-07-01` → `7/1`；格式不合回 null。
String? formatMonthDay(String? value) =>
    formatMonthDayWeekday(value)?.split('（').first;

/// 表單日期欄位的目前值，例如 `7 月 1 日（三）`；不是 [thisYear] 的加上年份。
String formatFormDate(DateTime date, {int? thisYear}) {
  final year = date.year == (thisYear ?? DateTime.now().year)
      ? ''
      : '${date.year} 年 ';
  return '$year${date.month} 月 ${date.day} 日'
      '（${weekdayLabel(date)}）';
}

/// 行程日期範圍，例如 `7/1（三）– 7/5（日）`；同一天或沒有迄日只顯示一天，沒有起日回 null。
String? formatTripDateRange(String? start, String? end) {
  final first = formatMonthDayWeekday(start);
  if (first == null) return null;
  final last = formatMonthDayWeekday(end);
  return last == null || end == start ? first : '$first– $last';
}

String? formatTripDatesWithCompanions(
  String? start,
  String? end,
  int? memberCount,
) {
  final dates = formatTripDateRange(start, end);
  final company = memberCount != null && memberCount > 0
      ? '$memberCount 位旅伴'
      : null;
  if (dates == null) return company;
  return company == null ? dates : '$dates· $company';
}
