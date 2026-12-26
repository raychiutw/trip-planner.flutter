/// 三方 merge: 回傳 ours 改過且與 theirs 真衝突的欄位名。
/// 空 list = 可自動 rebase；base == null 時視為無衝突。
library;

List<String> rebaseMerge(
  Map<String, dynamic>? base,
  Map<String, dynamic> ours,
  Map<String, dynamic> theirs, {
  List<Set<String>> groups = const [],
}) {
  if (base == null) return const [];
  final conflicts = <String>[];
  final grouped = {for (final group in groups) ...group};
  for (final group in groups) {
    if (_groupConflicts(group, base, ours, theirs)) {
      conflicts.addAll(
        group.where(
          (field) =>
              ours.containsKey(field) ||
              theirs.containsKey(field) ||
              base.containsKey(field),
        ),
      );
    }
  }
  for (final field in ours.keys) {
    if (grouped.contains(field)) continue;
    final before = base[field];
    final current = ours[field];
    if (sameValue(current, before)) continue;
    final latest = theirs[field];
    if (sameValue(before, latest) || sameValue(current, latest)) continue;
    conflicts.add(field);
  }
  return conflicts;
}

bool _groupConflicts(
  Set<String> group,
  Map<String, dynamic> base,
  Map<String, dynamic> ours,
  Map<String, dynamic> theirs,
) {
  Map<String, Object?> view(Map<String, dynamic> side) => {
    for (final field in group)
      field: side.containsKey(field) ? side[field] : base[field],
  };
  final before = view(base);
  final current = view(ours);
  final latest = view(theirs);
  return !sameValue(current, before) &&
      !sameValue(latest, before) &&
      !sameValue(current, latest);
}

/// 使用者實際改過的欄位；base == null 時全部視為 dirty。
Set<String> dirtyFields(Map<String, dynamic>? base, Map<String, dynamic> ours) {
  if (base == null) return ours.keys.toSet();
  return {
    for (final field in ours.keys)
      if (!sameValue(ours[field], base[field])) field,
  };
}

/// 把沒存成的 [ours] 重新套到目前的雲端內容 [current]：[mine] 是要帶入的欄位，沒改的
/// 欄位不在裡面；[clashes] 是雙方都改過的欄位，同組的補成整組。不知道 [base] 時，不同就算
/// 雙方都改過。
({Map<String, dynamic> mine, Set<String> clashes}) reapplyFields({
  required Map<String, dynamic>? base,
  required Map<String, dynamic> ours,
  required Map<String, dynamic> current,
  List<Set<String>> groups = const [],
}) {
  final mine = {for (final f in dirtyFields(base, ours)) f: ours[f]};
  if (base == null) return (mine: mine, clashes: dirtyFields(current, mine));
  final conflicts = rebaseMerge(base, mine, current, groups: groups).toSet();
  for (final f in conflicts) {
    if (!mine.containsKey(f) && base.containsKey(f)) mine[f] = base[f];
  }
  return (
    mine: mine,
    clashes: dirtyFields(current, mine).intersection(conflicts),
  );
}

/// 深層比較兩個 JSON 值；數字不分整數與小數，Map 不分順序。
bool sameValue(Object? a, Object? b) {
  if (a is num && b is num) return a.toDouble() == b.toDouble();
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !sameValue(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

/// 送出欄位名（snake_case）轉成回應欄位名（camelCase）；已是 camelCase 的不變。
String snakeToCamel(String s) {
  final parts = s.split('_');
  if (parts.length == 1) return s;
  return parts.first +
      parts
          .skip(1)
          .map((p) => p.isEmpty ? '' : p[0].toUpperCase() + p.substring(1))
          .join();
}
