/// 沒存進雲端的修改要怎麼辦：重送、問使用者，或跟著後面的刪除保存。
library;

import 'dart:math';

import '../api_error.dart';
import 'cache_store.dart';
import 'conflict_merge.dart';
import 'flush_policy.dart' show permissionDenied;
import 'offline_op.dart';
import 'offline_queue.dart';
import 'saved_edits.dart';

/// 送出單筆的結果：已存好 / 進同步衝突 / 併進後面的刪除 / 同行程的留著等下次 /
/// 整輪停止。
enum Delivery { synced, conflict, merged, retryLater, stopped }

/// 處理被雲端版本擋下、被拒絕或已找不到的修改；同一筆的多次修改合成一次判斷。
class UnsavedEdits {
  /// [_saved] 用在比對後發現雲端已經是同樣內容時收尾。
  const UnsavedEdits(this._registry, this._saved);

  final OfflineOpRegistry _registry;
  final SavedEdits _saved;

  /// 送出前的 [m]：0.55.4 以前排入的版本可能是猜的，同一筆還有衝突或被拒絕的紀錄時改帶
  /// 當時看到的版本，讓伺服器擋下來重新比對。
  Future<QueuedMutation> withKnownVersion(
    LockedQueue queue,
    QueuedMutation m,
  ) async {
    final guessed = m.expectedVersion;
    if (m.entered != null || guessed == null) return m;
    final seen = [
      for (final c in await queue.conflictsAt(m.path))
        ?c.toMutation().expectedVersion,
    ];
    if (seen.isEmpty || seen.reduce(min) >= guessed) return m;
    final known = m.withExpectedVersion(seen.reduce(min));
    await queue.replace(known);
    return known;
  }

  /// 移除 [path] 的紀錄之前，先讓佇列裡猜的版本改帶紀錄裡看過的，移除後就無從得知。
  Future<void> keepKnownVersions(LockedQueue queue, String path) async {
    for (final m in await queue.mutations()) {
      if (m.path == path) await withKnownVersion(queue, m);
    }
  }

  /// [m] 沒存進去時，後面同一筆不能帶比它更新的版本，否則會蓋掉沒看過的內容。
  Future<void> holdVersion(LockedQueue queue, QueuedMutation m) async {
    final seen = m.expectedVersion;
    if (seen == null) return;
    for (final later in await queue.after(m)) {
      if ((later.expectedVersion ?? seen) > seen) {
        await queue.replace(later.withExpectedVersion(seen));
      }
    }
  }

  /// [m] 的版本過期：和重抓的 [fresh] 比對。`resend` 有值時要接著送出它。
  Future<({Delivery outcome, QueuedMutation? resend})> stale(
    LockedQueue queue,
    QueuedMutation m,
    Object? fresh,
    OfflineRebaseSpec rebase,
  ) async {
    final picked = rebase.pick(fresh, m.args);
    if (picked == null) {
      return (outcome: await _gone(queue, m, 'DATA_NOT_FOUND'), resend: null);
    }
    final version = (picked.remove('version') as num?)?.toInt();
    final edit = FieldEdit.of(m, rebase);
    final same = edit.without(edit.unsent(picked)).ours.keys;
    final editedAgain = _ownEdits(
      await _editsFrom(queue, m),
      rebase,
    ).skip(1).any((e) => same.any(e.ours.containsKey));
    if (version != null &&
        !editedAgain &&
        edit.conflictsWith(picked, rebase.fieldGroups).isEmpty) {
      return _resend(queue, m, edit, picked, version, rebase);
    }
    final row = await _gather(
      queue,
      m,
      rebase,
      (c) => c.kind == ConflictKind.stale,
    );
    if (await _attachToDeletion(queue, row)) {
      return (outcome: Delivery.merged, resend: null);
    }
    final theirs = <String, dynamic>{
      ...picked,
      for (final args in [
        ...row.edits.map((q) => q.args),
        ...row.conflicts.map((c) => c.args),
      ])
        ...?rebase.pick(fresh, args),
    }..remove('version');
    final combined = row.combined;
    final conflicts = combinedConflicts(
      combined,
      _ownEdits(row.edits, rebase),
      theirs,
      rebase.fieldGroups,
      asked: {
        for (final c in row.conflicts)
          if (FieldEdit.ofConflict(c) case final asked)
            for (final f in c.conflictFields)
              if (combined.entered[f] == asked.entered[f]) f,
      },
    );
    // newVersion 缺失(server row 無 version,異常)→ 無法安全重送(會送回舊
    // expectedVersion 造成永久 STALE livelock)→ 當衝突上報,交使用者處理。
    // 欄位可能都沒衝突(僅 version 異常),此時退而標記所有 ours 欄位。
    if (version == null && conflicts.isEmpty) {
      conflicts.addAll(combined.ours.keys);
    }
    if (version != null && conflicts.isEmpty) {
      final next = await _resend(queue, m, combined, theirs, version, rebase);
      await queue.removeConflicts(row.conflicts);
      await queue.drop(row.edits.skip(1).toList());
      return next;
    }
    final asked = combined
        .only({...conflicts, ...combined.unsent(theirs)})
        .toMutation(m, rebase);
    await queue.saveConflict(
      ConflictRecord.of(
        asked,
        ours: rebase.ours(asked.args),
        theirs: theirs,
        newVersion: version ?? 0,
        conflictFields: conflicts,
      ),
      replacing: row.conflicts,
    );
    await queue.drop(row.edits);
    return (outcome: Delivery.conflict, resend: null);
  }

  /// 宣告「被拒絕時入庫」的類型存進衝突待處理；刪除撞到 STALE 且回應附上
  /// 伺服器目前那筆時，存成「刪除與修改衝突」讓人選仍要刪除或保留對方的。沒有權限時
  /// 不分類型都入庫。
  Future<Delivery> rejected(
    LockedQueue queue,
    QueuedMutation m,
    ApiError e,
  ) async {
    final spec = _registry[m.type];
    final rebase = spec?.rebase;
    if (m.method == 'PATCH' && e.status == 404 && rebase != null) {
      return _gone(queue, m, e.code);
    }
    final inner = e.payload?['error'];
    final current = inner is Map ? inner['current'] : null;
    final reason = inner is Map ? inner['reason'] : null;
    if (m.method == 'DELETE' && e.code == 'STALE_ENTRY' && current is Map) {
      await _askBeforeDelete(queue, m, current.cast<String, dynamic>());
      return Delivery.conflict;
    }
    final dropped = [m];
    var kept = m;
    if (m.method == 'PUT') {
      final later = await queue.after(m);
      dropped.addAll(later);
      if (later.any((q) => q.method == 'DELETE')) {
        await queue.drop(dropped);
        return Delivery.merged;
      }
      kept = _withLaterFields(m, later);
    }
    if (spec != null && (spec.keepWhenRejected || e.code == permissionDenied)) {
      if (m.method == 'PUT' || m.method == 'DELETE') {
        await _saved.clearRejected(queue, m.path, m.method);
      }
      await queue.saveConflict(
        ConflictRecord.of(
          kept,
          ours: rebase?.ours(kept.args) ?? const {},
          kind: ConflictKind.rejected,
          errorCode: e.code,
          reason: reason is String ? reason : null,
        ),
      );
    }
    if (m.editToRestore case final edit?) await queue.requeue(edit);
    if (m.method == 'PATCH' && rebase != null) {
      await _rebaseLaterEdits(queue, m, rebase);
    }
    await queue.drop(dropped);
    return Delivery.conflict;
  }

  Future<({Delivery outcome, QueuedMutation? resend})> _resend(
    LockedQueue queue,
    QueuedMutation m,
    FieldEdit edit,
    Map<String, dynamic> theirs,
    int version,
    OfflineRebaseSpec rebase,
  ) async {
    final next = edit.ontoCloud(theirs).toMutation(m, rebase, version: version);
    await queue.replace(next);
    if (rebase.ours(next.args).isNotEmpty) {
      return (outcome: Delivery.synced, resend: next);
    }
    await _saved.fromQueue(queue, m, null);
    return (outcome: Delivery.synced, resend: null);
  }

  Future<Delivery> _gone(
    LockedQueue queue,
    QueuedMutation m,
    String errorCode,
  ) async {
    if (!(await queue.mutations()).any((q) => q.id == m.id)) {
      return Delivery.merged;
    }
    final rebase = _registry[m.type]!.rebase!;
    final row = await _gather(
      queue,
      m,
      rebase,
      (c) => c.kind == ConflictKind.stale || c.errorCode == errorCode,
    );
    if (row.deletion case final deletion?) {
      await _moveInto(queue, deletion, row);
      return Delivery.merged;
    }
    if (row.combined.ours.isEmpty) {
      await queue.removeConflicts(row.conflicts);
    } else {
      final kept = row.combined.toMutation(m, rebase);
      await queue.saveConflict(
        ConflictRecord.of(
          kept,
          ours: rebase.ours(kept.args),
          kind: ConflictKind.rejected,
          errorCode: errorCode,
        ),
        replacing: row.conflicts,
      );
    }
    await queue.drop(row.edits);
    return Delivery.conflict;
  }

  Future<List<QueuedMutation>> _editsFrom(
    LockedQueue queue,
    QueuedMutation m,
  ) async => [
    m,
    ...(await queue.after(m)).takeWhile((q) => q.method == 'PATCH'),
  ];

  Future<_RowEdits> _gather(
    LockedQueue queue,
    QueuedMutation m,
    OfflineRebaseSpec rebase,
    bool Function(ConflictRecord) include,
  ) async {
    final edits = await _editsFrom(queue, m);
    final conflicts = [
      for (final c in await queue.conflictsAt(m.path))
        if (c.method == 'PATCH' && include(c)) c,
    ];
    return _RowEdits(
      edits: edits,
      deletion: (await queue.after(
        m,
      )).where((q) => q.method == 'DELETE').firstOrNull,
      conflicts: conflicts,
      combined: _combine(edits, conflicts, rebase),
    );
  }

  List<FieldEdit> _ownEdits(
    Iterable<QueuedMutation> edits,
    OfflineRebaseSpec rebase,
  ) => markOwnBases(edits.map((q) => FieldEdit.of(q, rebase)));

  FieldEdit _combine(
    List<QueuedMutation> edits,
    List<ConflictRecord> conflicts,
    OfflineRebaseSpec rebase,
  ) => combineEdits([
    ...conflicts.map(FieldEdit.ofConflict),
    ..._ownEdits(edits, rebase),
  ]);

  Future<bool> _attachToDeletion(LockedQueue queue, _RowEdits row) async {
    if (row.deletion case final deletion?) {
      await _moveInto(queue, deletion, row);
      return true;
    }
    final asking = (await queue.conflictsAt(
      row.edits.first.path,
    )).where((c) => c.kind == ConflictKind.deleteStale).firstOrNull;
    if (asking == null) return false;
    final restore = _editToRestore([
      ?asking.editToRestore,
      ...row.edits,
    ], row.conflicts);
    await queue.saveConflict(
      asking.copyWith(editToRestore: () => restore),
      replacing: [asking, ...row.conflicts],
    );
    await queue.drop(row.edits);
    return true;
  }

  Future<void> _moveInto(
    LockedQueue queue,
    QueuedMutation deletion,
    _RowEdits row,
  ) async {
    final version = row.edits.first.expectedVersion;
    var next = deletion.copyWith(
      editToRestore: () => _editToRestore([
        ...row.edits,
        ?deletion.editToRestore,
      ], row.conflicts),
    );
    if (version != null && next.expectedVersion != null) {
      next = next.withExpectedVersion(version);
    }
    await queue.replace(next);
    await queue.removeConflicts(row.conflicts);
    await queue.drop(row.edits);
  }

  QueuedMutation? _editToRestore(
    List<QueuedMutation> edits,
    List<ConflictRecord> conflicts,
  ) {
    final all = [for (final c in conflicts) c.toMutation(), ...edits];
    final like = all.firstOrNull;
    final rebase = like == null ? null : _registry[like.type]?.rebase;
    if (like == null || rebase == null) return null;
    final combined = _combine(edits, conflicts, rebase);
    if (combined.ours.isEmpty) return null;
    final versions = [for (final q in all) ?q.expectedVersion];
    return combined.toMutation(
      like,
      rebase,
      version: versions.isEmpty ? null : versions.reduce(min),
    );
  }

  Future<void> _askBeforeDelete(
    LockedQueue queue,
    QueuedMutation m,
    Map<String, dynamic> current,
  ) async {
    final replaced = [
      for (final c in await queue.conflictsAt(m.path))
        if (c.kind != ConflictKind.rejected) c,
    ];
    await queue.saveConflict(
      ConflictRecord.of(
        m,
        ours: _registry[m.type]?.rebase?.ours(m.args) ?? const {},
        kind: ConflictKind.deleteStale,
        errorCode: 'STALE_ENTRY',
        theirs: current,
        newVersion: (current['version'] as num?)?.toInt(),
        editToRestore: _editToRestore(
          [for (final c in replaced) ?c.editToRestore, ?m.editToRestore],
          [
            for (final c in replaced)
              if (c.kind == ConflictKind.stale) c,
          ],
        ),
      ),
      replacing: replaced,
    );
    await queue.drop([m]);
  }

  QueuedMutation _withLaterFields(
    QueuedMutation m,
    List<QueuedMutation> later,
  ) {
    final body = <String, dynamic>{
      for (final q in [m, ...later])
        for (final e in (q.body as Map? ?? const {}).entries)
          if (e.key != 'expectedVersion') e.key as String: e.value,
    };
    return m.copyWith(
      body: body,
      args: {...m.args, if (m.args.containsKey('body')) 'body': body},
    );
  }

  Future<void> _rebaseLaterEdits(
    LockedQueue queue,
    QueuedMutation m,
    OfflineRebaseSpec rebase,
  ) async {
    final edits = await _editsFrom(queue, m);
    final fields = _ownEdits(edits, rebase);
    for (var i = 1; i < edits.length; i++) {
      final next = fields[i].afterRejected(fields.first);
      if (next == null) continue;
      if (next.ours.isEmpty) {
        await queue.drop([edits[i]]);
      } else {
        await queue.replace(next.toMutation(edits[i], rebase));
      }
    }
  }
}

class _RowEdits {
  const _RowEdits({
    required this.edits,
    required this.deletion,
    required this.conflicts,
    required this.combined,
  });

  final List<QueuedMutation> edits;
  final QueuedMutation? deletion;
  final List<ConflictRecord> conflicts;
  final FieldEdit combined;
}
