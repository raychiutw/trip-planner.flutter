/// 行程日 models（`GET /trips/:id/days?all=1` item）。
library;

import 'entry.dart';
import 'display_format.dart';

/// 行程日（trip_days），內嵌 timeline。
class TripDay {
  const TripDay({
    required this.id,
    required this.dayNum,
    this.date,
    this.dayOfWeek,
    this.label,
    this.title,
    required this.version,
    this.timeline = const [],
  });

  final int id;
  final int dayNum;

  /// `"YYYY-MM-DD"` 字串。
  final String? date;
  final String? dayOfWeek;
  final String? label;
  final String? title;
  final int version;
  final List<TimelineEntry> timeline;

  /// 2026-07 起日期是每日主標；舊 title/label 僅保留解析相容性。
  String get displayTitle {
    final value = date?.trim();
    if (value == null || value.isEmpty) return dayLabel(dayNum);
    final weekday = dayOfWeek?.trim();
    return weekday == null || weekday.isEmpty ? value : '$value（$weekday）';
  }

  TripDay shifted(int days) {
    final from = DateTime.tryParse(date ?? '');
    if (from == null) return this;
    final to = DateTime.utc(from.year, from.month, from.day + days);
    return TripDay(
      id: id,
      dayNum: dayNum,
      date: to.toIso8601String().substring(0, 10),
      dayOfWeek: weekdayLabel(to),
      label: label,
      title: title,
      version: version,
      timeline: timeline,
    );
  }

  factory TripDay.fromJson(Map<String, dynamic> json) {
    return TripDay(
      id: (json['id'] as num).toInt(),
      dayNum: ((json['dayNum'] ?? json['day_num']) as num).toInt(),
      date: json['date'] as String?,
      dayOfWeek: (json['dayOfWeek'] ?? json['day_of_week']) as String?,
      label: json['label'] as String?,
      title: json['title'] as String?,
      version: (json['version'] as num?)?.toInt() ?? 0,
      timeline: (json['timeline'] as List<dynamic>? ?? [])
          .map(
            (entryJson) =>
                TimelineEntry.fromJson(entryJson as Map<String, dynamic>),
          )
          .toList(),
    );
  }
}
