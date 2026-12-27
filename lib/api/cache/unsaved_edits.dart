/// 沒存進雲端的修改要怎麼辦：重送、問使用者，或跟著後面的刪除保存。
library;

import 'dart:math';

import '../api_error.dart';
import 'cache_store.dart';
import 'conflict_merge.dart';
import 'offline_op.dart';
import 'offline_queue.dart';
import 'rebase_merge.dart' show sameValue;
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

  /// 0.55.4 以前排入的操作換成目前的格式。那時的底含有自己先前輸入的值，版本也可能是
  /// 猜的；改用同一筆較早的修改與紀錄裡看過的，讓伺服器擋下來重新比對。紀錄移除後就無從
  /// 得知，所以移除前也要先換。
  Future<void> adoptOlderFormat(LockedQueue queue, String path) async {
    final row = [
      for (final m in await queue.mutations())
        if (m.path == path && m.method != 'POST') m,
    ];
    if (row.every((m) => m.entered != null)) return;
    final conflicts = await queue.conflictsAt(path);
    final versions = [
      for (final c in conflicts) ?c.expectedVersion,
      for (final m in row) ?m.expectedVersion,
    ];
    final version = versions.isEmpty ? null : versions.reduce(min);
    final earlier = [
      for (final c in conflicts)
        if (c.method == 'PATCH') FieldEdit.ofConflict(c),
    ];
    for (final m in row) {
      final rebase = m.method == 'PATCH' ? _registry[m.type]?.rebase : null;
      if (m.entered == null) {
        final known = version == null || m.expectedVersion == null
            ? m
            : m.withExpectedVersion(version);
        if (rebase == null) {
          await queue.replace(known.copyWith(entered: const {}));
        } else {
          final edit = FieldEdit.of(m, rebase);
          final base = cloudBase(edit.base, earlier);
          await queue.replace(
            edit.copyWith(base: base).toMutation(known, rebase),
          );
          earlier.add(edit.copyWith(base: base));
        }
      } else if (rebase != null) {
        earlier.add(FieldEdit.of(m, rebase));
      }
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
      return (outcome: await _gone(queue, m, dataNotFound), resend: null);
    }
    final version = (picked.remove('version') as num?)?.toInt();
    final row = await _gather(
      queue,
      m,
      rebase,
      (c) => c.kind == ConflictKind.stale,
    );
    final typedOnce = FieldEdit.of(m, rebase);
    final changedOnce = typedOnce.changedOnly();
    final alreadySaved = typedOnce
        .without(changedOnce.unsent(picked))
        .ours
        .keys
        .toSet();
    final savedGroups = withGroupFields(alreadySaved, rebase.fieldGroups);
    final typedGroups = withGroupFields(
      typedOnce.ours.keys,
      rebase.fieldGroups,
    );
    final editedAgain = row.edits
        .skip(1)
        .any(
          (q) => FieldEdit.of(q, rebase).ours.keys.any(savedGroups.contains),
        );
    if (version != null &&
        !editedAgain &&
        !row.asked.any(typedGroups.contains) &&
        combinedConflicts(changedOnce, picked, rebase.fieldGroups).isEmpty &&
        !await _isDeletionAsking(queue, m, typedGroups)) {
      return _resend(queue, m, typedOnce, changedOnce, picked, version, rebase);
    }
    if (await _attachToDeletion(queue, row, picked)) {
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
    final typedAll = _combine(
      row.edits,
      row.conflicts,
      rebase,
      asked: theirs.keys.toSet(),
    );
    final asked = {...row.asked, ..._alreadyCloud(row.all, theirs)};
    final unsentAll = _combine(row.edits, row.conflicts, rebase, asked: asked);
    final conflicts = combinedConflicts(
      unsentAll,
      theirs,
      rebase.fieldGroups,
      asked: asked,
    );
    // newVersion 缺失(server row 無 version,異常)→ 無法安全重送(會送回舊
    // expectedVersion 造成永久 STALE livelock)→ 當衝突上報,交使用者處理。
    // 欄位可能都沒衝突(僅 version 異常),此時退而標記所有 ours 欄位。
    if (version == null && conflicts.isEmpty) {
      conflicts.addAll(unsentAll.ours.keys);
    }
    if (version != null && conflicts.isEmpty) {
      await queue.removeConflicts(row.conflicts);
      await queue.drop(row.edits.skip(1).toList());
      return _resend(queue, m, typedAll, unsentAll, theirs, version, rebase);
    }
    final unresolved = unsentAll
        .only({...conflicts, ...unsentAll.unsent(theirs)})
        .toMutation(m, rebase);
    await _settleUnlisted(
      queue,
      m,
      typedAll,
      FieldEdit.of(unresolved, rebase),
      theirs,
      except: row.conflicts,
    );
    await queue.saveConflict(
      ConflictRecord.of(
        unresolved,
        ours: rebase.ours(unresolved.args),
        theirs: theirs,
        newVersion: version ?? 0,
        conflictFields: conflicts,
      ),
      replacing: row.conflicts,
    );
    await queue.drop(row.edits);
    return (outcome: Delivery.conflict, resend: null);
  }

  /// 刪除 [m] 的版本過期：重抓的 [fresh] 和刪除時畫面上的內容相同就用新版本重送，不同就問
  /// 使用者，已經不在就算刪除完成。
  Future<({Delivery outcome, QueuedMutation? resend})> staleDeletion(
    LockedQueue queue,
    QueuedMutation m,
    Object? fresh,
  ) async {
    final current = _registry[m.type]!.pick!(fresh, m.args);
    if (current == null) {
      await _saved.fromQueue(queue, m, null);
      return (outcome: Delivery.synced, resend: null);
    }
    if (unchangedDeletion(m, current) case final next?) {
      await queue.replace(next);
      return (outcome: Delivery.synced, resend: next);
    }
    await _askBeforeDelete(queue, m, current);
    return (outcome: Delivery.conflict, resend: null);
  }

  /// 雲端的 [current] 和刪除 [m] 時畫面上的內容相同（例如只重新排序）時，回傳帶新版本的
  /// 刪除；不同或不知道時是 null。
  QueuedMutation? unchangedDeletion(
    QueuedMutation m,
    Map<String, dynamic> current,
  ) {
    final seen = m.base;
    final version = current['version'];
    final isSame =
        seen != null &&
        current.entries.every(
          (e) =>
              e.key == 'version' ||
              seen.containsKey(e.key) && sameValue(seen[e.key], e.value),
        );
    return isSame && version is int
        ? m.copyWith(mustCompare: false).withExpectedVersion(version)
        : null;
  }

  /// 宣告「被拒絕時入庫」的類型存進衝突待處理；刪除撞到 STALE 且回應附上
  /// 伺服器目前那筆時，存成「刪除與修改衝突」讓人選仍要刪除或保留對方的。沒有權限時
  /// 不分類型都入庫。[isRestoredLater] 時 [cloud] 是重抓的整包內容，讀不到時是 null。
  Future<Delivery> rejected(
    LockedQueue queue,
    QueuedMutation m,
    ApiError e, {
    Object? cloud,
  }) async {
    if (await _dropDeletedAdd(queue, m)) return Delivery.merged;
    final spec = _registry[m.type];
    final rebase = spec?.rebase;
    if (m.method == 'PATCH' && e.status == 404 && rebase != null) {
      return _gone(queue, m, e.code);
    }
    final inner = e.payload?['error'];
    final current = inner is Map ? inner['current'] : null;
    final reason = inner is Map ? inner['reason'] : null;
    if (m.method == 'DELETE' && e.code == staleEntry && current is Map) {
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
    final keep =
        spec != null && (spec.keepWhenRejected || e.code == permissionDenied);
    if (keep) {
      if (m.method == 'PUT' || m.method == 'DELETE') {
        await _saved.clearRejected(queue, m.path, m.method);
      }
    }
    if (m.editToRestore case final edit?) await queue.requeue(edit);
    if (m.method == 'PATCH' && rebase != null) {
      final reverted = await _dropReverted(
        queue,
        m,
        rebase,
        rebase.pick(cloud, m.args),
      );
      final edit = FieldEdit.of(m, rebase);
      final left = edit.without(reverted);
      if (left.ours.isEmpty) {
        await queue.drop(dropped);
        return Delivery.merged;
      }
      kept = left.toMutation(m, rebase);
    }
    final edits = m.method == 'PUT' && keep && (m.entered?.isNotEmpty ?? false)
        ? await _rejectedAt(queue, m.path, 'PATCH')
        : const <ConflictRecord>[];
    kept = _withTypedLater(kept, edits.map((c) => c.toMutation()));
    if (keep && await _joinRejectedAdd(queue, kept)) {
      await queue.drop(dropped);
      return Delivery.conflict;
    }
    if (keep) {
      await queue.saveConflict(
        ConflictRecord.of(
          kept,
          ours: rebase?.ours(kept.args) ?? const {},
          kind: ConflictKind.rejected,
          errorCode: e.code,
          reason: reason is String ? reason : null,
        ),
        replacing: edits,
      );
    }
    await queue.drop(dropped);
    return Delivery.conflict;
  }

  /// 離線新增又刪除的那筆，新增被拒絕：雲端本來就沒有它，相關的操作與紀錄都移除。
  /// [m] 是那個新增或刪除；不是這種情形時回傳 false。
  Future<bool> _dropDeletedAdd(LockedQueue queue, QueuedMutation m) async {
    int? rowId(QueuedMutation q) => switch (_registry[q.type]?.rowIdKey) {
      final key? => q.args[key] as int?,
      null => null,
    };
    final pending = await queue.mutations();
    final records = await queue.conflicts();
    final int? tempId;
    if (m.method == 'POST') {
      tempId = m.args['tempId'] as int?;
      if (!pending.any((q) => q.method == 'DELETE' && rowId(q) == tempId)) {
        return false;
      }
    } else {
      tempId = rowId(m);
      if (m.method != 'DELETE' ||
          !records.any(
            (c) => c.method == 'POST' && c.args['tempId'] == tempId,
          )) {
        return false;
      }
    }
    bool isRow(QueuedMutation q) =>
        q.method == 'POST' ? q.args['tempId'] == tempId : rowId(q) == tempId;
    await queue.removeConflicts([
      for (final c in records)
        if (isRow(c.toMutation())) c,
    ]);
    await queue.drop([
      for (final q in pending)
        if (isRow(q)) q,
    ]);
    return true;
  }

  Future<({Delivery outcome, QueuedMutation? resend})> _resend(
    LockedQueue queue,
    QueuedMutation m,
    FieldEdit typed,
    FieldEdit edit,
    Map<String, dynamic> theirs,
    int version,
    OfflineRebaseSpec rebase,
  ) async {
    final next = edit.ontoCloud(theirs).toMutation(m, rebase, version: version);
    final resent = FieldEdit.of(next, rebase);
    await _settleUnlisted(queue, m, typed, resent, theirs);
    if (resent.ours.isEmpty) {
      await queue.drop([m]);
      return (outcome: Delivery.synced, resend: null);
    }
    await queue.replace(next);
    return (outcome: Delivery.synced, resend: next);
  }

  /// [typed] 裡不在 [left] 的欄位不必再送，較舊的輸入也就不用再問。
  Future<void> _settleUnlisted(
    LockedQueue queue,
    QueuedMutation m,
    FieldEdit typed,
    FieldEdit left,
    Map<String, dynamic> theirs, {
    List<ConflictRecord> except = const [],
  }) => _saved.sameAsCloud(
    queue,
    m,
    typed.without(left.ours.keys),
    theirs,
    except: except,
  );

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
      if (await _joinRejectedAdd(
        queue,
        kept,
        hasOlder: row.conflicts.isNotEmpty,
      )) {
        await queue.removeConflicts(row.conflicts);
        await queue.drop(row.edits);
        return Delivery.conflict;
      }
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

  Future<List<ConflictRecord>> _rejectedAt(
    LockedQueue queue,
    String path,
    String method,
  ) async => [
    for (final c in await queue.conflictsAt(path))
      if (c.kind == ConflictKind.rejected && c.method == method) c,
  ];

  /// 新增被拒絕的紀錄還在時，之後的修改 [edit] 併進去，同一筆只列一次；沒有那種紀錄時
  /// 回傳 false。
  ///
  /// [hasOlder] 表示 [edit] 含有更早的紀錄；新增沒有記下輸入順序時分不出先後，不併。
  Future<bool> _joinRejectedAdd(
    LockedQueue queue,
    QueuedMutation edit, {
    bool hasOlder = false,
  }) async {
    if (edit.method != 'PATCH') return false;
    final add = (await _rejectedAt(queue, edit.path, 'PUT')).lastOrNull;
    if (add == null || hasOlder && (add.entered?.isEmpty ?? true)) return false;
    await queue.saveConflict(
      ConflictRecord.of(
        _withTypedLater(add.toMutation(), [edit]),
        ours: add.ours,
        kind: add.kind,
        errorCode: add.errorCode,
        reason: add.reason,
      ),
      replacing: [add],
    );
    return true;
  }

  /// 新增 [add] 加上 [edits] 裡比它晚輸入的欄位；[add] 沒有記下順序的欄位視為較早。
  QueuedMutation _withTypedLater(
    QueuedMutation add,
    Iterable<QueuedMutation> edits,
  ) {
    final later = [
      for (final m in edits)
        if (_registry[m.type]?.rebase case final rebase?)
          switch (FieldEdit.of(m, rebase)) {
            final edit =>
              edit
                  .only(
                    edit.ours.keys.where(
                      (f) => edit.entered[f]! > (add.entered?[f] ?? -1),
                    ),
                  )
                  .toMutation(m, rebase),
          },
    ];
    return later.isEmpty ? add : _withLaterFields(add, later);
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
    final again = {for (final q in edits) ...FieldEdit.of(q, rebase).ours.keys};
    final asked = {
      for (final c in conflicts) ...[
        for (final f in c.conflictFields)
          if (!edits.any(
            (q) =>
                (q.expectedVersion ?? 0) >= (c.newVersion ?? 0) &&
                FieldEdit.of(q, rebase).ours.containsKey(f),
          ))
            f,
        for (final group in rebase.fieldGroups)
          if (group.any(again.contains)) ...c.ours.keys.where(group.contains),
      ],
    };
    return _RowEdits(
      all: [
        ...conflicts.map(FieldEdit.ofConflict),
        for (final q in edits) FieldEdit.of(q, rebase),
      ],
      asked: asked,
      edits: edits,
      deletion: (await queue.after(
        m,
      )).where((q) => q.method == 'DELETE').firstOrNull,
      conflicts: conflicts,
      combined: _combine(edits, conflicts, rebase, asked: asked),
    );
  }

  FieldEdit _combine(
    List<QueuedMutation> edits,
    List<ConflictRecord> conflicts,
    OfflineRebaseSpec rebase, {
    Set<String> asked = const {},
  }) => combineEdits(
    [
      ...conflicts.map(FieldEdit.ofConflict),
      for (final q in edits) FieldEdit.of(q, rebase),
    ],
    rebase,
    asked: asked,
  );

  /// 送出過或旅伴剛好也改成的欄位：雲端已經是 [edits] 其中一次的值，分不出是誰改的。
  Set<String> _alreadyCloud(
    Iterable<FieldEdit> edits,
    Map<String, dynamic> theirs,
  ) => {
    for (final edit in edits.map((e) => e.changedOnly()))
      ...edit.without(edit.unsent(theirs)).ours.keys,
  };

  /// 這筆的刪除還在等使用者選，而 [touched] 有旅伴改過、輸入時還沒看過的欄位。
  Future<bool> _isDeletionAsking(
    LockedQueue queue,
    QueuedMutation m,
    Set<String> touched,
  ) async => (await queue.conflictsAt(m.path)).any(
    (c) =>
        c.kind == ConflictKind.deleteStale &&
        (m.expectedVersion ?? 0) < (c.newVersion ?? 0) &&
        touched.any(
          (f) => m.base != null && !sameValue(m.base![f], c.theirs[f]),
        ),
  );

  Future<bool> _attachToDeletion(
    LockedQueue queue,
    _RowEdits row,
    Map<String, dynamic> theirs,
  ) async {
    if (row.deletion case final deletion?) {
      await _moveInto(queue, deletion, row, theirs);
      return true;
    }
    final asking = (await queue.conflictsAt(
      row.edits.first.path,
    )).where((c) => c.kind == ConflictKind.deleteStale).firstOrNull;
    if (asking == null) return false;
    final restore = _editToRestore(
      [?asking.editToRestore, ...row.edits],
      row.conflicts,
      theirs,
    );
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
    _RowEdits row, [
    Map<String, dynamic> theirs = const {},
  ]) async {
    final version = row.edits.first.expectedVersion;
    var next = deletion.copyWith(
      editToRestore: () => _editToRestore(
        [...row.edits, ?deletion.editToRestore],
        row.conflicts,
        theirs,
      ),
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
    Map<String, dynamic> theirs,
  ) {
    final all = [for (final c in conflicts) c.toMutation(), ...edits];
    final like = all.firstOrNull;
    final rebase = like == null ? null : _registry[like.type]?.rebase;
    if (like == null || rebase == null) return null;
    final combined = _combine(
      edits,
      conflicts,
      rebase,
      asked: _alreadyCloud(all.map((q) => FieldEdit.of(q, rebase)), theirs),
    );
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
        errorCode: staleEntry,
        theirs: current,
        newVersion: (current['version'] as num?)?.toInt(),
        editToRestore: _editToRestore(
          [for (final c in replaced) ?c.editToRestore, ?m.editToRestore],
          [
            for (final c in replaced)
              if (c.kind == ConflictKind.stale) c,
          ],
          current,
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
      entered: {
        for (final q in [m, ...later]) ...?q.entered,
      },
    );
  }

  /// [m] 後面又把同一欄改回原值。
  Future<bool> isRestoredLater(LockedQueue queue, QueuedMutation m) async {
    final rebase = m.method == 'PATCH' ? _registry[m.type]?.rebase : null;
    if (rebase == null) return false;
    final typed = FieldEdit.of(m, rebase).ours.keys.toSet();
    return (await _editsFrom(queue, m)).skip(1).any((q) {
      final edit = FieldEdit.of(q, rebase);
      final changed = edit.changedOnly().ours;
      return edit.ours.keys.any(
        (f) => typed.contains(f) && !changed.containsKey(f),
      );
    });
  }

  /// [m] 沒存成，後面又改回原值的欄位不必送出，回傳這些欄位。衝突裡還有更早的輸入時
  /// 要留著，否則會退回那次的值。雲端 [cloud] 已經是 [m] 的值（存好了但沒收到回應）或讀不到
  /// [cloud] 時，改回原值的那次也留著，底視為未知。
  Future<Set<String>> _dropReverted(
    LockedQueue queue,
    QueuedMutation m,
    OfflineRebaseSpec rebase,
    Map<String, dynamic>? cloud,
  ) async {
    final reverted = <String>{};
    final rejected = FieldEdit.of(m, rebase);
    final inCloud = {
      for (final f in rejected.ours.keys)
        if (cloud == null ||
            cloud.containsKey(f) && sameValue(cloud[f], rejected.ours[f]))
          f,
    };
    final restored = rejected.ours.keys.toSet().difference({
      for (final c in await queue.conflictsAt(m.path))
        if (c.kind == ConflictKind.stale) ...c.ours.keys,
    });
    for (final q in (await _editsFrom(queue, m)).skip(1)) {
      final edit = FieldEdit.of(q, rebase);
      final back = edit.ours.keys
          .toSet()
          .difference(edit.changedOnly().ours.keys.toSet())
          .intersection(restored);
      reverted.addAll(back);
      final saved = back.intersection(inCloud);
      final left = edit
          .without(back.difference(saved))
          .copyWith(
            base: saved.isEmpty
                ? null
                : ({...?edit.base}..removeWhere((f, _) => saved.contains(f))),
          );
      restored.removeAll(edit.ours.keys);
      if (left.ours.isEmpty) {
        await queue.drop([q]);
      } else if (saved.isNotEmpty || left.ours.length < edit.ours.length) {
        await queue.replace(left.toMutation(q, rebase));
      }
    }
    return reverted;
  }
}

class _RowEdits {
  const _RowEdits({
    required this.all,
    required this.asked,
    required this.edits,
    required this.deletion,
    required this.conflicts,
    required this.combined,
  });

  final List<FieldEdit> all;

  /// 正在問、使用者還沒看過對方內容就又改的欄位。
  final Set<String> asked;
  final List<QueuedMutation> edits;
  final QueuedMutation? deletion;
  final List<ConflictRecord> conflicts;
  final FieldEdit combined;
}
