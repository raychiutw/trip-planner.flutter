/// 有內容存進雲端之後的收尾：佇列與衝突區裡同一筆較舊的內容不再需要送出或詢問。
library;

import 'cache_store.dart';
import 'conflict_merge.dart';
import 'offline_op.dart';
import 'offline_queue.dart';
import 'rebase_merge.dart' show sameValue;

/// 沒有採用的較早輸入：是哪一筆 [conflict] 的哪些 [fields]。
typedef NotAdopted = ({ConflictRecord conflict, List<String> fields});

/// 依剛存好的內容更新同一筆的後續修改與衝突。
class SavedEdits {
  /// 可合併的欄位由 [registry] 宣告。
  const SavedEdits(this._registry, {this.onNotAdopted});

  final OfflineOpRegistry _registry;

  /// 較早的衝突因後來的存檔收掉時，回報同組裡沒再輸入、又和存好的不同的欄位。
  final void Function(NotAdopted dropped)? onNotAdopted;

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
    if (m.method == 'POST') {
      final renamed = await _useServerId(queue, m, response, version);
      await queue.drop([m]);
      return renamed;
    }
    final later = await queue.after(m);
    if (m.method == 'PUT') await clearRejected(queue, m.path, 'PUT');
    final rebase = _registry[m.type]?.rebase;
    if (rebase != null) {
      final saved = FieldEdit.of(m, rebase);
      for (final q in later) {
        final unseen = _unseenGroups(q, saved, rebase);
        var next = _stillUnsaved(q, saved.without(unseen));
        if (next == null) {
          await queue.drop([q]);
          continue;
        }
        if (unseen.isNotEmpty) {
          await queue.replace(next);
          continue;
        }
        if (version != null && sent != null && next.expectedVersion == sent) {
          next = next.withExpectedVersion(version);
        }
        if (!identical(next, q)) await queue.replace(next);
      }
      await _settleConflicts(queue, m.path, saved, isMySave: true);
    }
    await queue.drop([m]);
    return later.isNotEmpty;
  }

  /// 新增的 [m] 存好了：後面以臨時編號改或刪同一筆的，換成伺服器給的編號與版本。
  Future<bool> _useServerId(
    LockedQueue queue,
    QueuedMutation m,
    Object? response,
    int? version,
  ) async {
    final id = response is Map ? response['id'] : null;
    final tempId = m.args['tempId'];
    if (id is! num || tempId == null) return false;
    var renamed = false;
    for (final q in await queue.mutations()) {
      final key = _registry[q.type]?.rowIdKey;
      if (key == null || q.args[key] != tempId) continue;
      final next = q.copyWith(
        path: q.path.replaceFirst(RegExp(r'[^/]+$'), '${id.toInt()}'),
        args: {...q.args, key: id.toInt()},
      );
      await queue.replace(
        version == null || next.expectedVersion == null
            ? next
            : next.withExpectedVersion(version),
      );
      renamed = true;
    }
    return renamed;
  }

  /// 沒經過佇列、連線直接送出的 [m] 存好了。
  Future<void> direct(LockedQueue queue, QueuedMutation m) async {
    if (m.method == 'PUT') return clearRejected(queue, m.path, 'PUT');
    final rebase = _registry[m.type]?.rebase;
    if (rebase != null) {
      await _settleConflicts(
        queue,
        m.path,
        FieldEdit.of(m, rebase),
        isMySave: true,
      );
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

  /// 使用者看過 [c] 的對方內容後仍用自己的：還在等的修改改以對方的為底，已經和對方相同的
  /// 欄位也不用再問。
  Future<void> keptMine(LockedQueue queue, ConflictRecord c) async {
    final rebase = _registry[c.type]?.rebase;
    if (rebase == null || c.kind != ConflictKind.stale) return;
    final mine = FieldEdit.ofConflict(c).copyWith(base: c.theirs);
    final seen = mine.copyWith(
      ours: {
        for (final f in c.conflictFields)
          if (c.theirs.containsKey(f)) f: c.theirs[f],
      },
    );
    for (final q in await queue.mutations()) {
      if (q.path != c.path || q.method != 'PATCH') continue;
      final edit = FieldEdit.of(q, rebase);
      if ((edit.version ?? 0) >= (c.newVersion ?? 0)) continue;
      await queue.replace(
        edit
            .afterSaved(seen)
            .copyWith(isMixed: edit.isMixed || !_isOnTheirs(edit, c, rebase))
            .toMutation(q, rebase),
      );
    }
    await sameAsCloud(
      queue,
      c.toMutation(),
      mine.without(mine.unsent(c.theirs)),
      c.theirs,
    );
  }

  /// [edit] 輸入時，畫面上同組的其他內容是否和 [c] 對方的相同；不同時單獨送出會拼出沒看過的
  /// 組合。
  bool _isOnTheirs(FieldEdit edit, ConflictRecord c, OfflineRebaseSpec rebase) {
    final shown = {...?edit.base, ...c.ours, ...edit.ours};
    return rebase.fieldGroups
        .where((g) => g.any(edit.ours.containsKey) && g.any(c.ours.containsKey))
        .expand((g) => g)
        .every(
          (f) => edit.ours.containsKey(f) || sameValue(shown[f], c.theirs[f]),
        );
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

  /// [saved] 存好的欄位組裡，之後的 [m] 也改到同一組、畫面上卻不是存好的內容；這些欄位要
  /// 重新比對。
  Set<String> _unseenGroups(
    QueuedMutation m,
    FieldEdit saved,
    OfflineRebaseSpec rebase,
  ) {
    if (m.method != 'PATCH') return const {};
    final edit = FieldEdit.of(m, rebase);
    bool isKnown(String f) =>
        edit.ours.containsKey(f) &&
            (edit.entered[f]! > saved.entered[f]! ||
                sameValue(edit.ours[f], saved.ours[f])) ||
        !edit.ours.containsKey(f) &&
            (edit.base?.containsKey(f) ?? false) &&
            sameValue(edit.base![f], saved.ours[f]);
    return {
      for (final group in rebase.fieldGroups)
        if (edit.ours.keys.any(
              (f) =>
                  group.contains(f) &&
                  edit.entered[f]! > (saved.entered[f] ?? 0),
            ) &&
            !saved.ours.keys.where(group.contains).every(isKnown))
          ...group,
    };
  }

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
    bool wholeGroups = true,
  }) {
    final rebase = _registry[m.type]?.rebase;
    if (rebase == null) return m;
    final edit = FieldEdit.of(m, rebase);
    final left =
        edit.withoutSettledBy(
          saved,
          orSame: orSame,
          groups: wholeGroups ? rebase.fieldGroups : const [],
        ) ??
        edit.afterSaved(saved);
    return left.ours.isEmpty ? null : left.toMutation(m, rebase);
  }

  /// [m] 的 [dropped] 欄位不必送出：同一筆的衝突與後面的操作去掉這些欄位較舊的輸入。改成和雲端 [theirs]
  /// 相同的等於存好了，同組的一起去掉；改回原值的不是。[except] 由呼叫的人另外處理。
  Future<void> sameAsCloud(
    LockedQueue queue,
    QueuedMutation m,
    FieldEdit dropped,
    Map<String, dynamic> theirs, {
    List<ConflictRecord> except = const [],
  }) async {
    final changed = dropped.changedOnly();
    final same = changed.without(changed.unsent(theirs)).ours.keys;
    final seen = dropped.copyWith(
      ours: {
        for (final f in dropped.ours.keys)
          if (theirs.containsKey(f)) f: theirs[f],
      },
      base: theirs,
    );
    for (final (settled, wholeGroups) in [
      (seen.only(same), true),
      (seen.without(same), false),
    ]) {
      for (final q in await queue.after(m)) {
        if (q.editToRestore case final edit?) {
          final left = _withoutSettled(
            edit,
            settled,
            orSame: true,
            wholeGroups: wholeGroups,
          );
          await queue.replace(q.copyWith(editToRestore: () => left));
          continue;
        }
        final rebase = _registry[q.type]?.rebase;
        if (q.method != 'PATCH' || rebase == null) continue;
        final left = FieldEdit.of(q, rebase).withoutSettledBy(
          settled,
          groups: wholeGroups ? rebase.fieldGroups : const [],
        );
        if (left == null) continue;
        left.ours.isEmpty
            ? await queue.drop([q])
            : await queue.replace(left.toMutation(q, rebase));
      }
      await _settleConflicts(
        queue,
        m.path,
        settled,
        wholeGroups: wholeGroups,
        except: except,
      );
    }
  }

  Future<void> _settleConflicts(
    LockedQueue queue,
    String path,
    FieldEdit saved, {
    bool wholeGroups = true,
    bool isMySave = false,
    List<ConflictRecord> except = const [],
  }) async {
    final skipped = {for (final c in except) c.id};
    for (final c in await queue.conflictsAt(path)) {
      if (skipped.contains(c.id)) continue;
      final rebase = _registry[c.type]?.rebase;
      if (c.editToRestore case final edit?) {
        final left = _withoutSettled(
          edit,
          saved,
          orSame: true,
          wholeGroups: wholeGroups,
        );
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
          wholeGroups: wholeGroups && c.kind == ConflictKind.stale,
          isMySave: isMySave,
        );
      }
    }
  }

  Future<void> _reportNotAdopted(
    LockedQueue queue,
    ConflictRecord c,
    FieldEdit left,
    FieldEdit saved,
    Map<String, dynamic>? seen,
  ) async {
    final retypedLater = {
      for (final q in await queue.mutations())
        if (q.path == c.path && q.method == 'PATCH')
          for (final MapEntry(key: f, value: at) in {...?q.entered}.entries)
            if (at > saved.latest) f,
    };
    final now = {...?seen, ...?saved.base, ...saved.ours};
    final retyped = saved.changedOnly().ours;
    final before = FieldEdit.ofConflict(c).changedOnly().ours;
    final fields = [
      for (final MapEntry(key: f, :value) in before.entries)
        if (!left.ours.containsKey(f) &&
            !retyped.containsKey(f) &&
            !retypedLater.contains(f) &&
            now.containsKey(f) &&
            !sameValue(value, now[f]))
          f,
    ];
    if (fields.isNotEmpty) onNotAdopted?.call((conflict: c, fields: fields));
  }

  Future<void> _settleConflict(
    LockedQueue queue,
    ConflictRecord c,
    FieldEdit saved,
    OfflineRebaseSpec rebase, {
    Map<String, dynamic>? seen,
    bool wholeGroups = false,
    bool isMySave = false,
  }) async {
    final left = FieldEdit.ofConflict(c).withoutSettledBy(
      saved,
      seen: seen,
      orSame: true,
      groups: wholeGroups ? rebase.fieldGroups : const [],
    );
    if (left == null) return;
    if (isMySave) await _reportNotAdopted(queue, c, left, saved, seen);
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
    final theirs = {...c.theirs, ...saved.ours};
    final conflicts = combinedConflicts(
      left,
      theirs,
      rebase.fieldGroups,
      asked: c.conflictFields.toSet(),
    );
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
