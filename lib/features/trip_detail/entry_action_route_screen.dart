import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/day.dart';
import '../../models/display_format.dart';
import '../../models/entry.dart';
import '../../models/segment.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../ui/tp_compact_time_field.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_picker_field.dart' show TpTimeFieldGroup;
import '../../ui/tp_segmented_control.dart';
import 'entry_mutations.dart';
import 'trip_providers.dart';
import 'widgets/day_card.dart' show dayTotalDistanceM;
import 'widgets/entry_duration.dart' show parseClockMinutes;

enum EntryRouteAction {
  move('移動', '移動停留點'),
  copy('複製', '複製停留點');

  const EntryRouteAction(this.label, this.title);

  final String label;
  final String title;
}

typedef _TimeRange = ({TimeOfDay start, TimeOfDay end});

enum _TimeSlot {
  original('同原時段'),
  morning('早上第一站', (
    start: TimeOfDay(hour: 9, minute: 0),
    end: TimeOfDay(hour: 11, minute: 30),
  )),
  lunch('午餐', (
    start: TimeOfDay(hour: 12, minute: 0),
    end: TimeOfDay(hour: 13, minute: 30),
  )),
  afternoon('午後', (
    start: TimeOfDay(hour: 14, minute: 0),
    end: TimeOfDay(hour: 16, minute: 30),
  )),
  dinner('晚餐', (
    start: TimeOfDay(hour: 18, minute: 0),
    end: TimeOfDay(hour: 20, minute: 0),
  )),
  custom('自訂時間');

  const _TimeSlot(this.description, [this.range]);

  final String description;
  final _TimeRange? range;

  String get label => switch (range) {
    final range? => '${_hm(range.start)}–${_hm(range.end)} $description',
    null => description,
  };
}

String _hm(TimeOfDay time) => formatClock(time.hour, time.minute);

int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

class EntryActionRouteScreen extends ConsumerStatefulWidget {
  const EntryActionRouteScreen({
    super.key,
    required this.tripId,
    required this.entryId,
    required this.action,
  });

  final String tripId;
  final int entryId;
  final EntryRouteAction action;

  @override
  ConsumerState<EntryActionRouteScreen> createState() =>
      _EntryActionRouteScreenState();
}

class _EntryActionRouteScreenState
    extends ConsumerState<EntryActionRouteScreen> {
  final _timeFields = TpTimeFieldGroup();
  late EntryRouteAction _action = widget.action;
  int? _targetDayId;
  _TimeSlot _slot = _TimeSlot.original;
  TimeOfDay? _customStart;
  TimeOfDay? _customEnd;
  bool _submitting = false;
  bool _finished = false;
  String? _error;

  @override
  void dispose() {
    _timeFields.dispose();
    super.dispose();
  }

  bool get _customComplete => _customStart != null && _customEnd != null;

  bool get _customValid =>
      _customComplete && _minutes(_customEnd!) > _minutes(_customStart!);

  _TimeRange? get _time => switch (_slot) {
    _TimeSlot.custom when _customValid => (
      start: _customStart!,
      end: _customEnd!,
    ),
    final slot => slot.range,
  };

  int get _entryId => widget.entryId < 0
      ? ref.read(tripRepositoryProvider).currentId(widget.entryId)
      : widget.entryId;

  bool _isSource(TripDay day) =>
      day.timeline.any((entry) => entry.id == _entryId);

  bool _selectable(TripDay day) =>
      _action == EntryRouteAction.copy || !_isSource(day);

  TripDay? _target(List<TripDay> days) {
    for (final day in days) {
      if (day.id == _targetDayId && _selectable(day)) return day;
    }
    return null;
  }

  TimelineEntry? _entry(List<TripDay> days) {
    for (final day in days) {
      for (final entry in day.timeline) {
        if (entry.id == _entryId) return entry;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tripDaysProvider(widget.tripId), (_, next) {
      if (next.hasValue &&
          !next.isLoading &&
          !next.hasError &&
          _targetDayId != null &&
          _target(next.requireValue) == null) {
        setState(() => _targetDayId = null);
      }
    });
    final daysAsync = ref.watch(tripDaysProvider(widget.tripId));
    final days = daysAsync.value ?? const <TripDay>[];
    final entry = _entry(days);
    final target = _target(days);
    final ready =
        entry != null &&
        target != null &&
        (_slot != _TimeSlot.custom || _customValid);
    return AppFormPage(
      title: _action.title,
      action: AppFormAction.text(
        key: const ValueKey('entry-action-submit'),
        label: _action.label,
        busyLabel: '正在${_action.label}停留點',
        onPressed: ready ? () => _submit(days, entry, target) : null,
      ),
      hasChanges:
          !_finished && (_targetDayId != null || _slot != _TimeSlot.original),
      busy: _submitting,
      error: _error,
      body: daysAsync.hasValue
          ? null
          : SafeArea(
              child: daysAsync.hasError
                  ? Center(child: _loadError())
                  : const AppListLoadingSkeleton(
                      key: ValueKey('entry-action-loading'),
                      itemCount: 3,
                    ),
            ),
      children: daysAsync.hasValue
          ? [
              if (daysAsync.hasError) _loadError(),
              if (days.isEmpty && !daysAsync.hasError)
                _message('此行程尚無天數')
              else if (entry == null && !daysAsync.hasError)
                _message('這個停留點已被刪除')
              else if (entry != null)
                ..._fields(days, entry),
            ]
          : const [],
    );
  }

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.all(TpSpacing.s6),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );

  Widget _loadError() => Padding(
    padding: const EdgeInsets.all(TpSpacing.s4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: const Text('無法載入日期，請稍後再試', textAlign: TextAlign.center),
        ),
        TextButton(
          onPressed: () =>
              ref.read(tripDaysRetryProvider(widget.tripId)).retry(),
          child: const Text('重試'),
        ),
      ],
    ),
  );

  List<Widget> _fields(List<TripDay> days, TimelineEntry entry) {
    final segments =
        ref.watch(tripSegmentsProvider(widget.tripId)).value ??
        const <TripSegment>[];
    return [
      TpSegmentedControl<EntryRouteAction>(
        value: _action,
        options: {
          for (final action in EntryRouteAction.values) action: action.label,
        },
        onChanged: _submitting ? null : (value) => _switchTo(value, days),
      ),
      const SizedBox(height: TpSpacing.s4),
      TpFormSection(
        title: '${entry.master?.name ?? entry.title}要${_action.label}到',
        footer: _action == EntryRouteAction.move && days.length == 1
            ? '目前行程只有一天，不能移動到其他天。'
            : null,
        children: [for (final day in days) _dayRow(day, segments)],
      ),
      TpFormSection(
        title: '時段',
        error: _customComplete && !_customValid && _slot == _TimeSlot.custom
            ? '結束時間要晚於開始時間。'
            : null,
        noteKey: const ValueKey('entry-action-time-error'),
        children: [
          for (final slot in _TimeSlot.values)
            TpFormChoiceRow(
              key: ValueKey('entry-action-slot-${slot.name}'),
              label: slot.label,
              selected: _slot == slot,
              onSelected: _submitting ? null : () => _pickSlot(slot, entry),
            ),
          if (_slot == _TimeSlot.custom) ...[
            _timeField(true),
            _timeField(false),
          ],
        ],
      ),
    ];
  }

  Widget _dayRow(TripDay day, List<TripSegment> segments) {
    final source = _isSource(day);
    final distance = dayTotalDistanceM(day, segments);
    final date = formatMonthDayWeekday(day.date);
    return TpFormChoiceRow(
      key: ValueKey('entry-action-day-${day.id}'),
      lead: date == null ? null : dayLabel(day.dayNum),
      label: date ?? dayLabel(day.dayNum),
      subtitle: day.timeline.isEmpty
          ? '還沒有停留點'
          : [
              '${day.timeline.length} 個停留點',
              if (distance > 0) '${(distance / 1000).round()} km',
            ].join(' · '),
      value: source ? '目前這天' : null,
      selected: _targetDayId == day.id && _selectable(day),
      onSelected: _submitting || !_selectable(day)
          ? null
          : () => setState(() {
              _targetDayId = day.id;
              _error = null;
            }),
    );
  }

  Widget _timeField(bool isStart) {
    final name = isStart ? 'start' : 'end';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s1,
      ),
      child: TpCompactTimeField(
        buttonKey: ValueKey('entry-action-$name'),
        label: isStart ? '開始' : '結束',
        value: isStart ? _customStart : _customEnd,
        group: _timeFields,
        enabled: !_submitting,
        onChanged: (picked) => setState(() {
          if (isStart) {
            _customStart = picked;
          } else {
            _customEnd = picked;
          }
          _error = null;
        }),
      ),
    );
  }

  void _switchTo(EntryRouteAction action, List<TripDay> days) => setState(() {
    _action = action;
    _error = null;
    if (_target(days) == null) _targetDayId = null;
  });

  void _pickSlot(_TimeSlot slot, TimelineEntry entry) => setState(() {
    if (slot == _TimeSlot.custom) {
      _customStart ??= _parse(entry.startTime);
      _customEnd ??= _parse(entry.endTime);
    }
    _slot = slot;
    _error = null;
  });

  static TimeOfDay? _parse(String? hm) {
    final minutes = parseClockMinutes(hm);
    return minutes == null
        ? null
        : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  }

  Future<void> _submit(
    List<TripDay> days,
    TimelineEntry entry,
    TripDay target,
  ) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final action = _action;
    final time = _time;
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    final EntryRelocation result;
    try {
      result = await mutations.relocate(
        copy: action == EntryRouteAction.copy,
        days: days,
        entry: entry,
        target: target,
        time: time == null
            ? null
            : (start: _hm(time.start), end: _hm(time.end)),
      );
    } on Exception {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '${action.label}失敗，請稍後再試';
      });
      return;
    }
    if (!mounted) return;
    final day = dayLabel(target.dayNum);
    showAppNotice(
      context,
      result == EntryRelocation.done
          ? '已${action.label}到 $day'
          : '已複製到 $day，順序沒有更新，請自行調整',
    );
    setState(() {
      _submitting = false;
      _finished = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }
}
