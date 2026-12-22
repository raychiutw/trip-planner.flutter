import 'package:flutter/material.dart';

import '../../../models/day.dart';
import '../../../models/segment.dart';
import '../../../theme/tokens.dart';
import '../../../models/display_format.dart';

int? dayTotalHours(TripDay day) {
  String? min;
  String? max;
  for (final e in day.timeline) {
    final start = e.startTime ?? e.time;
    final end = e.endTime ?? e.startTime ?? e.time;
    if (start != null && (min == null || start.compareTo(min) < 0)) {
      min = start;
    }
    if (end != null && (max == null || end.compareTo(max) > 0)) {
      max = end;
    }
  }
  final from = _minutes(min);
  final to = _minutes(max);
  if (from == null || to == null || to <= from) return null;
  return ((to - from) / 60).round();
}

int? _minutes(String? value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  return int.parse(match[1]!) * 60 + int.parse(match[2]!);
}

int dayTotalDistanceM(TripDay day, List<TripSegment> segments) {
  final segmentByPair = <String, TripSegment>{
    for (final segment in segments)
      if (segment.fromEntryId != null && segment.toEntryId != null)
        '${segment.fromEntryId}-${segment.toEntryId}': segment,
  };
  var total = 0;
  for (var i = 1; i < day.timeline.length; i++) {
    final prev = day.timeline[i - 1];
    final curr = day.timeline[i];
    total +=
        segmentByPair['${prev.id}-${curr.id}']?.distanceM ??
        prev.travel?.distanceM ??
        0;
  }
  return total;
}

class DayCard extends StatelessWidget {
  const DayCard({super.key, required this.day, this.segments = const []});

  final TripDay day;
  final List<TripSegment> segments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = day.label?.trim() ?? '';
    final date = formatMonthDayWeekday(day.date);
    final title = label.isNotEmpty ? label : date ?? dayLabel(day.dayNum);
    final totalM = dayTotalDistanceM(day, segments);
    final hours = dayTotalHours(day);
    final summary = [
      if (day.timeline.isNotEmpty) '${day.timeline.length} 個停留點',
      if (totalM > 0) '${(totalM / 1000).round()} km',
      if (hours != null) '$hours 小時',
    ].join(' · ');

    return DecoratedBox(
      key: ValueKey('day-card-${day.dayNum}'),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primaryContainer, scheme.tintSubtle],
          ),
        ),
        child: Row(
          spacing: 14,
          children: [
            ExcludeSemantics(
              child: Container(
                key: ValueKey('day-card-badge-${day.dayNum}'),
                constraints: const BoxConstraints(minWidth: 54, minHeight: 54),
                padding: const EdgeInsets.all(TpSpacing.s1),
                decoration: BoxDecoration(
                  color: scheme.tintFill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Day',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onPrimary,
                      ),
                    ),
                    Text(
                      '${day.dayNum}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        color: scheme.onPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label.isNotEmpty && date != null)
                    Text(
                      date,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onPrimaryContainer,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  Semantics(
                    header: true,
                    label: 'Day ${day.dayNum}：$title',
                    excludeSemantics: true,
                    child: Text(
                      title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (summary.isNotEmpty)
                    Text(
                      summary,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w400,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
