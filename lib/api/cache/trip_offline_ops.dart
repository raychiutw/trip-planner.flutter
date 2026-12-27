import '../../models/note_section.dart';
import '../../models/notes.dart';
import 'cache_keys.dart';
import 'offline_op.dart';
import 'optimistic_patchers.dart';
import 'rebase_merge.dart';

String _daysKey(String tripId) => cacheKeyFor(
  'GET',
  '/trips/${Uri.encodeComponent(tripId)}/days',
  const {'all': '1'},
);

String _notesKey(String tripId) =>
    cacheKeyFor('GET', '/trips/${Uri.encodeComponent(tripId)}/notes');

OptimisticPatcher _patcher(String type) =>
    (cached, args) => applyOptimisticPatch(type, cached, args);

List<String> _entryFieldKeys(Map<String, dynamic> args) => [
  for (final k in const ['title', 'description', 'startTime', 'endTime'])
    if (args.containsKey(k)) k,
];

Map<String, dynamic> _noteFields(Map<String, dynamic> args) =>
    (args['fields'] as Map).cast<String, dynamic>();

OfflineRefetch _notesRefetch(String tripId) =>
    (path: '/trips/$tripId/notes', query: null);

Map<String, dynamic>? _noteRow(Object? snapshot, Map<String, dynamic> args) {
  if (snapshot is! Map) return null;
  final section = NoteSection.values
      .where((s) => s.responseKey == args['sectionKey'])
      .firstOrNull;
  if (section == null) return null;
  final row = TripNotes.fromJson({
    section.responseKey: snapshot[section.responseKey],
  }).editableRow(section, args['rowId'] as int);
  return row == null
      ? null
      : {
          for (final MapEntry(:key, :value) in row.fields.entries)
            snakeToCamel(key): value,
          'version': row.version,
        };
}

abstract final class TripOfflineOps {
  static final entryAdd = OfflineOpSpec(
    type: 'entry.add',
    cacheKey: _daysKey,
    patch: _patcher('entry.add'),
    keepWhenRejected: true,
  );

  static final entryUpdate = OfflineOpSpec(
    type: 'entry.update',
    cacheKey: _daysKey,
    patch: _patcher('entry.update'),
    detailCacheKey: (path) => cacheKeyFor('GET', path),
    keepWhenRejected: true,
    rowIdKey: 'entryId',
    rebase: OfflineRebaseSpec(
      refetch: (tripId) =>
          (path: '/trips/$tripId/days', query: const {'all': '1'}),
      pick: (snapshot, args) => extractEntryFields(
        snapshot,
        args['entryId'] as int,
        _entryFieldKeys(args),
      ),
      ours: (args) => {for (final k in _entryFieldKeys(args)) k: args[k]},
    ),
  );

  static final entryDelete = OfflineOpSpec(
    type: 'entry.delete',
    cacheKey: _daysKey,
    patch: _patcher('entry.delete'),
    rowIdKey: 'entryId',
  );

  static final noteCreate = OfflineOpSpec(
    type: 'note.create',
    cacheKey: _notesKey,
    patch: _patcher('note.create'),
    keepWhenRejected: true,
  );

  static final noteUpdate = OfflineOpSpec(
    type: 'note.update',
    cacheKey: _notesKey,
    patch: _patcher('note.update'),
    keepWhenRejected: true,
    rowIdKey: 'rowId',
    rebase: OfflineRebaseSpec(
      refetch: _notesRefetch,
      pick: (snapshot, args) => extractNoteFields(
        snapshot,
        args['sectionKey'] as String,
        args['rowId'] as int,
        _noteFields(args).keys.map(snakeToCamel).toList(),
      ),
      fieldsKey: 'fields',
      ours: (args) => {
        for (final e in _noteFields(args).entries) snakeToCamel(e.key): e.value,
      },
    ),
  );

  static final noteDelete = OfflineOpSpec(
    type: 'note.delete',
    cacheKey: _notesKey,
    patch: _patcher('note.delete'),
    rowIdKey: 'rowId',
    pick: _noteRow,
    refetch: _notesRefetch,
  );

  static final specs = [
    entryAdd,
    entryUpdate,
    entryDelete,
    noteCreate,
    noteUpdate,
    noteDelete,
  ];

  static final registry = OfflineOpRegistry(specs);
}
