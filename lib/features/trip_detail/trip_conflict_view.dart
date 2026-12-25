/// 衝突待處理裡停留點與筆記那幾筆的呈現：名稱、欄位標籤、改了什麼、被拒絕的原因。
library;

import '../../api/cache/cache_store.dart';
import '../../models/day.dart';
import '../../models/field_merge.dart';
import '../../models/note_section.dart';
import '../offline/conflict_view.dart';
import 'notes/note_field_spec.dart';

final _stopPath = RegExp(r'^/trips/([^/]+)/entries/(\d+)$');
final _notePath = RegExp(r'/notes/([^/]+)(?:/|$)');

const _stopFieldLabels = {
  'title': '標題',
  'description': '說明',
  'startTime': '開始時間',
  'endTime': '結束時間',
  'note': '備註',
};

/// 需要從行程天數查停留點名稱時，回傳所屬的行程；否則是 null。
String? stopConflictTripId(ConflictRecord c) {
  if (c.args['title'] is String) return null;
  final id = _stopPath.firstMatch(c.path)?.group(1);
  return id == null ? null : Uri.decodeComponent(id);
}

/// 停留點或筆記衝突的呈現內容；[days] 用來查停留點名稱。
ConflictView describeTripConflict(ConflictRecord c, List<TripDay>? days) {
  final sectionName = _notePath.firstMatch(c.path)?.group(1);
  final section = NoteSection.values
      .where((s) => s.name == sectionName)
      .firstOrNull;
  String label(String field) => section == null
      ? _stopFieldLabels[field] ?? field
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
    ],
    autoMerged: autoMergedMessage(c.autoMergedFields.map(label)),
    summary: _summary(c, label),
    message: _rejectionMessage(c),
  );
}

String? _summary(ConflictRecord c, String Function(String field) label) {
  String? list(Map<String, dynamic>? base, Map<String, dynamic> ours) {
    final changed = dirtyFields(base, ours);
    return changed.isEmpty
        ? null
        : [for (final f in changed) '${label(f)}：${_value(ours[f])}'].join('，');
  }

  String added(String what, Map<String, dynamic> fields) =>
      [what, ?list(const {}, fields)].join('：');

  return switch (c.type) {
    'entry.delete' => '刪除這個停留點',
    'note.delete' => '刪除這則筆記',
    'entry.add' => added('新增停留點', {
      for (final f in _stopFieldLabels.keys) f: c.args[f],
    }),
    'note.create' => added('新增筆記', {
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
  if (section != null) return noteSectionTitles[section]!;
  if (c.type != 'entry.update') return '${c.type} · ${c.path}';
  final entryId = _stopPath.firstMatch(c.path)?.group(2);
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
  if (c.errorCode == 'PERM_DENIED') return conflictPermissionMessage;
  if (c.type == 'entry.add' || c.type == 'note.create') {
    return '伺服器不接受這次新增，沒有存進去。';
  }
  final target = switch (c.type) {
    'entry.update' => '這個停留點',
    'note.update' => '這則筆記',
    _ => null,
  };
  if (target == null) return null;
  return c.errorCode == 'DATA_NOT_FOUND'
      ? '$target已被刪除，這次的修改沒有存進去。'
      : '伺服器不接受這次修改，沒有存進去。';
}
