import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show isOfflineError;
import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../api/trip_repository.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/error_message.dart';
import '../../../models/note_section.dart';
import '../../../models/notes.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../../ui/tp_compact_date_field.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_picker_field.dart';
import '../trip_providers.dart';
import '../widgets/keep_my_version_confirm.dart';
import 'note_field_spec.dart';

Future<void> showNoteEditSheet(
  BuildContext context, {
  required String tripId,
  required NoteSection section,
  NoteRow? row,
  DateTime? month,
}) => showAppTaskSheet<void>(
  context,
  builder: (_) =>
      NoteEditSheet(tripId: tripId, section: section, row: row, month: month),
);

class NoteEditSheet extends ConsumerStatefulWidget {
  const NoteEditSheet({
    super.key,
    required this.tripId,
    required this.section,
    this.row,
    this.month,
  });

  final String tripId;
  final NoteSection section;
  final NoteRow? row;
  final DateTime? month;

  @override
  ConsumerState<NoteEditSheet> createState() => _NoteEditSheetState();
}

class _NoteEditSheetState extends ConsumerState<NoteEditSheet> {
  late final List<NoteFieldSpec> _specs = noteSectionSpecs(widget.section);
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, String> _enums = {};
  final Map<String, String> _dts = {};
  final _pickers = TpTimeFieldGroup();
  bool _busy = false;
  bool _done = false;
  late final Map<String, dynamic> _baseFields;
  NoteRow? _freshRow;
  int? _failedVersion;
  bool _needsRefresh = false;
  bool _deletedRow = false;
  bool _saveAsNew = false;
  String? _errorMessage;

  String get _title => noteSectionTitles[widget.section]!;

  bool get _isEdit => widget.row != null && !_saveAsNew;

  @override
  void initState() {
    super.initState();
    for (final spec in _specs) {
      final initial =
          widget.row?.fields[spec.key]?.toString() ?? spec.defaultValue;
      switch (spec.type) {
        case NoteFieldType.enumChoice:
          _enums[spec.key] = initial.isEmpty ? spec.defaultValue : initial;
        case NoteFieldType.datetime:
          _dts[spec.key] = initial;
        case NoteFieldType.text:
        case NoteFieldType.multiline:
        case NoteFieldType.integer:
          final text = spec.type == NoteFieldType.integer && initial == '0'
              ? ''
              : initial;
          _ctrls[spec.key] = TextEditingController(text: text)
            ..addListener(_onTextChanged);
      }
    }
    _baseFields = _collect();
  }

  @override
  void dispose() {
    for (final controller in _ctrls.values) {
      controller.dispose();
    }
    _pickers.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  Map<String, dynamic> _collect() => {
    for (final spec in _specs)
      spec.key: switch (spec.type) {
        NoteFieldType.integer =>
          int.tryParse(_ctrls[spec.key]!.text.trim()) ?? 0,
        NoteFieldType.text ||
        NoteFieldType.multiline => _ctrls[spec.key]!.text.trim(),
        NoteFieldType.enumChoice => _enums[spec.key]!,
        NoteFieldType.datetime => _dts[spec.key]!,
      },
  };

  Map<String, dynamic> get _changedFields => {
    for (final MapEntry(:key, :value) in _collect().entries)
      if (value != _baseFields[key]) key: value,
  };

  bool get _canSubmit =>
      !_busy &&
      !_needsRefresh &&
      noteFieldsComplete(widget.section, _collect());

  Future<void> _close([String? notice]) async {
    setState(() {
      _busy = false;
      _done = true;
    });
    if (notice != null) {
      unawaited(HapticFeedback.lightImpact());
      showAppNotice(context, notice);
    }
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  Future<void> _save() async {
    if (!_canSubmit) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final isEdit = _isEdit;
    final changed = _changedFields;
    if (isEdit && changed.isEmpty) return _close();
    if (isEdit && !await _confirmOverwrite(changed)) return;
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final repo = ref.read(tripRepositoryProvider);
    final freshRow = _freshRow;
    final row = widget.row;
    try {
      if (isEdit) {
        await repo.updateNote(
          widget.section,
          tripId: widget.tripId,
          rowId: row!.id,
          fields: changed,
          expectedVersion: freshRow?.version ?? row.version,
          seen: (freshRow ?? row).fields,
        );
      } else {
        await repo.createNote(
          widget.section,
          tripId: widget.tripId,
          fields: {...?row?.fields, ..._collect()},
        );
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (error is ApiError && error.status == 409 && isEdit) {
        _failedVersion = freshRow?.version ?? row!.version;
        await _refreshAfterConflict(repo);
        return;
      }
      _showFailure('沒有存到', error);
      return;
    }
    ref.invalidate(tripNotesProvider(widget.tripId));
    if (!mounted) return;
    await _close(
      !isEdit
          ? '已新增'
          : (freshRow ?? row!).managedByAi
          ? '已改為人工維護，Bot 不會覆蓋此項目'
          : '已儲存',
    );
  }

  Future<bool> _confirmOverwrite(Map<String, dynamic> changed) async {
    final fresh = _freshRow?.fields;
    if (fresh == null) return true;
    final conflicts = [
      for (final spec in _specs)
        if (changed.containsKey(spec.key) &&
            fresh[spec.key] != _baseFields[spec.key] &&
            fresh[spec.key] != changed[spec.key])
          spec.fullName,
    ];
    return conflicts.isEmpty ||
        await confirmKeepMyVersion(context, what: conflicts.join('、'));
  }

  void _showFailure(String what, Exception error) => setState(() {
    final reason = switch (error) {
      DioException() when isOfflineError(error) => '目前無法連線，請檢查網路後再試。',
      ApiError(status: < 500) => userFacingApiError(
        error,
        fallback: '請稍後再試。',
        byCode: const {'NOTES_AI_NOT_REASSIGNABLE': '這一則不是 Bot 寫入的。'},
      ),
      _ => '請稍後再試。',
    };
    _errorMessage = '$what，輸入的內容還在。$reason';
  });

  Future<void> _refreshAfterConflict(TripRepository repo) async {
    setState(() {
      _needsRefresh = true;
      _errorMessage = '筆記已被更新。你的修改已保留，正在載入最新版本。';
    });
    try {
      final latest = (await repo.fetchFreshNotes(
        widget.tripId,
      )).editableRow(widget.section, repo.currentId(widget.row!.id));
      if (!mounted) return;
      if (latest == null) {
        setState(() {
          _deletedRow = true;
          _errorMessage = '這筆筆記已被刪除。你的修改仍在表單中。';
        });
        return;
      }
      if (latest.version <= (_failedVersion ?? -1)) {
        setState(() => _errorMessage = '尚未取得最新版本。你的修改已保留，請重試。');
        return;
      }
      setState(() {
        _freshRow = latest;
        _deletedRow = false;
        _needsRefresh = false;
        _errorMessage = '已載入最新版本。你的修改已保留，請再次儲存。';
      });
      ref.invalidate(tripNotesProvider(widget.tripId));
    } on Exception {
      if (!mounted) return;
      setState(() => _errorMessage = '無法載入最新版本。你的修改已保留，請重試。');
    }
  }

  void _startSaveAsNew() => setState(() {
    _saveAsNew = true;
    _needsRefresh = false;
    _deletedRow = false;
    _errorMessage = '你的修改可另存為新筆記。按「加入」後會建立新的一筆。';
  });

  Future<void> _delete() async {
    final row = _freshRow ?? widget.row!;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '刪除$_title？',
      message: '「${noteRowName(widget.section, row)}」會永久刪除，無法復原。',
      confirmLabel: '刪除$_title',
    );
    if (!confirmed || !mounted) return;
    await _run(
      '沒有刪除',
      '已刪除',
      () => ref
          .read(tripRepositoryProvider)
          .deleteNote(
            widget.section,
            tripId: widget.tripId,
            rowId: row.id,
            expectedVersion: row.version,
            seen: row.fields,
          ),
      onStale: () => _explainStaleDelete(row),
    );
  }

  Future<void> _explainStaleDelete(NoteRow shown) async {
    final NoteRow? latest;
    final repo = ref.read(tripRepositoryProvider);
    try {
      latest = (await repo.fetchFreshNotes(
        widget.tripId,
      )).editableRow(widget.section, repo.currentId(shown.id));
    } on Exception {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = '沒有刪除。這一則剛被更新過，請關閉後重新打開再試。';
      });
      return;
    }
    if (!mounted) return;
    if (latest == null) return _close('已刪除');
    final changed = [
      for (final spec in _specs)
        if (latest.fields[spec.key] != shown.fields[spec.key]) spec.fullName,
    ];
    setState(() {
      _busy = false;
      _freshRow = latest;
      _errorMessage =
          '沒有刪除。協作者剛修改了${changed.isEmpty ? '這一則' : changed.join('、')}，仍要刪除請再按一次。';
    });
  }

  Future<void> _reassign() => _run(
    '沒有交還',
    '已交還 Bot 維護，Bot 之後可以更新此項目',
    () => ref
        .read(tripRepositoryProvider)
        .setNoteMaintainer(
          widget.section,
          tripId: widget.tripId,
          rowId: widget.row!.id,
          managedBy: NoteMaintainer.ai,
          expectedVersion: _freshRow?.version ?? widget.row!.version,
        ),
  );

  Future<void> _run(
    String failure,
    String notice,
    Future<void> Function() action, {
    Future<void> Function()? onStale,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await action();
    } on Exception catch (error) {
      if (!mounted) return;
      if (onStale != null && error is ApiError && error.code == staleEntry) {
        ref.invalidate(tripNotesProvider(widget.tripId));
        return onStale();
      }
      setState(() => _busy = false);
      if (error is ApiError &&
          (error.status == 409 || error.code == 'NOTES_AI_JOB_STALE')) {
        ref.invalidate(tripNotesProvider(widget.tripId));
        setState(() => _errorMessage = '$failure。這一則剛被更新過，請關閉後重新打開再試。');
        return;
      }
      _showFailure(failure, error);
      return;
    }
    ref.invalidate(tripNotesProvider(widget.tripId));
    if (mounted) await _close(notice);
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final dirty = _saveAsNew || _changedFields.isNotEmpty;
    return AppFormPage(
      title: '${_isEdit ? '編輯' : '新增'}$_title',
      action: AppFormAction(
        key: const ValueKey('note-edit-submit'),
        label: _isEdit ? '儲存' : '加入',
        busyLabel: '處理中',
        onPressed: _canSubmit ? _save : null,
      ),
      hasChanges: !_done && dirty,
      busy: _busy,
      error: _errorMessage,
      retryLabel: _deletedRow ? '另存為新筆記' : '重試',
      onRetry: _deletedRow
          ? _startSaveAsNew
          : _needsRefresh
          ? () => _refreshAfterConflict(ref.read(tripRepositoryProvider))
          : null,
      children: [
        for (final group in noteSectionGroups[widget.section]!)
          TpFormSection(
            title: group.title,
            children: [for (final spec in group.fields) ..._field(spec)],
          ),
        if (_isEdit && row!.canReassignToAi)
          TpFormSection(
            footer: dirty ? '先儲存或捨棄變更，才能交還。' : '這一則原本由 Bot 寫入，你改過後就由你維護。',
            children: [
              TpFormRow(
                key: const ValueKey('note-reassign'),
                label: '交還 Bot 維護',
                role: TpFormRowRole.action,
                enabled: !dirty && !_busy,
                onTap: _reassign,
              ),
            ],
          ),
        if (_isEdit && !_needsRefresh)
          TpFormSection(
            children: [
              TpFormRow(
                key: const ValueKey('note-delete'),
                label: '刪除$_title',
                role: TpFormRowRole.destructive,
                enabled: !_busy,
                onTap: _delete,
              ),
            ],
          ),
      ],
    );
  }

  List<Widget> _field(NoteFieldSpec spec) {
    final hint = spec.hint ?? (spec.required ? '必填' : '選填');
    final fieldKey = ValueKey('note-field-${spec.key}');
    switch (spec.type) {
      case NoteFieldType.text:
      case NoteFieldType.integer:
        final number = spec.type == NoteFieldType.integer;
        return [
          TpFormInputRow(
            fieldKey: fieldKey,
            controller: _ctrls[spec.key]!,
            label: spec.label,
            semanticLabel: spec.fullName,
            hint: hint,
            maxLength: number ? 4 : null,
            keyboardType: number ? TextInputType.number : spec.keyboardType,
            inputFormatters: number
                ? [FilteringTextInputFormatter.digitsOnly]
                : null,
            autofillHints: spec.autofillHints,
            textCapitalization: spec.capitalization,
            autocorrect: spec.autocorrect,
            textInputAction: TextInputAction.next,
          ),
        ];
      case NoteFieldType.multiline:
        return [
          TpFormTextField(
            fieldKey: fieldKey,
            controller: _ctrls[spec.key]!,
            label: spec.label,
            hint: hint,
            minLines: 3,
            maxLines: 8,
          ),
        ];
      case NoteFieldType.enumChoice:
        return [
          TpPickerField<String>(
            key: fieldKey,
            grouped: true,
            label: spec.label,
            value: _enums[spec.key],
            options: {for (final (value, label) in spec.options) value: label},
            onChanged: (value) => setState(() => _enums[spec.key] = value),
          ),
        ];
      case NoteFieldType.datetime:
        return _dateTimeRows(spec);
    }
  }

  List<Widget> _dateTimeRows(NoteFieldSpec spec) {
    final value = splitNoteDateTime(_dts[spec.key]!);
    void set({String? date, String? time}) => setState(
      () => _dts[spec.key] = joinNoteDateTime((
        date: date ?? value.date,
        time: time ?? value.time,
      )),
    );
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      TpCompactDateField(
        label: '日期',
        semanticLabel: '${spec.label}日期',
        buttonKey: ValueKey('note-date-${spec.key}'),
        clearKey: ValueKey('note-date-clear-${spec.key}'),
        group: _pickers,
        value: DateTime.tryParse(value.date),
        initialMonth: widget.month,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        emptyLabel: '選填',
        onChanged: (date) =>
            set(date: '${date.year}-${two(date.month)}-${two(date.day)}'),
        onCleared: () => set(date: ''),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: TpSpacing.s1,
        ),
        child: TpCompactTimeField(
          label: '時間',
          semanticLabel: '${spec.label}時間',
          buttonKey: ValueKey('note-time-${spec.key}'),
          clearKey: ValueKey('note-time-clear-${spec.key}'),
          group: _pickers,
          value: noteTimeOfDay(value.time),
          emptyLabel: '選填',
          onChanged: (time) =>
              set(time: '${two(time.hour)}:${two(time.minute)}'),
          onCleared: () => set(time: ''),
        ),
      ),
    ];
  }
}
