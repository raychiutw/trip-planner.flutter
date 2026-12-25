/// 時間軸上就地編輯停留點：起訖時間與正選景點的備註。
///
/// 同一時間只開一個編輯器，關閉就是儲存；存不了時編輯器與輸入都留著。
library;

import 'dart:async';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/api_client.dart' show isOfflineError;
import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../api/trip_repository.dart';
import '../../../app/app_feedback.dart';
import '../../../models/entry.dart';
import '../../../models/field_merge.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../entry_mutations.dart';
import '../unsaved_inline_edits.dart';
import 'entry_edit_sheet.dart' show entryTimeRangeValid;
import 'entry_field_merge.dart';
import 'keep_my_version_confirm.dart';

export '../unsaved_inline_edits.dart' show InlineEditField;

/// 目前開著的就地編輯器。離開畫面、排序或開啟其他工作前先呼叫 [close]。
class InlineEditController extends ChangeNotifier {
  ({int entryId, InlineEditField field})? _target;
  _InlineEditorState? _editor;
  var _hasChanges = false;
  var _disposed = false;

  bool get isActive => _target != null;
  int? get entryId => _target?.entryId;

  /// 有還沒存的輸入。
  bool get hasChanges => _hasChanges;

  bool isEditing(int entryId, InlineEditField field) =>
      _target == (entryId: entryId, field: field);

  /// 先存好並關閉目前的編輯器再開啟；存不了就維持原狀。
  Future<void> open(int entryId, InlineEditField field) async {
    if (isEditing(entryId, field) || !await close() || _disposed) return;
    _target = (entryId: entryId, field: field);
    notifyListeners();
  }

  /// 儲存並關閉。回 false 代表還有存不了的內容，編輯器維持開著。
  Future<bool> close() async {
    if (_target == null) return true;
    final editor = _editor;
    if (editor != null && !await editor.save()) return false;
    if (identical(editor, _editor)) _finish();
    return true;
  }

  /// 停留點已不存在：移除編輯器時不再存。
  void abandon() => _editor?._settled = true;

  /// 放棄輸入並關閉。
  void discard() {
    abandon();
    _finish();
  }

  void _finish() {
    if (_disposed) return;
    _target = null;
    _editor = null;
    _hasChanges = false;
    notifyListeners();
  }

  void _setHasChanges(bool value) {
    if (_disposed || _hasChanges == value) return;
    _hasChanges = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 兩種編輯器共用的儲存、錯誤、衝突與離開時的處理。
abstract class _InlineEditorState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  late final TripRepository repository = ref.read(tripRepositoryProvider);
  late final EntryMutations mutations = ref.read(
    entryMutationsProvider(tripId).notifier,
  );
  late final UnsavedInlineEdits unsavedEdits = ref.read(
    unsavedInlineEditsProvider.notifier,
  );
  late BuildContext _rootContext;
  GoRouter? _router;
  String? _owner;
  Future<bool>? _saving;
  Object? _failure;
  String? _error;

  /// 已存好或已放棄：移除時不必再存。
  var _settled = false;

  /// 最後一次輸入的先後。
  var _order = 0;
  static var _lastOrder = 0;

  InlineEditController get controller;
  String get tripId;
  bool get isDirty;
  bool get canSave;

  /// 協作者也改了的欄位名稱；沒有衝突時為 null。
  String? get conflict;

  /// 使用者同意以自己的版本覆蓋。
  void acceptConflict();

  InlineEditField get field;
  TimelineEntry get entry;

  /// 輸入本身有問題、不能送出的原因。
  String? get blockedReason;

  /// 目前的輸入，離開畫面後留著用。
  UnsavedInlineEdit capture();

  /// 套回上次沒存成的輸入。
  void restore(UnsavedInlineEdit edit);

  /// 送出；成功後以送出的內容為新的原值，交給時間軸並排定重新讀取。
  Future<void> send();

  @override
  void initState() {
    super.initState();
    repository;
    mutations;
    _owner = unsavedEdits.owner;
    controller._editor = this;
    final key = _unsavedKey;
    final unsaved = ref.read(unsavedInlineEditsProvider)[key];
    if (unsaved == null) return;
    _error = unsaved.error;
    _order = unsaved.order;
    restore(unsaved);
    if (!isDirty) _error = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller._setHasChanges(isDirty);
      unsavedEdits.remove(key);
    });
  }

  UnsavedInlineEditKey get _unsavedKey =>
      (tripId: tripId, entryId: entry.id, field: field);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rootContext = Navigator.of(context, rootNavigator: true).context;
    _router = GoRouter.maybeOf(context);
  }

  @override
  void dispose() {
    if (identical(controller._editor, this)) controller._editor = null;
    if (!_settled && isDirty) unawaited(_saveAfterLeaving());
    super.dispose();
  }

  Future<void> _saveAfterLeaving() async {
    final key = _unsavedKey;
    final name = entry.master?.name ?? entry.title;
    final context = _rootContext;
    final router = _router;
    var blocked = _blocked;
    if (_saving case final saving?) {
      if (await saving) return;
      blocked = _blocked;
    } else if (blocked != null) {
      _failure = null;
      await Future<void>.value();
    } else {
      _failure = null;
      try {
        await send();
        return;
      } on Object catch (error) {
        _failure = error;
      }
    }
    if (!unsavedEdits.ownedBy(_owner)) return;
    final edit = capture();
    final failure = _failure;
    final gone = _isGone(failure);
    final canReturn = !gone && !(failure is ApiError && failure.status == 403);
    final reason = switch (failure) {
      null => blocked ?? '請再儲存一次',
      _ when gone => '此停留點已被刪除',
      final Exception error => reasonOf(error),
      _ => _retryReason,
    };
    final kept = canReturn ? '，輸入的內容還在' : '';
    VoidCallback? dismiss;
    if (context.mounted) {
      dismiss = showAppError(
        context,
        '「$name」的$_what沒有存到$kept。$reason',
        retryLabel: '回去處理',
        onRetry: canReturn && router != null
            ? () => router.go(
                '/trips/${Uri.encodeComponent(key.tripId)}'
                '?entry=${key.entryId}',
              )
            : null,
      );
    }
    if (!canReturn) return;
    unsavedEdits.keep(
      key,
      UnsavedInlineEdit(
        base: edit.base,
        ours: edit.ours,
        version: edit.version,
        poiId: edit.poiId,
        stale: edit.stale || _isStale(failure),
        error: switch (failure) {
          null => null,
          final Exception error => describe(error),
          _ => _keptMessage(reason),
        },
        order: _order,
        dismissNotice: dismiss,
      ),
      owner: _owner,
    );
  }

  String? get _blocked => conflict == null ? blockedReason : '協作者也修改了$conflict';

  /// [error] 確定代表停留點已不存在。
  bool _isGone(Object? error) => error is ApiError && error.status == 404;

  void _reload() => mutations.refreshAfter({
    TripChange.days,
    TripChange.entry,
  }, entryId: entry.id);

  static bool _isStale(Object? error) =>
      error is ApiError && error.status == 409 && error.code == 'STALE_ENTRY';

  void changed(VoidCallback change) {
    _settled = false;
    _order = ++_lastOrder;
    setState(change);
    controller._setHasChanges(isDirty);
  }

  Future<bool> save() => _saving ??= _save().whenComplete(() => _saving = null);

  Future<bool> _save() async {
    while (isDirty) {
      if (_settled && !mounted) return true;
      _failure = null;
      if (!canSave) return false;
      if (conflict case final what?) {
        if (!mounted) return false;
        final overwrite = await confirmKeepMyVersion(context, what: what);
        if (!mounted || !overwrite) return false;
        acceptConflict();
      }
      if (mounted) setState(() => _error = null);
      try {
        await send();
      } on Exception catch (error) {
        _failure = error;
        if (mounted) setState(() => _error = describe(error));
        return false;
      }
      if (isDirty) continue;
      _settled = true;
      unawaited(HapticFeedback.lightImpact());
    }
    return true;
  }

  String describe(Exception error) => switch (error) {
    _ when _isGone(error) => '此停留點已被刪除，無法再儲存；你的修改仍保留。',
    _ => _keptMessage(reasonOf(error)),
  };

  String reasonOf(Exception error) => switch (error) {
    ApiError(status: 403) => '你沒有編輯這趟行程的權限。',
    DioException() when isOfflineError(error) => '目前無法連線，請檢查網路後再試。',
    _ => _retryReason,
  };

  static const _retryReason = '可以再試一次。';

  String get _what => field == InlineEditField.time ? '時間' : '備註';

  String _keptMessage(String reason) => '$_what沒有存到，輸入的內容還在。$reason';

  /// 錯誤或衝突說明，加上「完成」。存不了時另有「放棄修改」。
  Widget buildFooter(BuildContext context, {String? notice}) {
    final theme = Theme.of(context);
    final failed = _error != null;
    final conflictMessage = conflict == null
        ? null
        : '協作者也修改了$conflict。你的修改已保留；再次儲存前請確認是否覆蓋對方的版本。';
    final message = _error ?? conflictMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message ?? notice case final text?)
          Padding(
            padding: const EdgeInsets.only(bottom: TpSpacing.s1),
            child: Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: message == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                ),
              ),
            ),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: TpSpacing.s2,
          children: [
            if (message != null)
              TpButton(
                key: const ValueKey('inline-edit-discard'),
                label: '放棄修改',
                onPressed: _saving == null ? controller.discard : null,
                size: TpButtonSize.inline,
                role: TpButtonRole.destructive,
              ),
            TpButton(
              key: const ValueKey('inline-edit-done'),
              label: failed ? '重試' : '完成',
              busy: _saving != null,
              onPressed: canSave || !isDirty
                  ? () => unawaited(controller.close())
                  : null,
              size: TpButtonSize.inline,
            ),
          ],
        ),
      ],
    );
  }
}

/// 停留點的起訖時間；欄位在卡片裡展開滾輪。
class EntryTimeEditor extends ConsumerStatefulWidget {
  const EntryTimeEditor({
    super.key,
    required this.tripId,
    required this.dayNum,
    required this.entry,
    required this.controller,
    required this.onSaved,
  });

  final String tripId;
  final int dayNum;
  final TimelineEntry entry;
  final InlineEditController controller;
  final ValueChanged<TimelineEntry> onSaved;

  @override
  ConsumerState<EntryTimeEditor> createState() => _EntryTimeEditorState();
}

class _EntryTimeEditorState extends _InlineEditorState<EntryTimeEditor> {
  final _group = TpTimeFieldGroup();
  late TimelineEntry _entry = widget.entry;
  late EntryFields _base = _fieldsOf(widget.entry);
  late TimeOfDay? _start = _parse(_base['startTime'] as String?);
  late TimeOfDay? _end = _parse(_base['endTime'] as String?);
  Set<String> _conflicts = const {};
  int? _staleVersion;
  String? _notice;

  static const _staleMessage = '協作者更新了此停留點，無法直接儲存；你的修改已保留，正在載入新版。';
  static const _invalidRange = '結束時間需晚於開始時間';
  static const _labels = {'startTime': '開始時間', 'endTime': '結束時間'};

  @override
  InlineEditController get controller => widget.controller;
  @override
  String get tripId => widget.tripId;

  @override
  InlineEditField get field => InlineEditField.time;
  @override
  TimelineEntry get entry => _entry;
  @override
  String? get blockedReason => _staleVersion != null
      ? _staleMessage
      : entryTimeRangeValid(_start, _end)
      ? null
      : _invalidRange;

  @override
  UnsavedInlineEdit capture() => UnsavedInlineEdit(
    base: _base,
    ours: _ours,
    version: _entry.version,
    stale: _staleVersion != null,
  );

  @override
  void restore(UnsavedInlineEdit edit) {
    _base = edit.base;
    _start = _parse(edit.ours['startTime'] as String?);
    _end = _parse(edit.ours['endTime'] as String?);
    if (edit.stale) _staleVersion = edit.version;
    if (widget.entry.version >= edit.version) {
      _merge(widget.entry);
    } else {
      _entry = widget.entry.withTimes(
        startTime: widget.entry.startTime,
        endTime: widget.entry.endTime,
        version: edit.version,
      );
    }
  }

  EntryFields get _ours => {
    ..._base,
    'startTime': _format(_start),
    'endTime': _format(_end),
  };

  @override
  bool get isDirty => dirtyFields(_base, _ours).isNotEmpty;
  @override
  bool get canSave =>
      _staleVersion == null && entryTimeRangeValid(_start, _end);

  @override
  String? get conflict => _conflicts.isEmpty
      ? null
      : _labels.entries
            .where((label) => _conflicts.contains(label.key))
            .map((label) => label.value)
            .join('、');

  @override
  void acceptConflict() => setState(() => _conflicts = const {});

  @override
  void didUpdateWidget(covariant EntryTimeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry.version < _entry.version ||
        identical(widget.entry, _entry)) {
      return;
    }
    _merge(widget.entry);
  }

  void _merge(TimelineEntry entry) {
    final theirs = _fieldsOf(entry);
    final merged = mergeEntryFields(
      base: _base,
      ours: _ours,
      theirs: theirs,
      previousConflicts: _conflicts,
    );
    _conflicts = merged.conflicts;
    if (merged.adopt.contains('startTime')) {
      _start = _parse(theirs['startTime'] as String?);
    }
    if (merged.adopt.contains('endTime')) {
      _end = _parse(theirs['endTime'] as String?);
    }
    _entry = entry;
    _base = theirs;
    final stale = _staleVersion;
    if (stale != null && entry.version > stale) {
      _staleVersion = null;
      _error = null;
      _notice = '已載入最新資料；你的修改已保留，請再儲存一次。';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller._setHasChanges(isDirty);
    });
  }

  @override
  Future<void> send() async {
    final entry = _entry;
    final start = _format(_start);
    final end = _format(_end);
    final onSaved = widget.onSaved;
    final dayNum = widget.dayNum;
    final int? version;
    try {
      version = await repository.updateEntry(
        tripId: tripId,
        entryId: entry.id,
        expectedVersion: entry.version,
        description: entry.description,
        startTime: start,
        endTime: end,
        seen: entry,
      );
    } on ApiError catch (error) {
      if (_InlineEditorState._isStale(error)) {
        if (mounted && _entry.version == entry.version) {
          _staleVersion = entry.version;
        }
        _reload();
      }
      rethrow;
    }
    final saved = entry.withTimes(
      startTime: start,
      endTime: end,
      version: version,
    );
    if (identical(_entry, entry)) {
      _entry = saved;
      _base = _fieldsOf(saved);
      _conflicts = const {};
    }
    onSaved(saved);
    unawaited(
      mutations.record(
        EntryMutation.updated,
        dayNum: dayNum,
        entryId: entry.id,
      ),
    );
  }

  @override
  String describe(Exception error) => _InlineEditorState._isStale(error)
      ? _staleMessage
      : super.describe(error);

  @override
  String reasonOf(Exception error) => _InlineEditorState._isStale(error)
      ? '協作者更新了此停留點。'
      : super.reasonOf(error);

  void _set(bool isStart, TimeOfDay? value) => changed(() {
    if (isStart) {
      _start = value;
    } else {
      _end = value;
    }
    _error = null;
    _notice = null;
    final field = isStart ? 'startTime' : 'endTime';
    if (_ours[field] == _base[field]) {
      _conflicts = {..._conflicts}..remove(field);
    }
  });

  @override
  void dispose() {
    super.dispose();
    _group.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = entryTimeRangeValid(_start, _end);
    return Column(
      key: ValueKey('entry-time-editor-${widget.entry.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(true),
        _field(false, errorText: valid ? null : _invalidRange),
        const SizedBox(height: TpSpacing.s2),
        if (_staleVersion != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TpButton(
              key: const ValueKey('inline-edit-reload'),
              label: '重新載入新版',
              onPressed: _reload,
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
            ),
          ),
        buildFooter(context, notice: _notice),
      ],
    );
  }

  Widget _field(bool isStart, {String? errorText}) {
    final name = isStart ? 'start' : 'end';
    return TpCompactTimeField(
      buttonKey: ValueKey('entry-time-$name'),
      clearKey: ValueKey('entry-time-$name-clear'),
      label: isStart ? '開始' : '結束',
      value: isStart ? _start : _end,
      fallbackValue: _start ?? const TimeOfDay(hour: 9, minute: 0),
      group: _group,
      enabled: _saving == null,
      errorText: errorText,
      onChanged: (value) => _set(isStart, value),
      onCleared: () => _set(isStart, null),
    );
  }

  /// 舊資料只有 `time` 時，畫面上的開始時間就是它。
  static EntryFields _fieldsOf(TimelineEntry entry) => {
    ...entryFieldsOf(entry),
    'startTime': normalizeHm(entry.startTime ?? entry.time),
  };

  static TimeOfDay? _parse(String? hm) {
    if (hm == null) return null;
    final [hour, minute] = hm.split(':');
    return TimeOfDay(hour: int.parse(hour), minute: int.parse(minute));
  }

  static String? _format(TimeOfDay? time) =>
      time == null ? null : normalizeHm('${time.hour}:${time.minute}');
}

/// 正選景點的備註；收起鍵盤或按完成就儲存。
class EntryNoteEditor extends ConsumerStatefulWidget {
  const EntryNoteEditor({
    super.key,
    required this.tripId,
    required this.entry,
    required this.poi,
    required this.controller,
    required this.onSaved,
  });

  final String tripId;
  final TimelineEntry entry;
  final EntryPoiInfo poi;
  final InlineEditController controller;
  final ValueChanged<TimelineEntry> onSaved;

  @override
  ConsumerState<EntryNoteEditor> createState() => _EntryNoteEditorState();
}

class _EntryNoteEditorState extends _InlineEditorState<EntryNoteEditor> {
  late String _base = widget.poi.note?.trim() ?? '';
  late final _text = TextEditingController(text: _base);
  final _focus = FocusNode();
  var _conflicted = false;

  static const _placeChanged = '這個停留點已換成其他地點，你寫的備註還在；再次儲存會存到現在的地點。';

  /// 換了地點也會回 404，停留點不一定已刪除。
  @override
  bool _isGone(Object? error) => false;

  @override
  String reasonOf(Exception error) => switch (error) {
    ApiError(status: 404) => '找不到原本的地點，停留點可能已變更。',
    _ => super.reasonOf(error),
  };

  @override
  InlineEditController get controller => widget.controller;
  @override
  String get tripId => widget.tripId;
  @override
  bool get isDirty => _text.text.trim() != _base;
  @override
  bool get canSave => true;
  @override
  InlineEditField get field => InlineEditField.note;
  @override
  TimelineEntry get entry => widget.entry;
  @override
  String? get blockedReason => null;

  @override
  UnsavedInlineEdit capture() => UnsavedInlineEdit(
    base: {'note': _base},
    ours: {'note': _text.text},
    version: widget.entry.version,
    poiId: widget.poi.poiId,
  );

  @override
  void restore(UnsavedInlineEdit edit) {
    final theirs = _base;
    _text.text = edit.ours['note'] as String;
    if (edit.poiId != widget.poi.poiId) {
      _conflicted = isDirty;
      _error = _placeChanged;
      return;
    }
    _conflicted = theirs != edit.base['note'] && theirs != _text.text.trim();
  }

  @override
  String? get conflict => _conflicted ? '備註' : null;
  @override
  void acceptConflict() => setState(() => _conflicted = false);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (_focus.hasFocus || !mounted || conflict != null || _settled) return;
    unawaited(controller.close());
  }

  @override
  void didUpdateWidget(covariant EntryNoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final theirs = widget.poi.note?.trim() ?? '';
    if (theirs == _base) return;
    if (!isDirty) {
      _text.text = theirs;
    } else {
      _conflicted = theirs != _text.text.trim();
    }
    _base = theirs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller._setHasChanges(isDirty);
    });
  }

  @override
  Future<void> send() async {
    final entry = widget.entry;
    final note = _text.text.trim();
    final onSaved = widget.onSaved;
    try {
      await repository.updateEntryPoi(
        tripId: tripId,
        entryId: entry.id,
        poiId: widget.poi.poiId,
        note: note,
      );
    } on ApiError catch (error) {
      if (error.status == 404) _reload();
      rethrow;
    }
    _base = note;
    _conflicted = false;
    onSaved(entry.withMasterNote(note));
    unawaited(mutations.record(EntryMutation.poiUpdated, entryId: entry.id));
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    super.dispose();
    _focus.dispose();
    _text.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: TpSpacing.s2,
    children: [
      Semantics(
        label: '備註',
        child: TextField(
          key: ValueKey('entry-note-field-${widget.entry.id}'),
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          minLines: 2,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: '加上備註'),
          scrollPadding: const EdgeInsets.only(
            bottom: TpSpacing.s10 + TpSpacing.s6,
          ),
          onChanged: (_) => changed(() {
            _error = null;
            if (!isDirty) _conflicted = false;
          }),
        ),
      ),
      buildFooter(context),
    ],
  );
}
