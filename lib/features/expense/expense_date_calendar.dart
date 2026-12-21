/// 記支出的日期月曆（iOS 慣例）：週日起始、可切換月份、選了就關閉；行程期間的日子粗體。
library;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;

import '../../models/expense_draft.dart' show todayIso;
import '../../theme/tokens.dart';

class ExpenseDateCalendar extends StatefulWidget {
  const ExpenseDateCalendar({
    super.key,
    required this.selected,
    required this.onPicked,
    this.tripStart,
    this.tripEnd,
    this.today,
  });

  final DateTime selected;
  final DateTime? tripStart;
  final DateTime? tripEnd;
  final ValueChanged<DateTime> onPicked;

  /// 測試用：固定「今天」。
  final DateTime? today;

  @override
  State<ExpenseDateCalendar> createState() => _ExpenseDateCalendarState();
}

class _ExpenseDateCalendarState extends State<ExpenseDateCalendar> {
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);

  static const _weekdays = ['日', '一', '二', '三', '四', '五', '六'];

  bool _inTrip(DateTime d) {
    final s = widget.tripStart;
    final e = widget.tripEnd;
    if (s == null || e == null) return false;
    final day = DateTime(d.year, d.month, d.day);
    final start = DateTime(s.year, s.month, s.day);
    final end = DateTime(e.year, e.month, e.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  void _shift(int delta) =>
      setState(() => _month = DateTime(_month.year, _month.month + delta));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = widget.today ?? DateTime.now();
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday % 7; // 週日 = 0
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = ((lead + daysInMonth) / 7).ceil();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SizedBox(width: TpSpacing.s2),
            Expanded(
              child: Text(
                '${_month.year}年${_month.month}月',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('expense-cal-prev'),
              tooltip: '上個月',
              onPressed: () => _shift(-1),
              icon: const Icon(CupertinoIcons.chevron_left, size: 20),
            ),
            IconButton(
              key: const ValueKey('expense-cal-next'),
              tooltip: '下個月',
              onPressed: () => _shift(1),
              icon: const Icon(CupertinoIcons.chevron_right, size: 20),
            ),
          ],
        ),
        Row(
          children: [
            for (final w in _weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    w,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: _cell(theme, r * 7 + c - lead + 1, daysInMonth, now),
                ),
            ],
          ),
      ],
    );
  }

  Widget _cell(ThemeData theme, int day, int daysInMonth, DateTime now) {
    if (day < 1 || day > daysInMonth) {
      return const SizedBox(height: TpSpacing.tapMin);
    }
    final scheme = theme.colorScheme;
    final date = DateTime(_month.year, _month.month, day);
    final iso = todayIso(date);
    final selected = iso == todayIso(widget.selected);
    final isToday = iso == todayIso(now);
    final inTrip = _inTrip(date);
    final Color? color = selected
        ? scheme.onPrimary
        : isToday
        ? scheme.primary
        : null;
    return Semantics(
      button: true,
      selected: selected,
      label: '${date.month}月$day日${inTrip ? '，行程期間' : ''}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('expense-cal-day-$iso'),
        customBorder: const CircleBorder(),
        onTap: () => widget.onPicked(date),
        child: SizedBox(
          height: TpSpacing.tapMin,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: selected
                  ? BoxDecoration(color: scheme.primary, shape: BoxShape.circle)
                  : null,
              child: Text(
                '$day',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: inTrip || selected
                      ? FontWeight.w700
                      : FontWeight.w400,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
