/// 有內容存進雲端之後的收尾：佇列與衝突區裡同一筆較舊的內容不再需要送出或詢問。
library;

import 'cache_store.dart';
import 'conflict_merge.dart';
import 'offline_op.dart';
import 'offline_queue.dart';

/// 依剛存好的內容更新同一筆的後續修改與衝突。
class SavedEdits {
  /// 可合併的欄位由 [registry] 宣告。
  const SavedEdits(this._registry);

  final OfflineOpRegistry _registry;

  /// 佇列裡的 [m] 存好了；回傳後面是否還有同一筆的操作。
  Future<bool> fromQueue(
    LockedQueue queue,
    QueuedMutation m,
    Object? response,
  ) async {
    if (m.method == 'DELETE') {
      await deleted(queue, m.path);
      return false;
    }
    final version = response is Map
        ? (response['version'] as num?)?.toInt()
        : null;
    final sent = m.expectedVersion;
    final later = await queue.after(m);
    if (m.method == 'PUT') await clearRejected(queue, m.path, 'PUT');
    final rebase = _registry[m.type]?.rebase;
    if (rebase != null) {
      final saved = FieldEdit.of(m, rebase);
      for (final q in later) {
        var next = _stillUnsaved(q, saved);
        if (next == null) {
          await queue.drop([q]);
          continue;
        }
        if (version != null && sent != null && next.expectedVersion == sent) {
          next = next.withExpectedVersion(version);
        }
        if (!identical(next, q)) await queue.replace(next);
      }
      await _settleConflicts(queue, m.path, saved);
    }
    await queue.drop([m]);
    return later.isNotEmpty;
  }

  /// 沒經過佇列、連線直接送出的 [m] 存好了。
  Future<void> direct(LockedQueue queue, QueuedMutation m) async {
    if (m.method == 'PUT') return clearRejected(queue, m.path, 'PUT');
    final rebase = _registry[m.type]?.rebase;
    if (rebase != null) {
      await _settleConflicts(queue, m.path, FieldEdit.of(m, rebase));
    }
  }

  /// 那筆已刪除：移除它的衝突與還沒送出的修改。
  Future<void> deleted(LockedQueue queue, String path) async {
    await queue.removeConflicts(await queue.conflictsAt(path));
    await queue.drop([
      for (final q in await queue.mutations())
        if (q.path == path && q.method != 'POST') q,
    ]);
  }

  /// 使用者修正 [seen] 後另外存好了；之後才併進來的修改留著。
  Future<void> corrected(LockedQueue queue, ConflictRecord seen) async {
    final now = await queue.current(seen);
    if (now == null) return;
    final rebase = _registry[now.type]?.rebase;
    if (rebase == null || now.sameContent(seen)) {
      return queue.removeConflicts([now]);
    }
    await _settleConflict(queue, now, FieldEdit.ofConflict(seen), rebase);
  }

  /// 移除這筆以 [method] 送出而被拒絕的紀錄。
  Future<void> clearRejected(
    LockedQueue queue,
    String path,
    String method,
  ) async => queue.removeConflicts([
    for (final c in await queue.conflictsAt(path))
      if (c.kind == ConflictKind.rejected && c.method == method) c,
  ]);

  QueuedMutation? _stillUnsaved(QueuedMutation m, FieldEdit saved) {
    if (m.editToRestore case final edit?) {
      final left = _withoutSettled(edit, saved, orSame: true);
      return m.copyWith(editToRestore: () => left);
    }
    return _withoutSettled(m, saved);
  }

  QueuedMutation? _withoutSettled(
    QueuedMutation m,
    FieldEdit saved, {
    bool orSame = false,
  }) {
    final rebase = _registry[m.type]?.rebase;
    if (rebase == null) return m;
    final left = FieldEdit.of(
      m,
      rebase,
    ).withoutSettledBy(saved, orSame: orSame);
    if (left == null) return m;
    return left.ours.isEmpty ? null : left.toMutation(m, rebase);
  }

  Future<void> _settleConflicts(
    LockedQueue queue,
    String path,
    FieldEdit saved,
  ) async {
    for (final c in await queue.conflictsAt(path)) {
      final rebase = _registry[c.type]?.rebase;
      if (c.editToRestore case final edit?) {
        final left = _withoutSettled(edit, saved, orSame: true);
        await queue.saveConflict(
          c.copyWith(editToRestore: () => left),
          replacing: [c],
        );
      } else if (rebase != null) {
        await _settleConflict(
          queue,
          c,
          saved,
          rebase,
          seen: c.kind == ConflictKind.stale ? c.theirs : c.base,
        );
      }
    }
  }

  Future<void> _settleConflict(
    LockedQueue queue,
    ConflictRecord c,
    FieldEdit saved,
    OfflineRebaseSpec rebase, {
    Map<String, dynamic>? seen,
  }) async {
    final left = FieldEdit.ofConflict(
      c,
    ).withoutSettledBy(saved, seen: seen, orSame: true);
    if (left == null) return;
    if (left.ours.isEmpty) return queue.removeConflicts([c]);
    final edit = left.toMutation(c.toMutation(), rebase);
    if (c.kind == ConflictKind.rejected) {
      return queue.saveConflict(
        ConflictRecord.of(
          edit,
          ours: rebase.ours(edit.args),
          kind: c.kind,
          errorCode: c.errorCode,
          reason: c.reason,
        ),
        replacing: [c],
      );
    }
    final theirs = {
      ...c.theirs,
      for (final f in c.ours.keys)
        if (!left.ours.containsKey(f) && saved.ours.containsKey(f))
          f: saved.ours[f],
    };
    final conflicts = left.conflictsWith(theirs, rebase.fieldGroups);
    if (conflicts.isEmpty) {
      await queue.requeue(
        left
            .ontoCloud(theirs)
            .toMutation(c.toMutation(), rebase, version: c.newVersion),
      );
      return queue.removeConflicts([c]);
    }
    await queue.saveConflict(
      ConflictRecord.of(
        edit,
        ours: rebase.ours(edit.args),
        kind: c.kind,
        theirs: theirs,
        newVersion: c.newVersion,
        conflictFields: conflicts,
      ),
      replacing: [c],
    );
  }
}
