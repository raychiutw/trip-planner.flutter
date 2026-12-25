import 'dart:math';

import 'cache_store.dart';
import 'offline_op.dart';
import 'optimistic_patchers.dart' show snakeToCamel;
import 'rebase_merge.dart';

const _version = 'expectedVersion';

class FieldEdit {
  const FieldEdit({
    required this.ours,
    required this.base,
    required this.entered,
    this.wire = const {},
    this.ownBase = const {},
  });

  factory FieldEdit._changed({
    required Map<String, dynamic> ours,
    required Map<String, dynamic>? base,
    required Map<String, int>? entered,
    required String createdAt,
    required Object? body,
  }) {
    final changed = dirtyFields(base, ours);
    final fallback = DateTime.tryParse(createdAt)?.microsecondsSinceEpoch ?? 0;
    return FieldEdit(
      ours: {for (final f in changed) f: ours[f]},
      base: base,
      entered: {for (final f in changed) f: entered?[f] ?? fallback},
      wire: {
        if (body is Map)
          for (final key in body.keys.cast<String>())
            if (key != _version) snakeToCamel(key): key,
      },
    );
  }

  factory FieldEdit.of(QueuedMutation m, OfflineRebaseSpec rebase) =>
      FieldEdit._changed(
        ours: rebase.ours(m.args),
        base: m.base,
        entered: m.entered,
        createdAt: m.createdAt,
        body: m.body,
      );

  factory FieldEdit.ofConflict(ConflictRecord c) => FieldEdit._changed(
    ours: c.ours,
    base: c.base,
    entered: c.entered,
    createdAt: c.createdAt,
    body: c.body,
  );

  final Map<String, dynamic> ours;
  final Map<String, dynamic>? base;
  final Map<String, int> entered;
  final Map<String, String> wire;
  final Set<String> ownBase;

  int get latest => entered.values.fold(0, max);

  FieldEdit copyWith({
    Map<String, dynamic>? ours,
    Map<String, dynamic>? base,
    Set<String>? ownBase,
  }) {
    final next = ours ?? this.ours;
    return FieldEdit(
      ours: next,
      base: base ?? this.base,
      entered: {for (final f in next.keys) f: entered[f] ?? 0},
      wire: wire,
      ownBase: ownBase ?? this.ownBase,
    );
  }

  FieldEdit only(Iterable<String> fields) => copyWith(
    ours: {
      for (final f in fields)
        if (ours.containsKey(f)) f: ours[f],
    },
  );

  FieldEdit without(Iterable<String> fields) =>
      only(ours.keys.where((f) => !fields.contains(f)));

  FieldEdit changedOnly() => only(dirtyFields(base, ours));

  FieldEdit ontoCloud(Map<String, dynamic> theirs) =>
      only(unsent(theirs)).copyWith(base: theirs);

  FieldEdit withWholeGroups(
    Iterable<String> conflicts,
    List<Set<String>> groups,
  ) => copyWith(
    ours: {
      for (final group in groups)
        if (group.any(conflicts.contains))
          for (final f in group)
            if (base?.containsKey(f) ?? false) f: base![f],
      ...ours,
    },
  );

  List<String> unsent(Map<String, dynamic> theirs) =>
      dirtyFields(theirs, ours).toList();

  List<String> conflictsWith(
    Map<String, dynamic> theirs,
    List<Set<String>> groups,
  ) => base == null
      ? unsent(theirs)
      : rebaseMerge(base, ours, theirs, groups: groups);

  FieldEdit? withoutOlder(
    FieldEdit saved, {
    Map<String, dynamic>? seen,
    bool orSame = false,
  }) {
    final changed = saved.base == null && seen != null
        ? dirtyFields(seen, saved.ours)
        : saved.ours.keys.toSet();
    final settled = {
      for (final f in ours.keys)
        if (changed.contains(f) &&
            (entered[f]! < saved.entered[f]! ||
                orSame && entered[f] == saved.entered[f]))
          f,
    };
    if (settled.isEmpty) return null;
    return without(settled).copyWith(
      base: base == null
          ? null
          : {...base!, for (final f in settled) f: saved.ours[f]},
    );
  }

  FieldEdit? afterRejected(FieldEdit rejected) {
    final before = rejected.base;
    final undone = ownBase.where(rejected.ours.containsKey).toSet();
    if (before == null || base == null || undone.isEmpty) return null;
    return copyWith(
      base: {...base!, for (final f in undone) f: before[f]},
      ownBase: ownBase.difference(undone.difference(rejected.ownBase)),
    ).changedOnly();
  }

  Map<String, dynamic> _wireFields() => {
    for (final e in ours.entries) wire[e.key] ?? e.key: e.value,
  };

  QueuedMutation toMutation(
    QueuedMutation like,
    OfflineRebaseSpec rebase, {
    String? id,
    int? version,
  }) {
    final expected = version ?? like.expectedVersion;
    final wire = _wireFields();
    return QueuedMutation(
      id: id ?? like.id,
      method: like.method,
      path: like.path,
      query: like.query,
      body: {...wire, _version: ?expected},
      type: like.type,
      cacheKey: like.cacheKey,
      args: {
        ...rebase.argsWith(like.args, fields: ours, wire: wire),
        if (like.args.containsKey(_version)) _version: expected,
      },
      createdAt: like.createdAt,
      base: base,
      entered: entered,
    );
  }
}

List<FieldEdit> queuedEdits(
  Iterable<QueuedMutation> mutations,
  OfflineRebaseSpec rebase,
) {
  final pending = <String, dynamic>{};
  final edits = <FieldEdit>[];
  for (final m in mutations) {
    final edit = FieldEdit.of(m, rebase);
    final base = m.base ?? const <String, dynamic>{};
    final own = pending.keys.toSet().difference(dirtyFields(base, pending));
    edits.add(edit.copyWith(ownBase: own));
    pending.addAll(edit.ours);
  }
  return edits;
}

FieldEdit _withoutUntouched(FieldEdit edit, List<FieldEdit> others) =>
    edit.base != null
    ? edit
    : edit.without([
        for (final f in edit.ours.keys)
          if (others.any(
            (o) =>
                (o.base?.containsKey(f) ?? false) &&
                !o.ownBase.contains(f) &&
                dirtyFields(o.base, {f: edit.ours[f]}).isEmpty,
          ))
            f,
      ]);

FieldEdit combineEdits(Iterable<FieldEdit> edits) {
  final given = edits.toList();
  final all = [for (final e in given) _withoutUntouched(e, given)];
  final ours = <String, dynamic>{};
  final entered = <String, int>{};
  final base = <String, dynamic>{};
  final fields = {
    for (final e in all) ...{...e.ours.keys, ...?e.base?.keys},
  };
  for (final f in fields) {
    final editing = all.where((e) => e.ours.containsKey(f)).toList();
    final history = editing.isEmpty ? all : editing;
    int at(FieldEdit e) => e.entered[f] ?? e.latest;
    final order = List.generate(history.length, (i) => i)
      ..sort((a, b) {
        final byTime = at(history[a]).compareTo(at(history[b]));
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    for (final e in order.map((i) => history[i])) {
      if (e.ours.containsKey(f)) {
        ours[f] = e.ours[f];
        entered[f] = e.entered[f]!;
      }
      final seen = e.base;
      if (seen == null || !seen.containsKey(f)) continue;
      if (!base.containsKey(f) || !e.ownBase.contains(f)) base[f] = seen[f];
    }
  }
  final known = all.any((e) => e.base != null) ? base : null;
  return FieldEdit(
    ours: {
      for (final f in ours.keys)
        if (known == null ||
            !known.containsKey(f) ||
            dirtyFields(known, {f: ours[f]}).isNotEmpty)
          f: ours[f],
    },
    base: known,
    entered: entered,
    wire: {for (final e in all) ...e.wire},
  ).copyWith();
}

List<String> combinedConflicts(
  FieldEdit combined,
  Iterable<FieldEdit> edits,
  Map<String, dynamic> theirs,
  List<Set<String>> groups, {
  Set<String> asked = const {},
}) {
  final unsent = combined.unsent(theirs);
  final found = {
    ...combined.conflictsWith(theirs, groups),
    ...asked.where(unsent.contains),
    for (final e in edits)
      if (e.base case final base?)
        ...e
            .only(e.ours.keys.where((f) => combined.entered[f] == e.entered[f]))
            .copyWith(
              base: {
                ...base,
                for (final f in e.ownBase) f: combined.base?[f] ?? theirs[f],
              },
            )
            .conflictsWith(theirs, groups),
  };
  return {
    ...found,
    for (final group in groups)
      if (group.any(found.contains)) ...group.where(theirs.containsKey),
  }.toList();
}
