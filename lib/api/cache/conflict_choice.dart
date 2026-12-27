/// 使用者在衝突區的選擇，換算成要重新送出的操作；純函式，不碰佇列。
library;

import 'cache_store.dart';
import 'conflict_merge.dart';
import 'offline_op.dart';

/// 選「你的」：衝突的欄位組整組用我的，並改帶看過的雲端版本。
QueuedMutation? keepOurs(ConflictRecord c, OfflineRebaseSpec? rebase) {
  if (c.kind == ConflictKind.deleteStale) {
    return c.toMutation().copyWith(
      query: {'expectedVersion': c.newVersion},
      args: {...c.args, 'expectedVersion': c.newVersion},
      base: c.base == null ? null : c.theirs,
      editToRestore: () => c.editToRestore,
    );
  }
  if (c.kind == ConflictKind.rejected || rebase == null) return c.toMutation();
  return _ontoTheirs(
    c,
    FieldEdit.ofConflict(
      c,
    ).withWholeGroups(c.conflictFields, rebase.fieldGroups),
    rebase,
  );
}

/// 選「對方的」：衝突的欄位放棄，其餘照樣送出；刪除衝突改送待恢復的修改。
QueuedMutation? mergeTheirs(ConflictRecord c, OfflineRebaseSpec? rebase) {
  if (c.editToRestore case final edit?) return edit;
  if (c.kind != ConflictKind.stale || rebase == null || c.base == null) {
    return null;
  }
  return _ontoTheirs(
    c,
    FieldEdit.ofConflict(c).without(c.conflictFields),
    rebase,
  );
}

QueuedMutation? _ontoTheirs(
  ConflictRecord c,
  FieldEdit edit,
  OfflineRebaseSpec rebase,
) {
  final chosen = edit.ontoCloud(c.theirs);
  return chosen.ours.isEmpty
      ? null
      : chosen.toMutation(c.toMutation(), rebase, version: c.newVersion);
}
