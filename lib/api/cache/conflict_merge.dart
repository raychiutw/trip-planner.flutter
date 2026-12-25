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
  });

  factory FieldEdit._changed({
    required Map<String, dynamic> ours,
    required Map<String, dynamic>? base,
    required Map<String, int>? entered,
    required String createdAt,
    required Object? body,
  }) {
    final changed = entered == null
        ? dirtyFields(base, ours)
        : ours.keys.where(entered.containsKey).toList();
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

  /// 修改時的雲端內容，不含自己還沒送出的修改；null 或缺少的欄位表示不知道。
  final Map<String, dynamic>? base;

  /// 各欄位的輸入時間（微秒）。
  final Map<String, int> entered;

  /// 欄位在送出內容裡的名稱。
  final Map<String, String> wire;

  /// 最晚的輸入時間。
  int get latest => entered.values.fold(0, max);

  /// 換掉部分內容；沒有輸入時間的欄位記為 0，不會被當成較新的輸入。
  FieldEdit copyWith({Map<String, dynamic>? ours, Map<String, dynamic>? base}) {
    final next = ours ?? this.ours;
    return FieldEdit(
      ours: next,
      base: base ?? this.base,
      entered: {for (final f in next.keys) f: entered[f] ?? 0},
      wire: wire,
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
  FieldEdit changedOnly() => only(
    ours.keys.where(
      (f) => !(base?.containsKey(f) ?? false) || !sameValue(ours[f], base![f]),
    ),
  );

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

  /// 去掉已被 [saved] 較新的值取代的欄位，[groups] 裡整組都較舊時一起去掉；沒有變動時
  /// 回傳 null。
  FieldEdit? withoutSettledBy(
    FieldEdit saved, {
    Map<String, dynamic>? seen,
    bool orSame = false,
    List<Set<String>> groups = const [],
  }) {
    final changed = saved.base == null && seen != null
        ? dirtyFields(seen, saved.ours)
        : saved.ours.keys.toSet();
    bool replaced(Iterable<String> older, String by) =>
        changed.contains(by) &&
        older.every(
          (f) =>
              entered[f]! < saved.entered[by]! ||
              orSame && entered[f] == saved.entered[by],
        );
    final settled = {
      for (final f in ours.keys)
        if (replaced([f], f) ||
            groups.any(
              (g) =>
                  g.contains(f) &&
                  g.any((by) => replaced(ours.keys.where(g.contains), by)),
            ))
          f,
    };
    return settled.isEmpty ? null : without(settled).afterSaved(saved);
  }

  /// [saved] 已經是雲端的內容；它的欄位改以存好的值為底。
  FieldEdit afterSaved(FieldEdit saved) =>
      base == null ? this : copyWith(base: {...base!, ...saved.ours});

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

/// 換成雲端內容當底：[base] 裡被 [unsent]（依輸入順序）蓋住的欄位，改用最早那筆的底；
/// 那筆也不知道時就去掉。
Map<String, dynamic>? cloudBase(
  Map<String, dynamic>? base,
  Iterable<FieldEdit> unsent,
) {
  if (base == null) return null;
  final hidden = <String, FieldEdit>{
    for (final e in unsent.toList().reversed)
      for (final f in e.ours.keys) f: e,
  };
  return {
    for (final f in base.keys)
      if (hidden[f] case final e?) ...{
        if (e.base?.containsKey(f) ?? false) f: e.base![f],
      } else
        f: base[f],
  };
}

/// 多次修改合成一次，每欄的值與底都以最晚輸入的為準；沒改到的欄位，底以改到同一組
/// [groups] 的為準。改回原值的欄位不必送出；
/// [asked] 是還沒看過雲端內容的欄位，仍要留著，底視為未知。
FieldEdit combineEdits(
  Iterable<FieldEdit> edits, {
  List<Set<String>> groups = const [],
  Set<String> asked = const {},
}) {
  final all = edits.toList();
  final ours = <String, dynamic>{};
  final entered = <String, int>{};
  final base = <String, dynamic>{};
  final fields = {
    for (final e in all) ...{...e.ours.keys, ...?e.base?.keys},
  };
  for (final f in fields) {
    final together = {
      for (final group in groups)
        if (group.contains(f)) ...group,
    };
    int at(FieldEdit e) => e.entered[f] ?? e.latest;
    final last =
        [
              all.where((e) => e.ours.containsKey(f)),
              all.where((e) => e.ours.keys.any(together.contains)),
              all,
            ]
            .firstWhere((edits) => edits.isNotEmpty)
            .reduce((a, b) => at(b) >= at(a) ? b : a);
    if (last.ours.containsKey(f)) {
      ours[f] = last.ours[f];
      entered[f] = last.entered[f]!;
    }
    if (last.base?.containsKey(f) ?? false) base[f] = last.base![f];
  }
  base.removeWhere(
    (f, value) => asked.contains(f) && sameValue(ours[f], value),
  );
  final combined = FieldEdit(
    ours: ours,
    base: all.any((e) => e.base != null) ? base : null,
    entered: entered,
    wire: {for (final e in all) ...e.wire},
  );
  return combined.changedOnly();
}

/// 合成後和雲端衝突的欄位；[asked] 是已經問過、還沒選的欄位。
List<String> combinedConflicts(
  FieldEdit combined,
  Map<String, dynamic> theirs,
  List<Set<String>> groups, {
  Set<String> asked = const {},
}) {
  final unsent = combined.unsent(theirs);
  final found = {
    ...combined.conflictsWith(theirs, groups),
    ...asked.where(unsent.contains),
  };
  return {
    ...found,
    for (final group in groups)
      if (group.any(found.contains)) ...group.where(theirs.containsKey),
  }.toList();
}
