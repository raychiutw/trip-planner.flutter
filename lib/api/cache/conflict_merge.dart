import 'dart:math';

import 'cache_store.dart';
import 'offline_op.dart';
import 'rebase_merge.dart';

const _version = 'expectedVersion';

/// 一筆資料的一次離線修改：只含改到的欄位、當時看到的雲端內容與輸入時間。
class FieldEdit {
  /// [ours] 只放改到的欄位，[entered] 是各欄位的輸入時間（微秒）。
  const FieldEdit({
    required this.ours,
    required this.base,
    required this.entered,
    this.wire = const {},
    this.baseFromOwnEdits = const {},
  });

  factory FieldEdit._changed({
    required Map<String, dynamic> ours,
    required Map<String, dynamic>? base,
    required Map<String, int>? entered,
    required String createdAt,
    required Object? body,
  }) {
    final changed = {
      ...dirtyFields(base, ours),
      if (base != null && entered != null)
        for (final f in ours.keys)
          if (!base.containsKey(f) && entered.containsKey(f)) f,
    };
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

  /// 由佇列裡的修改取出。
  factory FieldEdit.of(QueuedMutation m, OfflineRebaseSpec rebase) =>
      FieldEdit._changed(
        ours: rebase.ours(m.args),
        base: m.base,
        entered: m.entered,
        createdAt: m.createdAt,
        body: m.body,
      );

  /// 由衝突紀錄取出。
  factory FieldEdit.ofConflict(ConflictRecord c) => FieldEdit._changed(
    ours: c.ours,
    base: c.base,
    entered: c.entered,
    createdAt: c.createdAt,
    body: c.body,
  );

  /// 改到的欄位與新值。
  final Map<String, dynamic> ours;

  /// 修改時看到的內容；null 表示不知道。
  final Map<String, dynamic>? base;

  /// 各欄位的輸入時間（微秒）。
  final Map<String, int> entered;

  /// 欄位在送出內容裡的名稱。
  final Map<String, String> wire;

  /// [base] 裡其實是自己前一筆待送修改的欄位，不算看過雲端內容。
  final Set<String> baseFromOwnEdits;

  /// 最晚的輸入時間。
  int get latest => entered.values.fold(0, max);

  /// 換掉部分內容；沒有輸入時間的欄位記為 0，不會被當成較新的輸入。
  FieldEdit copyWith({
    Map<String, dynamic>? ours,
    Map<String, dynamic>? base,
    Set<String>? baseFromOwnEdits,
  }) {
    final next = ours ?? this.ours;
    return FieldEdit(
      ours: next,
      base: base ?? this.base,
      entered: {for (final f in next.keys) f: entered[f] ?? 0},
      wire: wire,
      baseFromOwnEdits: baseFromOwnEdits ?? this.baseFromOwnEdits,
    );
  }

  /// 只留 [fields]。
  FieldEdit only(Iterable<String> fields) => copyWith(
    ours: {
      for (final f in fields)
        if (ours.containsKey(f)) f: ours[f],
    },
  );

  /// 去掉 [fields]。
  FieldEdit without(Iterable<String> fields) =>
      only(ours.keys.where((f) => !fields.contains(f)));

  /// 只留和 [base] 不同的欄位。
  FieldEdit changedOnly() => only(dirtyFields(base, ours));

  /// 以雲端內容 [theirs] 為底，只留還需要送出的欄位。
  FieldEdit ontoCloud(Map<String, dynamic> theirs) =>
      only(unsent(theirs)).copyWith(base: theirs);

  /// 衝突的欄位組補成整組，沒改到的用當時看到的值。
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

  /// 和 [theirs] 不同、還需要送出的欄位。
  List<String> unsent(Map<String, dynamic> theirs) =>
      dirtyFields(theirs, ours).toList();

  /// 和 [theirs] 衝突的欄位；不知道 [base] 時，不同就算衝突。
  List<String> conflictsWith(
    Map<String, dynamic> theirs,
    List<Set<String>> groups,
  ) {
    final base = this.base;
    if (base == null) return unsent(theirs);
    return {
      ...rebaseMerge(base, ours, theirs, groups: groups),
      ...unsent(theirs).where((f) => !base.containsKey(f)),
    }.toList();
  }

  /// 去掉已被 [saved] 較新的值取代的欄位；沒有變動時回傳 null。
  FieldEdit? withoutSettledBy(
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

  /// 前一筆 [rejected] 沒存進去時，把底還原成它之前的內容；沒有變動時回傳 null。
  FieldEdit? afterRejected(FieldEdit rejected) {
    final before = rejected.base;
    final unsaved = {
      for (final f in baseFromOwnEdits)
        if (rejected.ours.containsKey(f) &&
            sameValue(rejected.ours[f], base?[f]))
          f,
    };
    if (before == null || base == null || unsaved.isEmpty) return null;
    return copyWith(
      base: {...base!, for (final f in unsaved) f: before[f]},
      baseFromOwnEdits: baseFromOwnEdits.difference(
        unsaved.difference(rejected.baseFromOwnEdits),
      ),
    ).changedOnly();
  }

  bool _enteredBefore(
    FieldEdit other,
    String field, {
    required bool listedBefore,
  }) {
    final at = entered[field];
    if (at == null) return false;
    final later = other.latest;
    return at < later || at == later && listedBefore;
  }

  Map<String, dynamic> _wireFields() => {
    for (final e in ours.entries) wire[e.key] ?? e.key: e.value,
  };

  /// 組回可送出的佇列操作，其餘資訊沿用 [like]。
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

/// 標出 [edits] 裡哪些底其實是自己先前輸入的值；以輸入時間為準，與排列順序無關。
List<FieldEdit> markOwnBases(Iterable<FieldEdit> edits) {
  final all = edits.toList();
  return [
    for (final (i, edit) in all.indexed)
      edit.copyWith(
        baseFromOwnEdits: {
          for (final f in edit.base?.keys ?? const <String>[])
            if (all.indexed.any(
              (other) =>
                  other.$1 != i &&
                  other.$2._enteredBefore(
                    edit,
                    f,
                    listedBefore: other.$1 < i,
                  ) &&
                  sameValue(other.$2.ours[f], edit.base![f]),
            ))
              f,
        },
      ),
  ];
}

/// 多次修改合成一次，每欄以最晚輸入的為準。
FieldEdit combineEdits(Iterable<FieldEdit> edits) {
  final all = edits.toList();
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
      if (seen == null && e.ours.containsKey(f)) base.remove(f);
      if (seen == null || !seen.containsKey(f)) continue;
      if (!base.containsKey(f) || !e.baseFromOwnEdits.contains(f))
        base[f] = seen[f];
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

/// 合成後和雲端衝突的欄位；[asked] 是已經問過、還沒選的欄位。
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
                for (final f in e.baseFromOwnEdits)
                  f: combined.base?[f] ?? theirs[f],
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
