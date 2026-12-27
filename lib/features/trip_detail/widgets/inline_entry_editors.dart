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
import '../../../app/adaptive.dart';
import '../../../app/app_feedback.dart';
import '../../../models/entry.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../../trips/current_trip_provider.dart';
import '../entry_mutations.dart';
import '../inline_draft.dart';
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

  /// 目前這個編輯器的 key；卡片的外層換了，輸入仍跟著它。
  GlobalKey get editorKey => _editorKey;
  var _editorKey = GlobalKey();

  /// 有還沒存的輸入。
  bool get hasChanges => _hasChanges;

  /// 編輯途中被改成只能檢視：輸入留在畫面上，但已經不能儲存。
  bool get isReadOnly => !(_editor?.canEdit ?? true);

  /// 目前輸入裡可以複製的文字；沒有就是 null。
  String? get copyableText => _editor?.copyableText;

  bool isEditing(int entryId, InlineEditField field) =>
      _target == (entryId: entryId, field: field);

  /// 先存好並關閉目前的編輯器再開啟；存不了就維持原狀。
  Future<void> open(int entryId, InlineEditField field) async {
    if (isEditing(entryId, field) || !await close() || _disposed) return;
    _target = (entryId: entryId, field: field);
    _editorKey = GlobalKey();
    notifyListeners();
  }

  /// 離線新增的停留點存好、編號從 [from] 換成 [to]：編輯目標跟著換，輸入不動。
  void follow(int from, int to) {
    if (_target case (entryId: final id, :final field) when id == from) {
      _target = (entryId: to, field: field);
    }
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

/// 提示輸入存不進去也回不去；有 [copyable] 時可以複製。[owner] 是輸入的人。
void notifyLostEdit(
  UnsavedInlineEdits unsavedEdits,
  BuildContext context,
  String message, {
  required String? copyable,
  required String? owner,
}) {
  final notice = Object();
  unsavedEdits.notify(notice, () {
    if (!context.mounted) return () {};
    return showAppError(
      context,
      message,
      retryLabel: '複製',
      onRetry: copyable == null || copyable.isEmpty
          ? null
          : () {
              if (!unsavedEdits.ownedBy(owner)) return;
              unsavedEdits.acknowledge(notice);
              unawaited(copyWithNotice(context, copyable));
            },
      onClose: () => unsavedEdits.acknowledge(notice),
    );
  });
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
  late final CurrentTripController _currentTrip = ref.read(
    currentTripIdProvider.notifier,
  );
  late BuildContext _rootContext;
  GoRouter? _router;
  String? _owner;
  Future<bool>? _saving;
  Object? _failure;
  String? _error;

  /// 已存好或已放棄：移除時不必再存。
  var _settled = false;

  late InlineDraft _draft;
  String? _notice;
  static var _lastTurn = 0;

  InlineEditController get controller;
  String get tripId;

  /// 編輯途中被改成只能檢視時為 false：不再存，但輸入留著讓使用者看得到。
  bool get canEdit;
  bool get canSave => blockedReason == null;
  bool get isDirty => _draft.isDirty;

  /// 協作者也改了的欄位名稱；沒有衝突時為 null。
  String? get conflict {
    final conflicts = _draft.conflicts;
    return conflicts.isEmpty
        ? null
        : labels.entries
              .where((label) => conflicts.contains(label.key))
              .map((label) => label.value)
              .join('、');
  }

  InlineEditField get field;
  TimelineEntry get entry;

  /// 這種編輯器的欄位與名稱。
  Map<String, String> get labels;

  /// 畫面目前收到的雲端內容與版本。
  (EntryFields, int?) get cloud;

  /// 備註所屬的地點；時間沒有。
  int? get poiId => null;

  /// 輸入本身有問題、不能送出的原因。
  String? get invalidReason => null;

  /// [_draft] 換了：讓輸入框顯示 [InlineDraft.shown]。
  void showDraft();

  /// 以 [sent] 看過的版本送出，回傳存好後的版本。
  Future<int?> send(InlineDraft sent);

  /// 存好後交給時間軸並排定重新讀取。
  void onSent(InlineDraft sent, int? version);

  static const _staleMessage = '協作者更新了此停留點，無法直接儲存；你的修改已保留，正在載入新版。';

  static const _noPermission = ApiError(
    status: 403,
    code: permissionDenied,
    message: '你沒有編輯這趟行程的權限。',
  );

  String? get blockedReason => !canEdit
      ? '你沒有編輯這趟行程的權限，你的修改無法儲存。'
      : _draft.isStale
      ? _staleMessage
      : invalidReason;

  @override
  void initState() {
    super.initState();
    repository;
    mutations;
    _currentTrip;
    _owner = unsavedEdits.owner;
    controller._editor = this;
    _closeIfNothingToShow();
    final (fields, version) = cloud;
    _draft = unsavedEdits.start(_unsavedKey, fields, version);
    final kept = ref.read(unsavedInlineEditsProvider);
    final key = kept.containsKey(_unsavedKey)
        ? _unsavedKey
        : kept.keys
              .where(
                (key) =>
                    key.tripId == tripId &&
                    _currentId(key.entryId) == entry.id &&
                    key.field == field,
              )
              .firstOrNull;
    if (key == null) return;
    final unsaved = kept[key]!;
    _error = unsaved.error;
    if (key.poiId == poiId || _isOfflineAdd(key, unsaved.placeName)) {
      final current = _draft;
      _draft = unsavedEdits.update(key, unsaved.draft);
      _adopt(current.cloud, current.version);
    } else {
      _moveFrom(key.poiId, unsaved.placeName, unsaved.draft);
    }
    if (!isDirty) _error = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller._setHasChanges(isDirty);
      unsavedEdits.remove(key);
    });
  }

  /// 只能檢視又沒有改過：沒有東西要讓使用者看，直接收掉。
  void _closeIfNothingToShow() {
    if (canEdit) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !canEdit && !isDirty && _saving == null) {
        controller.discard();
      }
    });
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _closeIfNothingToShow();
  }

  int _currentId(int id) => id < 0 ? repository.currentId(id) : id;

  /// [key] 是離線新增時的編號，停留點與地點共用；存好後兩個編號都會換。
  /// 地點名稱仍是 [name] 才算同一個地點，否則交給使用者決定。
  bool _isOfflineAdd(UnsavedInlineEditKey key, String? name) =>
      key.entryId < 0 &&
      key.poiId == key.entryId &&
      key.entryId != entry.id &&
      name?.trim() == entry.master?.name?.trim();

  UnsavedInlineEditKey get _unsavedKey =>
      (tripId: tripId, entryId: entry.id, field: field, poiId: poiId);

  void _adopt(EntryFields fields, int? version) {
    final wasStale = _draft.isStale;
    _draft = unsavedEdits.update(_unsavedKey, _draft).onto(fields, version);
    unsavedEdits.settle(_unsavedKey, _draft);
    if (!wasStale || _draft.isStale) return;
    _error = null;
    _notice = '已載入最新資料；你的修改已保留，請再儲存一次。';
  }

  /// 停留點從 [before]（[name]）換了地點，[draft] 是在那裡的輸入。
  void _moveFrom(int? before, String? name, InlineDraft draft) {
    final (fields, version) = cloud;
    final there = unsavedEdits.start(_unsavedKey, fields, version);
    final from = (poiId: before, name: name);
    _draft = draft.isDirty ? draft.movedTo(poiId, there, from: from) : there;
    _error = null;
    _notice = null;
    _adopt(fields, version);
  }

  /// 收到新的雲端內容。
  void adoptCloud() {
    final (fields, version) = cloud;
    _adopt(fields, version);
    showDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller._setHasChanges(isDirty);
      unsavedEdits.refresh(_unsavedKey);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rootContext = Navigator.of(context, rootNavigator: true).context;
    _router = GoRouter.maybeOf(context);
  }

  @override
  void dispose() {
    if (identical(controller._editor, this)) controller._editor = null;
    final leaving = !_settled && (isDirty || _saving != null)
        ? _saveAfterLeaving()
        : Future<void>.value();
    unawaited(leaving.whenComplete(unsavedEdits.remindNext));
    super.dispose();
  }

  Future<void> _saveAfterLeaving() async {
    final key = _unsavedKey;
    final place = entry.master?.name;
    final context = _rootContext;
    final router = _router;
    final copyable = isDirty ? copyableText : null;
    if (_saving case final saving?) {
      if (await saving) return;
    } else if (!canEdit) {
      _failure = _noPermission;
      await Future<void>.value();
    } else if (_blocked != null) {
      _failure = null;
      await Future<void>.value();
    } else {
      _failure = null;
      try {
        await _sendLatest();
        return;
      } on Object catch (error) {
        _failure = error;
      }
    }
    if (!unsavedEdits.ownedBy(_owner)) return;
    final failure = _failure;
    final gone = _isGone(failure);
    final canReturn = !gone && !(failure is ApiError && failure.status == 403);
    _draft = unsavedEdits.unsaved(key, _draft);
    if (canReturn && !isDirty) return;
    final reason = switch (failure) {
      null => _blocked ?? '請再儲存一次',
      _ when gone => '此停留點已被刪除',
      final Exception error => reasonOf(error),
      _ => _retryReason,
    };
    final kept = canReturn ? '，輸入的內容還在' : '';
    final name = _draft.isForOtherPlace
        ? _draft.writtenFor!.name ?? '原本的地點'
        : place ?? entry.title;
    final message = '「$name」的$_what沒有存到$kept。$reason';
    if (!canReturn) {
      notifyLostEdit(
        unsavedEdits,
        context,
        message,
        copyable: copyable,
        owner: _owner,
      );
      return;
    }
    unsavedEdits.keep(
      key,
      UnsavedInlineEdit(
        draft: _draft,
        placeName: place,
        error: switch (failure) {
          null => null,
          _ when _isStale(failure) && !_draft.isStale => null,
          final Exception error => describe(error),
          _ => _keptMessage(reason),
        },
      ),
      owner: _owner,
    );
    unsavedEdits.notify(key, () {
      if (!context.mounted) return () {};
      return showAppError(
        context,
        message,
        retryLabel: '回去處理',
        onRetry: router == null
            ? null
            : () {
                unsavedEdits.returnTo(key);
                unawaited(_currentTrip.select(key.tripId));
                router.go(
                  '/trips/${Uri.encodeComponent(key.tripId)}'
                  '?entry=${key.entryId}',
                );
              },
        onClose: () => unsavedEdits.acknowledge(key),
      );
    });
  }

  String? get _blocked => _draft.isForOtherPlace
      ? '這個停留點已換成其他地點。'
      : conflict == null
      ? blockedReason
      : '協作者也修改了$conflict';

  /// [error] 確定代表停留點已不存在。
  bool _isGone(Object? error) => error is ApiError && error.status == 404;

  void _reload() => mutations.refreshAfter({
    TripChange.days,
    TripChange.entry,
  }, entryId: entry.id);

  static bool _isStale(Object? error) =>
      error is ApiError && error.status == 409 && error.code == staleEntry;

  /// 使用者把 [field] 改成 [value]。
  void typed(String field, Object? value) {
    _settled = false;
    setState(() {
      _draft = _draft.typed(field, value, ++_lastTurn);
      _error = null;
      _notice = null;
    });
    unsavedEdits
      ..settle(_unsavedKey, _draft)
      ..refresh(_unsavedKey);
    controller._setHasChanges(isDirty);
  }

  /// 送出目前的輸入。被擋下但已經有更新的內容、也沒有衝突時，接著以新版本送出。
  Future<void> _sendLatest() async {
    while (true) {
      _draft = unsavedEdits.update(_unsavedKey, _draft);
      if (!isDirty) return;
      final sent = _draft;
      final key = _unsavedKey;
      final int? version;
      try {
        version = await send(sent);
      } on ApiError catch (error) {
        if (!_isStale(error) || key != _unsavedKey) rethrow;
        _draft = unsavedEdits.update(key, _draft).rejectedAsStale(sent.version);
        if (_draft.isStale) _reload();
        if (_draft.isStale || _blocked != null) rethrow;
        continue;
      }
      unsavedEdits.saved(key, sent, version);
      if (key != _unsavedKey) {
        _draft = _draft.withoutSent(sent);
        _reload();
        return;
      }
      _draft = unsavedEdits.update(key, _draft);
      onSent(sent, version);
      return;
    }
  }

  Future<bool> save() => _saving ??= _save().whenComplete(() => _saving = null);

  Future<bool> _save() async {
    while (isDirty) {
      if (_settled && !mounted) return true;
      _failure = null;
      if (!canSave || _draft.isForOtherPlace) return false;
      if (conflict case final what?) {
        if (!mounted) return false;
        final overwrite = await confirmKeepMyVersion(context, what: what);
        if (!mounted || !overwrite) return false;
        setState(() => _draft = _draft.accepted());
      }
      if (mounted) setState(() => _error = null);
      try {
        await _sendLatest();
      } on Exception catch (error) {
        _failure = error;
        if (mounted) {
          setState(
            () => _error =
                _draft.isForOtherPlace || _isStale(error) && !_draft.isStale
                ? null
                : describe(error),
          );
        }
        return false;
      }
      if (isDirty) continue;
      _settled = true;
      unawaited(HapticFeedback.lightImpact());
    }
    return true;
  }

  String describe(Exception error) => switch (error) {
    _ when _isStale(error) => _staleMessage,
    _ when _isGone(error) => '此停留點已被刪除，無法再儲存；你的修改仍保留。',
    _ => _keptMessage(reasonOf(error)),
  };

  String reasonOf(Exception error) => switch (error) {
    _ when _isStale(error) => '協作者更新了此停留點。',
    ApiError(status: 403) => '你沒有編輯這趟行程的權限。',
    DioException() when isOfflineError(error) => '目前無法連線，請檢查網路後再試。',
    _ => _retryReason,
  };

  static const _retryReason = '可以再試一次。';

  String get _what => field == InlineEditField.time ? '時間' : '備註';

  String _keptMessage(String reason) => '$_what沒有存到，輸入的內容還在。$reason';

  /// 只能檢視時可以複製的原文；沒有就不顯示複製。
  String? get copyableText => null;

  Widget _buildReadOnlyFooter(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      buildMessage(context, blockedReason!, isError: true),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: TpSpacing.s2,
        children: [
          TpButton(
            key: const ValueKey('inline-edit-discard'),
            label: '放棄修改',
            onPressed: _saving == null ? controller.discard : null,
            size: TpButtonSize.inline,
            role: TpButtonRole.destructive,
          ),
          if (copyableText case final text?)
            TpButton(
              key: const ValueKey('inline-edit-copy'),
              label: '複製',
              onPressed: () => unawaited(copyWithNotice(context, text)),
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
            ),
        ],
      ),
    ],
  );

  /// 錯誤或衝突說明，加上「完成」。存不了時另有「放棄修改」。
  Widget buildFooter(BuildContext context) {
    if (!canEdit) return _buildReadOnlyFooter(context);
    final conflictMessage = conflict == null
        ? null
        : '協作者也修改了$conflict。你的修改已保留；再次儲存前請確認是否覆蓋對方的版本。';
    final failed = _error != null && conflictMessage == null;
    final message = conflictMessage ?? _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message ?? _notice case final text?)
          buildMessage(context, text, isError: message != null),
        if (_draft.isStale)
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

  /// 欄位下方的說明；[isError] 用紅字。
  Widget buildMessage(
    BuildContext context,
    String text, {
    required bool isError,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s1),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: isError
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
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
    required this.canEdit,
    required this.controller,
    required this.onSaved,
  });

  final String tripId;
  final int dayNum;
  final TimelineEntry entry;
  final bool canEdit;
  final InlineEditController controller;
  final ValueChanged<TimelineEntry> onSaved;

  @override
  ConsumerState<EntryTimeEditor> createState() => _EntryTimeEditorState();
}

class _EntryTimeEditorState extends _InlineEditorState<EntryTimeEditor> {
  final _group = TpTimeFieldGroup();
  late TimelineEntry _entry = widget.entry;

  static const _invalidRange = '結束時間需晚於開始時間';

  TimeOfDay? get _start => _parse(_draft.shown['startTime'] as String?);
  TimeOfDay? get _end => _parse(_draft.shown['endTime'] as String?);

  @override
  InlineEditController get controller => widget.controller;
  @override
  String get tripId => widget.tripId;
  @override
  bool get canEdit => widget.canEdit;

  @override
  InlineEditField get field => InlineEditField.time;
  @override
  TimelineEntry get entry => _entry;
  @override
  Map<String, String> get labels => const {
    'startTime': '開始時間',
    'endTime': '結束時間',
  };
  @override
  (EntryFields, int?) get cloud =>
      (_fieldsOf(widget.entry), widget.entry.version);
  @override
  String? get invalidReason =>
      entryTimeRangeValid(_start, _end) ? null : _invalidRange;

  @override
  void showDraft() {}

  @override
  void didUpdateWidget(covariant EntryTimeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry.version < _entry.version ||
        identical(widget.entry, _entry)) {
      return;
    }
    _entry = widget.entry;
    adoptCloud();
  }

  @override
  Future<int?> send(InlineDraft sent) => repository.updateEntry(
    tripId: tripId,
    entryId: entry.id,
    expectedVersion: sent.version!,
    description: entry.description,
    startTime: sent.shown['startTime'] as String?,
    endTime: sent.shown['endTime'] as String?,
    seen: entry.withTimes(
      startTime: sent.cloud['startTime'] as String?,
      endTime: sent.cloud['endTime'] as String?,
      version: sent.version,
    ),
  );

  @override
  void onSent(InlineDraft sent, int? version) {
    final saved = entry.withTimes(
      startTime: sent.shown['startTime'] as String?,
      endTime: sent.shown['endTime'] as String?,
      version: version ?? sent.version,
    );
    if (saved.version >= _entry.version) _entry = saved;
    widget.onSaved(saved);
    unawaited(
      mutations.record(
        EntryMutation.updated,
        dayNum: widget.dayNum,
        entryId: entry.id,
      ),
    );
  }

  void _set(bool isStart, TimeOfDay? value) =>
      typed(isStart ? 'startTime' : 'endTime', _format(value));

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
        buildFooter(context),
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
      enabled: _saving == null && canEdit,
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
    required this.canEdit,
    required this.controller,
    required this.onSaved,
  });

  final String tripId;
  final TimelineEntry entry;
  final EntryPoiInfo poi;
  final bool canEdit;
  final InlineEditController controller;
  final ValueChanged<TimelineEntry> onSaved;

  @override
  ConsumerState<EntryNoteEditor> createState() => _EntryNoteEditorState();
}

class _EntryNoteEditorState extends _InlineEditorState<EntryNoteEditor> {
  late final _text = TextEditingController(
    text: _draft.shown['note'] as String,
  );
  final _focus = FocusNode();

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
  bool get canEdit => widget.canEdit;
  @override
  InlineEditField get field => InlineEditField.note;
  @override
  TimelineEntry get entry => widget.entry;
  @override
  Map<String, String> get labels => const {'note': '備註'};
  @override
  String get copyableText => _text.text;
  @override
  int get poiId => widget.poi.poiId;
  @override
  (EntryFields, int?) get cloud =>
      ({'note': widget.poi.note?.trim() ?? ''}, widget.poi.version);

  @override
  void showDraft() {
    final note = _draft.shown['note'] as String;
    if (note != _text.text.trim()) _text.text = note;
  }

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
    final before = oldWidget.poi;
    if (identical(before, widget.poi)) return;
    final key = (
      tripId: tripId,
      entryId: oldWidget.entry.id,
      field: field,
      poiId: before.poiId,
    );
    if (before.poiId != poiId && !_isOfflineAdd(key, before.name)) {
      _moveFrom(before.poiId, before.name, unsavedEdits.update(key, _draft));
    }
    adoptCloud();
  }

  /// 把寫給原本地點的備註存到現在的地點；那裡已有備註時先問。
  Future<void> _saveHere() async {
    final here = poiId;
    while (_hasNote) {
      final theirs = _draft.cloud['note'] as String;
      final replace = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '取代原本的備註？',
        message: '${_nameOf(widget.poi.name)}原本的備註「$theirs」會被取代。',
        confirmLabel: _saveHereLabel,
      );
      if (!mounted || !replace) return;
      if (poiId != here || !_draft.isForOtherPlace) return;
      if (_draft.cloud['note'] == theirs) break;
    }
    setState(() => _draft = _draft.accepted());
    await controller.close();
  }

  bool get _hasNote => (_draft.cloud['note'] as String).isNotEmpty;

  Future<void> _discardHere() async {
    final discard = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '放棄修改？',
      message: '這段備註會消失，無法復原。',
      confirmLabel: '放棄修改',
    );
    if (mounted && discard) controller.discard();
  }

  static bool _named(String? name) => name != null && name.trim().isNotEmpty;

  static String _nameOf(String? name) => _named(name) ? '「$name」' : '這個地點';

  String get _saveHereLabel =>
      '存到${_named(widget.poi.name) ? widget.poi.name : '新地點'}';

  String get _placeChanged {
    final before = _draft.writtenFor?.name;
    final now = _named(widget.poi.name) ? '「${widget.poi.name}」' : '其他地點';
    final note = _named(before) ? '你寫給「$before」的備註' : '你原本寫的備註';
    return '這個停留點已換成$now。$note還在，沒有存到。';
  }

  @override
  Widget buildFooter(BuildContext context) {
    if (!canEdit || !_draft.isForOtherPlace) return super.buildFooter(context);
    final idle = _saving == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildMessage(context, _placeChanged, isError: true),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: TpSpacing.s2,
          children: [
            TpButton(
              key: const ValueKey('inline-edit-discard'),
              label: '放棄修改',
              onPressed: idle ? () => unawaited(_discardHere()) : null,
              size: TpButtonSize.inline,
              role: TpButtonRole.destructive,
            ),
            TpButton(
              key: const ValueKey('inline-edit-save-here'),
              label: _saveHereLabel,
              onPressed: idle ? () => unawaited(_saveHere()) : null,
              size: TpButtonSize.inline,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<int?> send(InlineDraft sent) async {
    try {
      return await repository.updateEntryPoi(
        tripId: tripId,
        entryId: entry.id,
        poiId: poiId,
        note: sent.shown['note'] as String,
        expectedVersion: sent.version,
      );
    } on ApiError catch (error) {
      if (error.status == 404) _reload();
      rethrow;
    }
  }

  @override
  void onSent(InlineDraft sent, int? version) {
    widget.onSaved(
      entry.withMasterNote(sent.shown['note'] as String, version: version),
    );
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
          autofocus: canEdit,
          readOnly: !canEdit,
          minLines: 2,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: '加上備註'),
          scrollPadding: const EdgeInsets.only(
            bottom: TpSpacing.s10 + TpSpacing.s6,
          ),
          onChanged: (text) => typed('note', text.trim()),
        ),
      ),
      buildFooter(context),
    ],
  );
}
