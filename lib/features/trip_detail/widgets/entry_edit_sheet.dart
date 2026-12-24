import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/api_error.dart';
import '../../../models/field_merge.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_feedback.dart';
import '../../../app/right_pane.dart';
import '../../../models/entry.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../entry_mutations.dart';
import '../entry_poi_screen.dart';
import '../trip_providers.dart';
import 'keep_my_version_confirm.dart';
import 'entry_field_merge.dart';
import '../../../ui/tp_button.dart';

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

/// 以 modal bottom sheet 開啟編輯停留點表單。
Future<void> showEntryEditSheet(
  BuildContext context, {
  required String tripId,
  required EntryEditExisting args,
}) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: '編輯停留點',
      submitLabel: '儲存',
      submitKey: const ValueKey('entry-edit-submit'),
      controller: controller,
      builder: (_) => EntryEditSheet(
        tripId: tripId,
        args: args,
        formController: controller,
      ),
    );
  } finally {
    controller.dispose();
  }
}

/// 停留點編輯表單；可作為 bottom sheet 或 full-page route 內容。
class EntryEditSheet extends ConsumerStatefulWidget {
  const EntryEditSheet({
    super.key,
    required this.tripId,
    required this.args,
    this.onSaved,
    this.formController,
  });

  final String tripId;
  final EntryEditExisting args;
  final VoidCallback? onSaved;
  final AppSheetFormController? formController;

  @override
  ConsumerState<EntryEditSheet> createState() => _EntryEditSheetState();
}

class _EntryEditSheetState extends ConsumerState<EntryEditSheet> {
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
  bool _syncingFromModel = false;
  bool _waitingForFresh = false;
  int? _staleVersion;
  TimelineEntry? _acceptedEntry;

  /// 由 entryEditSourceProvider 在 build 時寫入;404 = 已被刪除。
  bool _deleted = false;
  Object? _loadError;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController?.attach(_submitForSheet);
      _syncFormState();
    });
  }

  /// provider 給了比已接受版本更新的停留點 → 合併進表單。
  void _acceptFresh(TimelineEntry entry) {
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
      const {'description': '行程備註', 'startTime': '開始時間', 'endTime': '結束時間'}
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
    _syncFormState();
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
    _syncFormState();
  }

  void _syncFormState() {
    widget.formController?.update(
      dirty: _dirty,
      canSubmit: _canSubmit,
      submitting: _submitting,
    );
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

  static String? _fmt(TimeOfDay? t) => t == null
      ? null
      : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  bool get _canSubmit =>
      !_submitting &&
      !_waitingForFresh &&
      !_entryDeleted &&
      entryTimeRangeValid(_start, _end);

  bool get _entryDeleted => _deleted;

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

  Future<bool> _submitForSheet() => _save();

  void _invalidateEntryCaches() {
    ref.read(entryMutationsProvider(widget.tripId).notifier).refreshAfter({
      TripChange.days,
      TripChange.entry,
    }, entryId: _existingEntry.id);
  }

  Future<void> _submitLegacy() async {
    final saved = await _save();
    if (!saved || !mounted || widget.onSaved != null) return;
    Navigator.of(context).pop();
  }

  Future<bool> _save() async {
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
    setState(() => _submitting = true);
    _syncFormState();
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
      );
      await mutations.record(EntryMutation.updated, entryId: entry.id);
      if (!mounted) return false;
      HapticFeedback.lightImpact();
      _dirty = false;
      _base = _oursFromForm;
      _submitting = false;
      _syncFormState();
      final onSaved = widget.onSaved;
      if (onSaved != null) {
        onSaved();
      }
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
        _syncFormState();
        _invalidateEntryCaches();
        showAppError(
          context,
          '此停留點已有新版，正在重新載入；你的修改會先保留。',
          onRetry: _retryAfterStale,
        );
        return false;
      }
      setState(() => _submitting = false);
      _syncFormState();
      showAppError(context, '儲存失敗，請稍後再試');
      return false;
    } on Exception {
      if (!mounted) return false;
      setState(() => _submitting = false);
      _syncFormState();
      showAppError(context, '儲存失敗，請稍後再試');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeValid = entryTimeRangeValid(_start, _end);
    final source = ref.watch(
      entryEditSourceProvider((
        tripId: widget.tripId,
        entryId: _existingEntry.id,
        seedVersion: _existingEntry.version,
      )),
    );
    final wasDeleted = _deleted;
    _deleted = source.deleted;
    _loadError = source.error;
    if (wasDeleted != _deleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncFormState();
      });
    }
    if (source.fresher case final fresh?) _acceptFresh(fresh);
    final refreshError = _loadError;
    final entryDeleted = _deleted;
    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(TpSpacing.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.formController == null) ...[
              Text('編輯停留點', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: TpSpacing.s4),
            ],
            const SizedBox(height: TpSpacing.s3),
            if (refreshError != null) ...[
              TpInlineBanner(
                key: const ValueKey('entry-edit-refresh-error'),
                message: entryDeleted
                    ? '此停留點已被刪除，無法再儲存；你的修改仍保留。'
                    : '無法載入最新版本；你的修改仍保留。',
                action: entryDeleted
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: TpSpacing.s2),
                        child: TextButton.icon(
                          key: const ValueKey('entry-edit-stale-retry'),
                          onPressed: _retryAfterStale,
                          icon: const Icon(CupertinoIcons.refresh),
                          label: const Text('重試載入'),
                        ),
                      ),
              ),
              const SizedBox(height: TpSpacing.s3),
            ] else if (_waitingForFresh) ...[
              TpButton(
                key: const ValueKey('entry-edit-stale-retry'),
                label: '重新載入新版',
                onPressed: _retryAfterStale,
                icon: CupertinoIcons.refresh,
                size: TpButtonSize.wide,
                role: TpButtonRole.secondary,
              ),
              const SizedBox(height: TpSpacing.s3),
            ],
            if (_hasRemoteConflict) ...[
              TpInlineBanner(
                key: const ValueKey('entry-edit-conflict-banner'),
                message:
                    '協作者也修改了${_conflictFieldLabels()}。你的修改已保留；再次儲存前請確認是否覆蓋對方的版本。',
              ),
              const SizedBox(height: TpSpacing.s3),
            ],
            // compact picker 就地展開會把下方內容往下推，兩顆必須各佔一列；
            // 並排會讓展開的輪盤壓縮到讀不出數字。
            _timeField(true),
            const SizedBox(height: TpSpacing.s2),
            _timeField(false, errorText: timeValid ? null : '結束時間需晚於開始時間'),
            const SizedBox(height: TpSpacing.s3),
            TextField(
              key: const ValueKey('entry-edit-desc'),
              controller: _desc,
              enabled: !_submitting,
              // The backend calls this entry-level field `description`.
              // Per-POI notes are edited separately on the location screen.
              decoration: const InputDecoration(labelText: '行程備註（選填）'),
              minLines: 4,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              textCapitalization: TextCapitalization.sentences,
              scrollPadding: const EdgeInsets.only(
                bottom: TpSpacing.s10 + TpSpacing.s6,
              ),
            ),
            const SizedBox(height: TpSpacing.s3),
            TpButton(
              key: const ValueKey('entry-edit-manage-pois'),
              label: '管理地點',
              onPressed: _submitting
                  ? null
                  : () {
                      final entry = _existingEntry;
                      if (AppRightPane.contentOf(context) != null) {
                        unawaited(
                          AppRightPane.push<void>(
                            context,
                            (_) => EntryPoiScreen(
                              tripId: widget.tripId,
                              entryId: entry.id,
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.of(context).pop();
                      context.push(
                        '/trips/${widget.tripId}/entries/${entry.id}/pois',
                      );
                    },
              icon: CupertinoIcons.location_solid,
              size: TpButtonSize.wide,
              role: TpButtonRole.secondary,
            ),
            if (widget.formController == null) ...[
              const SizedBox(height: TpSpacing.s6),
              TpButton(
                key: const ValueKey('entry-edit-submit'),
                label: _submitting ? '處理中…' : '儲存',
                onPressed: _canSubmit ? _submitLegacy : null,
                size: TpButtonSize.wide,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _timeField(bool isStart, {String? errorText}) {
    final t = isStart ? _start : _end;
    return TpCompactTimeField(
      key: ValueKey(
        isStart ? 'entry-edit-start-group' : 'entry-edit-end-group',
      ),
      buttonKey: ValueKey(isStart ? 'entry-edit-start' : 'entry-edit-end'),
      clearKey: ValueKey(
        isStart ? 'entry-edit-start-clear' : 'entry-edit-end-clear',
      ),
      errorKey: const ValueKey('entry-edit-end-error'),
      label: isStart ? '開始' : '結束',
      value: t,
      group: _timeFieldGroup,
      enabled: !_submitting,
      errorText: errorText,
      onChanged: (picked) => _pick(isStart, picked),
      onCleared: () {
        if (isStart) {
          _start = null;
        } else {
          _end = null;
        }
        _markTimeChanged(isStart);
      },
    );
  }
}
