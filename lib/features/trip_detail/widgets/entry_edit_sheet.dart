import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_feedback.dart';
import '../../../app/app_form_page.dart';
import '../../../app/irreversible_action.dart';
import '../../../models/day.dart';
import '../../../models/display_format.dart';
import '../../../models/entry.dart';
import '../../../models/field_merge.dart';
import '../../../models/poi_type.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../../ui/tp_button.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_inline_banner.dart';
import '../entry_mutations.dart';
import '../entry_poi_screen.dart';
import '../trip_providers.dart';
import 'entry_duration.dart';
import 'entry_field_merge.dart';
import 'keep_my_version_confirm.dart';

const _descriptionMaxLength = 2000;

/// 要編輯的停留點。
class EntryEditExisting {
  const EntryEditExisting(this.entry);
  final TimelineEntry entry;
}

/// 時間區間有效性：start/end 皆設時 end 須晚於 start;任一未設視為有效（時間選填）。
bool entryTimeRangeValid(TimeOfDay? start, TimeOfDay? end) {
  if (start == null || end == null) return true;
  return end.hour * 60 + end.minute > start.hour * 60 + start.minute;
}

Future<void> showEntryEditSheet(
  BuildContext context, {
  required String tripId,
  required EntryEditExisting args,
}) => showAppTaskSheet<void>(
  context,
  builder: (_) => EntryEditSheet(tripId: tripId, args: args),
);

class EntryEditSheet extends ConsumerStatefulWidget {
  const EntryEditSheet({super.key, required this.tripId, required this.args});

  final String tripId;
  final EntryEditExisting args;

  @override
  ConsumerState<EntryEditSheet> createState() => _EntryEditSheetState();
}

class _EntryEditSheetState extends ConsumerState<EntryEditSheet> {
  static const _saveFailed = '停留點沒有存到，輸入的內容還在。可以再試一次。';
  static const _deletedMessage = '此停留點已被刪除，無法再儲存；你的修改仍保留。';

  late final TextEditingController _desc;
  TimeOfDay? _start;
  TimeOfDay? _end;

  /// 起訖兩顆共用一個群組：展開其中一顆，另一顆自動收起。
  final _timeFieldGroup = TpTimeFieldGroup();

  /// 上次接受的伺服器版本的三個可編輯欄位;三方合併的 base。
  EntryFields _base = const {};

  /// 與協作者真衝突的欄位;非空就要先問「保留你的版本？」。
  Set<String> _conflicts = const {};
  bool _submitting = false;
  bool _dirty = false;
  bool _finished = false;
  bool _saved = false;
  String? _saveError;
  bool _syncingFromModel = false;
  bool _waitingForFresh = false;
  int? _staleVersion;
  TimelineEntry? _acceptedEntry;

  /// 由 entryEditSourceProvider 在 build 時寫入;404 = 已被刪除。
  bool _deleted = false;

  TimelineEntry get _existingEntry => _acceptedEntry ?? widget.args.entry;

  @override
  void initState() {
    super.initState();
    final entry = widget.args.entry;
    _acceptedEntry = entry;
    _desc = TextEditingController(text: entry.description ?? '');
    _start = _parseHm(entry.startTime);
    _end = _parseHm(entry.endTime);
    _base = entryFieldsOf(entry);
    _desc.addListener(_onDescriptionChanged);
  }

  /// provider 給了比已接受版本更新的停留點 → 合併進表單。
  void _acceptFresh(TimelineEntry entry) {
    if (_saved) return;
    final accepted = _acceptedEntry;
    if (accepted != null && !_entryChanged(accepted, entry)) return;
    _acceptedEntry = entry;
    // build 期間不能改 controller / setState,排到 frame 結束。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mergeExistingEntry(entry);
    });
  }

  static bool _entryChanged(TimelineEntry previous, TimelineEntry next) {
    return previous.id != next.id ||
        previous.version != next.version ||
        previous.title != next.title ||
        previous.description != next.description ||
        previous.startTime != next.startTime ||
        previous.endTime != next.endTime;
  }

  bool get _hasRemoteConflict => _conflicts.isNotEmpty;

  String _conflictFieldLabels() =>
      const {'description': '說明', 'startTime': '開始時間', 'endTime': '結束時間'}
          .entries
          .where((e) => _conflicts.contains(e.key))
          .map((e) => e.value)
          .join('、');

  /// 表單目前的三個可編輯欄位(與 [entryFieldsOf] 同一套正規化)。
  EntryFields get _oursFromForm => {
    'description': _desc.text,
    'startTime': _fmt(_start),
    'endTime': _fmt(_end),
  };

  void _mergeExistingEntry(TimelineEntry entry) {
    final theirs = entryFieldsOf(entry);
    final merged = mergeEntryFields(
      base: _base,
      ours: _oursFromForm,
      theirs: theirs,
      previousConflicts: _conflicts,
    );
    _conflicts = merged.conflicts;

    _syncingFromModel = true;
    if (merged.adopt.contains('description')) {
      final description = theirs['description'] as String;
      _desc.value = TextEditingValue(
        text: description,
        selection: TextSelection.collapsed(offset: description.length),
      );
    }
    if (merged.adopt.contains('startTime')) {
      _start = _parseHm(theirs['startTime'] as String?);
    }
    if (merged.adopt.contains('endTime')) {
      _end = _parseHm(theirs['endTime'] as String?);
    }
    _syncingFromModel = false;
    _base = theirs;
    _dirty = dirtyFields(_base, _oursFromForm).isNotEmpty;
    final staleVersion = _staleVersion;
    final freshAfterConflict =
        _waitingForFresh &&
        staleVersion != null &&
        entry.version > staleVersion;
    if (freshAfterConflict) {
      _waitingForFresh = false;
      _staleVersion = null;
    }
    // 這裡永遠在 frame 之外被呼叫(_acceptFresh 排到 post-frame),可以直接 setState;
    // 再排一層 post-frame 的話,沒有新 frame 它就永遠不會跑。
    if (!mounted) return;
    setState(() {});
    if (freshAfterConflict) {
      if (_hasRemoteConflict) {
        showAppError(context, '協作者也更新了這筆資料。你的修改已保留；再次儲存前請確認是否覆蓋對方版本。');
      } else {
        showAppNotice(context, '已載入最新資料；你的修改已保留。');
      }
    }
  }

  void _onDescriptionChanged() {
    if (_syncingFromModel) return;
    _fieldChanged('description');
  }

  /// 使用者把某欄改回 base 的值 → 該欄的衝突解除。
  void _fieldChanged(String field) {
    final ours = _oursFromForm;
    if (ours[field] == _base[field] && _conflicts.contains(field)) {
      _conflicts = {..._conflicts}..remove(field);
    }
    _updateEditDirty();
  }

  void _markTimeChanged(bool isStart) {
    _fieldChanged(isStart ? 'startTime' : 'endTime');
  }

  void _updateEditDirty() {
    _dirty = dirtyFields(_base, _oursFromForm).isNotEmpty;
    setState(() {});
  }

  @override
  void dispose() {
    _desc.dispose();
    _timeFieldGroup.dispose();
    super.dispose();
  }

  static TimeOfDay? _parseHm(String? hm) {
    if (hm == null) return null;
    final parts = hm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  static String? _fmt(TimeOfDay? t) =>
      t == null ? null : formatClock(t.hour, t.minute);

  bool get _canSubmit =>
      !_submitting &&
      !_waitingForFresh &&
      !_deleted &&
      entryTimeRangeValid(_start, _end);

  void _pick(bool isStart, TimeOfDay picked) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (isStart) {
      _start = picked;
    } else {
      _end = picked;
    }
    _markTimeChanged(isStart);
  }

  void _retryAfterStale() {
    if (!mounted) return;
    // 重試只重新觸發載入；在 _mergeExistingEntry 真正觀察到更高 version 前，
    // 維持 submit 鎖定，避免用同一個已知 stale version 再送出必然 409 的請求。
    _invalidateEntryCaches();
  }

  void _invalidateEntryCaches() {
    ref.read(entryMutationsProvider(widget.tripId).notifier).refreshAfter({
      TripChange.days,
      TripChange.entry,
    }, entryId: _existingEntry.id);
  }

  Future<void> _submit(int? dayNum) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_dirty || await _save(dayNum)) await _close();
  }

  Future<void> _close() async {
    setState(() => _finished = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  Future<bool> _save(int? dayNum) async {
    if (_hasRemoteConflict) {
      final overwrite = await confirmKeepMyVersion(
        context,
        what: _conflictFieldLabels(),
      );
      if (!mounted || !overwrite) return false;
      _conflicts = const {};
    }
    final description = _desc.text.trim().isEmpty ? null : _desc.text.trim();
    int? submittedVersion;
    setState(() {
      _submitting = true;
      _saveError = null;
    });
    final repo = ref.read(tripRepositoryProvider);
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    try {
      final entry = _existingEntry;
      submittedVersion = entry.version;
      await repo.updateEntry(
        tripId: widget.tripId,
        entryId: entry.id,
        expectedVersion: entry.version,
        description: description,
        startTime: _fmt(_start),
        endTime: _fmt(_end),
        seen: entry,
      );
      _saved = true;
      await mutations.record(
        EntryMutation.updated,
        dayNum: dayNum,
        entryId: entry.id,
      );
      if (!mounted) return false;
      HapticFeedback.lightImpact();
      _dirty = false;
      _base = _oursFromForm;
      _submitting = false;
      showAppNotice(context, '已儲存');
      return true;
    } on ApiError catch (error) {
      if (!mounted) return false;
      if (error.status == 409 && error.code == 'STALE_ENTRY') {
        final currentVersion = _existingEntry.version;
        final freshAlreadyLoaded =
            submittedVersion != null && currentVersion != submittedVersion;
        setState(() {
          _submitting = false;
          _waitingForFresh = !freshAlreadyLoaded;
          _staleVersion = submittedVersion;
        });
        _invalidateEntryCaches();
        showAppError(
          context,
          '此停留點已有新版，正在重新載入；你的修改會先保留。',
          onRetry: _retryAfterStale,
        );
        return false;
      }
      setState(() {
        _submitting = false;
        _saveError = switch (error.status) {
          403 => '停留點沒有存到，輸入的內容還在。你沒有編輯這趟行程的權限。',
          404 => _deletedMessage,
          _ => _saveFailed,
        };
      });
      return false;
    } on Exception {
      if (!mounted) return false;
      setState(() {
        _submitting = false;
        _saveError = _saveFailed;
      });
      return false;
    }
  }

  Future<void> _delete(TripDay? day) {
    final repo = ref.read(tripRepositoryProvider);
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    final entry = _existingEntry;
    return confirmAndRunIrreversibleAction(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '刪除停留點？',
      message: '刪除「${_nameOf(entry)}」後，相關交通時間會重新計算。此動作無法復原。',
      actionLabel: '刪除停留點',
      progressLabel: '正在刪除…',
      successMessage: '已刪除',
      failureMessage: '刪除失敗，原資料已保留',
      progressKey: const ValueKey('delete-progress'),
      action: () async {
        await repo.deleteEntry(tripId: widget.tripId, entryId: entry.id);
        await mutations.record(EntryMutation.deleted, dayNum: day?.dayNum);
        return true;
      },
      onSuccess: () => unawaited(_close()),
    );
  }

  static String _nameOf(TimelineEntry entry) =>
      entry.master?.name ?? entry.title;

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(
      entryEditSourceProvider((
        tripId: widget.tripId,
        entryId: _existingEntry.id,
        seedVersion: _existingEntry.version,
      )),
    );
    _deleted = source.deleted;
    if (source.fresher case final fresh?) _acceptFresh(fresh);
    final entry =
        ref
            .watch(
              entryDetailProvider((
                tripId: widget.tripId,
                entryId: _existingEntry.id,
              )),
            )
            .value ??
        _existingEntry;
    final (day: day, note: dayNote, failed: dayFailed) = ref
        .watch(tripDaysProvider(widget.tripId))
        .when(
          skipLoadingOnReload: true,
          skipError: true,
          data: (days) => (
            day: days
                .where((day) => day.timeline.any((item) => item.id == entry.id))
                .firstOrNull,
            note: null,
            failed: false,
          ),
          loading: () => (day: null, note: '正在載入日期…', failed: false),
          error: (_, _) => (day: null, note: '日期讀取失敗', failed: true),
        );
    final submit = _canSubmit ? () => unawaited(_submit(day?.dayNum)) : null;
    return AppFormPage(
      title: '編輯停留點',
      action: AppFormAction(
        key: const ValueKey('entry-edit-submit'),
        label: '儲存',
        busyLabel: '儲存中',
        onPressed: submit,
      ),
      hasChanges: _dirty && !_finished,
      busy: _submitting,
      error: _saveError,
      onRetry: submit,
      children: [
        ..._notices(source.error),
        TpFormSection(children: [_heading(entry, day, dayNote, dayFailed)]),
        _timeSection(),
        TpFormSection(
          title: '說明',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('entry-edit-desc'),
              controller: _desc,
              label: '說明',
              hint: '想記下的事',
              enabled: !_submitting,
              minLines: 4,
              maxLines: 8,
              maxLength: math.max(
                _descriptionMaxLength,
                (_base['description'] as String).characters.length,
              ),
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
            ),
          ],
        ),
        _placeSection(entry),
        TpFormSection(
          children: [
            TpFormRow(
              key: const ValueKey('entry-edit-delete'),
              label: '刪除停留點',
              role: TpFormRowRole.destructive,
              onTap: _submitting || _deleted
                  ? null
                  : () => unawaited(_delete(day)),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _notices(Object? refreshError) {
    final notices = [
      if (refreshError != null)
        TpInlineBanner(
          key: const ValueKey('entry-edit-refresh-error'),
          message: _deleted ? _deletedMessage : '無法載入最新版本；你的修改仍保留。',
          action: _deleted
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: TpSpacing.s2),
                  child: TpButton(
                    key: const ValueKey('entry-edit-stale-retry'),
                    label: '重試載入',
                    onPressed: _retryAfterStale,
                    icon: CupertinoIcons.refresh,
                    size: TpButtonSize.inline,
                  ),
                ),
        )
      else if (_waitingForFresh)
        TpButton(
          key: const ValueKey('entry-edit-stale-retry'),
          label: '重新載入新版',
          onPressed: _retryAfterStale,
          icon: CupertinoIcons.refresh,
          size: TpButtonSize.wide,
          role: TpButtonRole.secondary,
        ),
      if (_hasRemoteConflict)
        TpInlineBanner(
          key: const ValueKey('entry-edit-conflict-banner'),
          message:
              '協作者也修改了${_conflictFieldLabels()}。你的修改已保留；再次儲存前請確認是否覆蓋對方的版本。',
        ),
    ];
    return [
      for (final notice in notices)
        Padding(
          padding: const EdgeInsets.only(bottom: TpSpacing.s4),
          child: notice,
        ),
    ];
  }

  Widget _heading(
    TimelineEntry entry,
    TripDay? day,
    String? note,
    bool failed,
  ) {
    return TpFormRow(
      label: _nameOf(entry),
      emphasized: true,
      subtitle: day == null
          ? note
          : dayLabel(day.dayNum, title: formatMonthDayWeekday(day.date)),
      trailing: failed
          ? TpButton(
              key: const ValueKey('entry-edit-day-retry'),
              label: '重試',
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
              onPressed: () => unawaited(
                ref.read(tripDaysRetryProvider(widget.tripId)).retry(),
              ),
            )
          : null,
    );
  }

  Widget _timeSection() {
    final valid = entryTimeRangeValid(_start, _end);
    return TpFormSection(
      title: '時間',
      footer: valid ? '停留時間會自動算出。' : null,
      error: valid ? null : '結束時間要晚於開始時間。',
      noteKey: valid ? null : const ValueKey('entry-edit-end-error'),
      children: [
        _timeField(true),
        _timeField(false),
        TpFormRow(
          key: const ValueKey('entry-edit-stay'),
          label: '停留',
          value: formatStayLength(_minutes(_start), _minutes(_end)),
        ),
      ],
    );
  }

  static int? _minutes(TimeOfDay? time) =>
      time == null ? null : time.hour * 60 + time.minute;

  Widget _placeSection(TimelineEntry entry) {
    final master = entry.master;
    final type = master == null
        ? null
        : poiCategoryLabel(master.category) ?? kPoiTypeLabels[master.type];
    final details = [
      ?type,
      if (master?.rating case final rating?) '★ $rating',
    ].join(' · ');
    return TpFormSection(
      title: '地點',
      children: [
        TpFormRow(
          label: master == null ? '還沒有選地點' : master.name ?? '未命名地點',
          emphasized: true,
          subtitle: details.isEmpty ? null : details,
        ),
        TpFormRow(
          key: const ValueKey('entry-edit-manage-pois'),
          label: '管理地點',
          value: entry.alternates.isEmpty
              ? null
              : '備選 ${entry.alternates.length}',
          onTap: _submitting
              ? null
              : () => pushAppFormStep<void>(
                  context,
                  (_) =>
                      EntryPoiScreen(tripId: widget.tripId, entryId: entry.id),
                ),
        ),
      ],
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
        key: ValueKey('entry-edit-$name-group'),
        buttonKey: ValueKey('entry-edit-$name'),
        clearKey: ValueKey('entry-edit-$name-clear'),
        label: isStart ? '開始' : '結束',
        value: isStart ? _start : _end,
        group: _timeFieldGroup,
        enabled: !_submitting,
        onChanged: (picked) => _pick(isStart, picked),
        onCleared: () {
          if (isStart) {
            _start = null;
          } else {
            _end = null;
          }
          _markTimeChanged(isStart);
        },
      ),
    );
  }
}
