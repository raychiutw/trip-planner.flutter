import 'dart:async';

import 'package:flutter/material.dart';

import '../app/adaptive.dart' show formatAppFullDate;
import '../theme/tokens.dart';
import 'tp_inline_picker_field.dart';

/// 表單卡片裡的日期列：名稱在左、本地化完整日期在右，點了在下方展開月曆。
///
/// 選到日期就呼叫 [onChanged]；翻月、換年份不算選。月曆維持展開，要收合時把
/// [group] 的值設成 null。
class TpCompactDateField extends StatefulWidget {
  const TpCompactDateField({
    super.key,
    required this.label,
    required this.value,
    required this.firstDate,
    required this.lastDate,
    required this.onChanged,
    this.group,
    this.buttonKey,
    this.enabled = true,
    this.emptyLabel = '選擇日期',
    this.errorKey,
    this.errorText,
  });

  final String label;
  final DateTime? value;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onChanged;
  final TpTimeFieldGroup? group;
  final Key? buttonKey;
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
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s1,
      ),
      child: TpInlinePickerField(
        label: widget.label,
        display: value == null
            ? widget.emptyLabel
            : formatAppFullDate(context, value),
        pickerName: '日期',
        group: widget.group,
        enabled: widget.enabled,
        buttonKey: widget.buttonKey,
        errorKey: widget.errorKey,
        errorText: widget.errorText,
        pickerBuilder: (context) {
          final today = DateUtils.dateOnly(DateTime.now());
          return CalendarDatePicker(
            initialDate: value != null && _inRange(value) ? value : null,
            currentDate: _inRange(today) ? today : widget.firstDate,
            firstDate: widget.firstDate,
            lastDate: widget.lastDate,
            onDateChanged: _changed,
            onDisplayedMonthChanged: _paged,
          );
        },
      ),
    );
  }
}
