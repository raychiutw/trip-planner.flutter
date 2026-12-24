import 'dart:async';

import 'package:flutter/material.dart';

import '../models/display_format.dart';
import '../theme/tokens.dart';
import 'tp_inline_picker_field.dart';

/// 表單卡片裡的日期列：名稱在左、日期（`7 月 1 日（三）`）在右，點了在下方展開月曆。
///
/// 選到日期就呼叫 [onChanged]；翻月、換年份不算選。月曆維持展開，要收合時把
/// [group] 的值設成 null。
class TpCompactDateField extends StatefulWidget {
  const TpCompactDateField({
    super.key,
    required this.label,
    this.semanticLabel,
    required this.value,
    required this.firstDate,
    required this.lastDate,
    required this.onChanged,
    this.group,
    this.buttonKey,
    this.clearKey,
    this.onCleared,
    this.initialMonth,
    this.enabled = true,
    this.emptyLabel = '選擇',
    this.errorKey,
    this.errorText,
  });

  final String label;

  /// 讀屏與清除鈕用的完整名稱（「出發日期」）。
  final String? semanticLabel;
  final DateTime? value;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onChanged;
  final TpTimeFieldGroup? group;
  final Key? buttonKey;
  final Key? clearKey;

  /// 給了才可以清除。
  final VoidCallback? onCleared;

  /// 還沒選日期時月曆先翻到這一天的月份；省略是本月。
  final DateTime? initialMonth;
  final bool enabled;
  final String emptyLabel;
  final Key? errorKey;
  final String? errorText;

  @override
  State<TpCompactDateField> createState() => _TpCompactDateFieldState();
}

class _TpCompactDateFieldState extends State<TpCompactDateField> {
  /// 月曆換年份時會先回報翻頁、再於同一次呼叫回報日期；那不是使用者選的日期。
  bool _paging = false;

  bool _inRange(DateTime date) =>
      !date.isBefore(DateUtils.dateOnly(widget.firstDate)) &&
      !date.isAfter(DateUtils.dateOnly(widget.lastDate));

  void _changed(DateTime date) {
    if (_paging) return;
    widget.onChanged(date);
  }

  void _paged(DateTime _) {
    _paging = true;
    scheduleMicrotask(() => _paging = false);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    return TpInlinePickerField(
      rowPadding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s1,
      ),
      label: widget.label,
      semanticLabel: widget.semanticLabel,
      display: value == null ? widget.emptyLabel : formatFormDate(value),
      pickerName: '日期',
      group: widget.group,
      enabled: widget.enabled,
      buttonKey: widget.buttonKey,
      clearKey: widget.clearKey,
      onCleared: value == null ? null : widget.onCleared,
      errorKey: widget.errorKey,
      errorText: widget.errorText,
      pickerBuilder: (context) {
        final today = DateUtils.dateOnly(DateTime.now());
        final month = value == null ? widget.initialMonth : null;
        final opensAt = month != null && _inRange(month) ? month : null;
        return CalendarDatePicker(
          initialDate: value != null && _inRange(value) ? value : null,
          currentDate: opensAt ?? (_inRange(today) ? today : widget.firstDate),
          calendarDelegate: opensAt == null
              ? const GregorianCalendarDelegate()
              : _OpensAtDelegate(opensAt),
          firstDate: widget.firstDate,
          lastDate: widget.lastDate,
          onDateChanged: _changed,
          onDisplayedMonthChanged: _paged,
        );
      },
    );
  }
}

/// `CalendarDatePicker` 只能用 `currentDate` 決定先翻到哪個月，但那一天會被標成
/// 「今天」。這裡認得那個起點，不讓它被當成今天。
class _OpensAtDelegate extends GregorianCalendarDelegate {
  const _OpensAtDelegate(this.opensAt);

  final DateTime opensAt;

  @override
  DateTime dateOnly(DateTime date) =>
      identical(date, opensAt) ? date : super.dateOnly(date);

  @override
  bool isSameDay(DateTime? dateA, DateTime? dateB) =>
      !identical(dateA, opensAt) && super.isSameDay(dateA, dateB);
}
