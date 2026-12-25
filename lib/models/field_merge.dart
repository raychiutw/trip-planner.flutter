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
    if (_same(current, before)) continue;
    final latest = theirs[field];
    if (_same(before, latest) || _same(current, latest)) continue;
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
  return !_same(current, before) &&
      !_same(latest, before) &&
      !_same(current, latest);
}

/// 使用者實際改過的欄位；base == null 時全部視為 dirty。
Set<String> dirtyFields(Map<String, dynamic>? base, Map<String, dynamic> ours) {
  if (base == null) return ours.keys.toSet();
  return {
    for (final field in ours.keys)
      if (!_same(ours[field], base[field])) field,
  };
}

bool _same(Object? a, Object? b) {
  if (a is num && b is num) return a.toDouble() == b.toDouble();
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_same(a[key], b[key])) return false;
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
