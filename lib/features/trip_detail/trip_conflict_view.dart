/// 衝突待處理裡停留點與筆記那幾筆的呈現：名稱、欄位標籤、改了什麼、被拒絕的原因。
library;

import '../../api/api_error.dart' show dataNotFound, permissionDenied;
import '../../api/cache/cache_store.dart';
import '../../models/day.dart';
import '../../models/field_merge.dart';
import '../../models/note_section.dart';
import '../../models/notes.dart';
import '../offline/conflict_view.dart';
import 'notes/note_field_spec.dart';

final _entryPath = RegExp(r'^/trips/([^/]+)/entries/(\d+)$');
final _notePath = RegExp(r'/notes/([^/]+)(?:/|$)');

const _entryFieldLabels = {
  'title': '標題',
  'description': '說明',
  'startTime': '開始時間',
  'endTime': '結束時間',
  'note': '備註',
};

enum _TripChange {
  entryAdd('entry.add', summary: '新增停留點', isNew: true),
  entryUpdate('entry.update', target: '這個停留點'),
  entryDelete('entry.delete', summary: '刪除這個停留點'),
  noteCreate('note.create', summary: '新增筆記', isNew: true),
  noteUpdate('note.update', target: '這則筆記'),
  noteDelete('note.delete', summary: '刪除這則筆記');

  const _TripChange(this.type, {this.summary, this.target, this.isNew = false});

  final String type;
  final String? summary;
  final String? target;
  final bool isNew;

  static _TripChange? of(ConflictRecord c) =>
      values.where((change) => change.type == c.type).firstOrNull;
}

/// 需要從行程天數查停留點名稱時，回傳所屬的行程；否則是 null。
String? entryConflictTripId(ConflictRecord c) {
  if (c.args['title'] is String) return null;
  final id = _entryPath.firstMatch(c.path)?.group(1);
  return id == null ? null : Uri.decodeComponent(id);
}

/// 停留點或筆記衝突的呈現內容；[days] 用來查停留點名稱。
ConflictView describeTripConflict(ConflictRecord c, List<TripDay>? days) {
  final sectionName = _notePath.firstMatch(c.path)?.group(1);
  final section = NoteSection.values
      .where((s) => s.name == sectionName)
      .firstOrNull;
  String label(String field) => section == null
      ? _entryFieldLabels[field] ?? field
      : noteSectionSpecs(section)
                .where((spec) => snakeToCamel(spec.key) == field)
                .firstOrNull
                ?.fullName ??
            field;
  return ConflictView(
    title: _title(c, section, days),
    groups: [
      for (final field in c.conflictFields)
        ConflictGroup(
          label(field),
          [_value(c.ours[field])],
          [_value(c.theirs[field])],
        ),
      if (c.kind == ConflictKind.deleteStale)
        ConflictGroup(
          '',
          const ['刪除這則'],
          [
            for (final spec
                in section == null
                    ? const <NoteFieldSpec>[]
                    : noteSectionSpecs(section))
              if (_changedIn(c, snakeToCamel(spec.key)) case final value?)
                '${spec.fullName}：$value',
          ],
        ),
    ],
    autoMerged: autoMergedMessage(c.autoMergedFields.map(label)),
    summary: _summary(c, label),
    message: _rejectionMessage(c),
  );
}

String? _changedIn(ConflictRecord c, String field) =>
    sameValue(c.theirs[field], c.base?[field]) ? null : _value(c.theirs[field]);

String? _summary(ConflictRecord c, String Function(String field) label) {
  String? list(Map<String, dynamic>? base, Map<String, dynamic> ours) {
    final changed = dirtyFields(base, ours);
    return changed.isEmpty
        ? null
        : [for (final f in changed) '${label(f)}：${_value(ours[f])}'].join('，');
  }

  String added(String what, Map<String, dynamic> fields) =>
      [what, ?list(const {}, fields)].join('：');

  final change = _TripChange.of(c);
  return switch (change) {
    _TripChange.entryDelete || _TripChange.noteDelete => change!.summary,
    _TripChange.entryAdd => added(change!.summary!, {
      for (final f in _entryFieldLabels.keys) f: c.args[f],
    }),
    _TripChange.noteCreate => added(change!.summary!, {
      for (final e in (c.args['fields'] as Map? ?? const {}).entries)
        snakeToCamel(e.key as String): e.value,
    }),
    _ => list(c.base, c.ours),
  };
}

String _title(ConflictRecord c, NoteSection? section, List<TripDay>? days) {
  for (final title in [c.args['title'], c.ours['title']]) {
    if (title is String && title.isNotEmpty) return title;
  }
  if (section != null) {
    return c.kind == ConflictKind.deleteStale
        ? noteRowName(
            section,
            NoteRow(
              id: 0,
              version: 0,
              fields: {
                for (final spec in noteSectionSpecs(section))
                  spec.key: c.theirs[snakeToCamel(spec.key)],
              },
            ),
          )
        : noteSectionTitles[section]!;
  }
  if (_TripChange.of(c) != _TripChange.entryUpdate) {
    return '${c.type} · ${c.path}';
  }
  final entryId = _entryPath.firstMatch(c.path)?.group(2);
  final entry = days
      ?.expand((day) => day.timeline)
      .where((e) => '${e.id}' == entryId)
      .firstOrNull;
  return entry?.master?.name ?? entry?.title ?? '停留點';
}

String _value(Object? value) {
  final text = value?.toString() ?? '';
  return text.isEmpty ? '(空)' : text;
}

String? _rejectionMessage(ConflictRecord c) {
  if (c.errorCode == permissionDenied) return conflictPermissionMessage;
  final change = _TripChange.of(c);
  if (change?.isNew ?? false) {
    return '伺服器不接受這次新增，沒有存進去。';
  }
  final target = change?.target;
  if (target == null) return null;
  return c.errorCode == dataNotFound
      ? '$target已被刪除，這次的修改沒有存進去。'
      : '伺服器不接受這次修改，沒有存進去。';
}
