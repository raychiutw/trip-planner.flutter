/// 離線佇列引擎:樂觀入佇列、重連 flush、STALE_ENTRY 三方 rebase、衝突解決。
///
/// 只認兩樣東西:一個會送請求的函式([OfflineSend])與一個 [CacheStore]。
/// 測試用 function literal 當 send 就能驅動,不需要 dio。決策(ADR-0006 快取層級、
/// ADR-0007 rebase 政策)不變,這裡只是把程式碼從 ApiClient 搬到自己的 module。
library;

import 'dart:async';
import 'dart:math';

import '../api_error.dart';
import 'cache_keys.dart';
import 'cache_store.dart';
import 'conflict_merge.dart';
import 'flush_policy.dart';
import 'offline_op.dart';
import 'rebase_merge.dart' show dirtyFields;

/// 引擎與 transport 之間的 seam：同參數送一次請求，不讀寫或淘汰快取；
/// 非 2xx 丟 [ApiError]，連線層失敗丟 [OfflineSendFailure]。
typedef OfflineSend =
    Future<Object?> Function(
      String method,
      String path, {
      Object? body,
      Map<String, dynamic>? query,
    });

/// transport 回報的連線失敗；保留原例外供公開呼叫入口原樣拋出。
class OfflineSendFailure implements Exception {
  const OfflineSendFailure({
    required this.cause,
    required this.stackTrace,
    required this.isOffline,
  });

  final Object cause;
  final StackTrace stackTrace;
  final bool isOffline;
}

/// flushQueue 的結果:成功同步筆數 + 上報的衝突(已從佇列移除)。
class FlushResult {
  const FlushResult({required this.synced, required this.conflicts});
  final int synced;
  final List<QueuedMutation> conflicts;
  static const empty = FlushResult(synced: 0, conflicts: <QueuedMutation>[]);
}

/// 送出單筆的結果：已存好 / 進同步衝突 / 併進後面的刪除 / 留在佇列等下次。
enum _Delivery { synced, conflict, merged, retryLater }

typedef _Together = ({
  List<QueuedMutation> edits,
  QueuedMutation? deletion,
  List<ConflictRecord> conflicts,
  FieldEdit combined,
});

/// mutation 成功後,依失效表移除受影響的 GET 快取(body 供 add-to-trip 取 tripId)。
Future<void> evictForMutation(
  CacheStore store,
  String method,
  String path,
  Object? body,
) async {
  for (final prefix in evictionPrefixesFor(method, path, body)) {
    await store.evictByPrefix(prefix);
  }
}

/// 管理離線佇列、樂觀快取與 OCC 衝突；只依賴送出函式與持久化快取。
class OfflineSyncEngine {
  /// [send] 由 transport 注入；引擎自行處理快取與佇列副作用。
  OfflineSyncEngine({
    required OfflineSend send,
    required CacheStore store,
    required OfflineOpRegistry registry,
  }) : _send = send,
       _store = store,
       _registry = registry;

  static const _maxShown = 12;

  final OfflineSend _send;
  final CacheStore _store;
  final OfflineOpRegistry _registry;
  int _mutationCounter = 0;
  int _lastEntered = 0;
  Completer<void>? _flushDone;
  final List<(String, Object?)> _shown = [];
  bool _flushing = false;
  bool _flushAgain = false;
  Future<void>? _queueLockTail;
  final Map<String, Future<void>> _mutationResourceTails = {};
  final StreamController<void> _queueFlushRequests =
      StreamController<void>.broadcast(sync: true);

  /// 新寫入排在 idle queue 後時通知同步層；由同步層統一處理結果、錯誤與 provider refresh。
  Stream<void> get queueFlushRequests => _queueFlushRequests.stream;

  /// 在佇列臨界區讀 stale，並補回當機前已入隊但尚未寫入快取的 patch。
  Future<CacheEntry?> readStale(String key) => _withQueueLock(() async {
    final cached = await _store.readResponse(key);
    if (cached == null) return null;
    final patched = await _applyPendingPatches(key, cached.data);
    if (!identical(patched, cached.data)) {
      await _store.writeResponse(key, patched, cachedAt: cached.cachedAt);
    }
    _remember(key, patched);
    return CacheEntry(data: patched, cachedAt: cached.cachedAt);
  });

  /// 將網路 fresh 與仍在佇列中的 patch 合成同一份畫面及快取資料。
  Future<Object?> reconcileFresh(String key, Object? fresh) => _withQueueLock(
    () async {
      final patched = await _applyPendingPatches(key, fresh);
      final isEmpty = patched == null || (patched is String && patched.isEmpty);
      if (!isEmpty) {
        await _store.writeResponse(key, patched);
        _remember(key, patched);
      }
      return patched;
    },
  );

  /// 寫入:線上直送(成功即依失效表 evict);離線且帶 [optimistic] → 入持久化佇列
  /// + 對 op.cacheKey 套樂觀 patch + 回 null(樂觀成功)。非離線錯誤往上拋。
  Future<dynamic> sendMutation(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    required OfflineOp optimistic,
  }) async {
    if (!_registry.contains(optimistic.spec)) {
      throw ArgumentError.value(optimistic.type, 'optimistic', '未註冊的離線操作');
    }
    final store = _store;
    // 只有等待同資源前一筆寫入時才預先保存快取；一般 enqueue 仍在
    // queue lock 內讀取，避免與 flush 收尾的 eviction 交錯。
    final cachedBeforeWait =
        _mutationResourceTails.containsKey(optimistic.cacheKey)
        ? store.readResponse(optimistic.cacheKey)
        : null;
    return _withMutationResourceLock(optimistic.cacheKey, () async {
      final fallbackCache = cachedBeforeWait == null
          ? null
          : await cachedBeforeWait;
      var shouldFlush = false;
      final queued = await _withQueueLock(() async {
        final queue = await store.readQueue();
        if (!queue.any(
          (mutation) => mutation.cacheKey == optimistic.cacheKey,
        )) {
          return false;
        }
        await _enqueueOptimisticMutation(
          store: store,
          method: method,
          path: path,
          body: body,
          query: query,
          optimistic: optimistic,
          fallbackCache: fallbackCache,
        );
        if (_flushing) {
          _flushAgain = true;
        } else {
          shouldFlush = true;
        }
        return true;
      });
      if (queued) {
        if (shouldFlush) _queueFlushRequests.add(null);
        return null;
      }
      try {
        final result = await _send(method, path, body: body, query: query);
        await _withQueueLock(
          () => _settleDirect(method, path, body, optimistic, fallbackCache),
        );
        await evictForMutation(store, method, path, body);
        return result;
      } on OfflineSendFailure catch (e) {
        if (e.isOffline) {
          await _withQueueLock(() async {
            await _enqueueOptimisticMutation(
              store: store,
              method: method,
              path: path,
              body: body,
              query: query,
              optimistic: optimistic,
              fallbackCache: fallbackCache,
            );
            if (_flushing) _flushAgain = true;
          });
          return null;
        }
        Error.throwWithStackTrace(e.cause, e.stackTrace);
      }
    });
  }

  /// 同一 optimistic cache 的網路寫入依序執行，避免一筆成功 eviction 與另一筆
  /// 離線入佇列交錯，清掉後者用來擷取 rebase base 的快取。
  Future<T> _withMutationResourceLock<T>(
    String cacheKey,
    Future<T> Function() action,
  ) async {
    final previous = _mutationResourceTails[cacheKey];
    final release = Completer<void>();
    final tail = release.future;
    _mutationResourceTails[cacheKey] = tail;
    if (previous != null) await previous;
    try {
      return await action();
    } finally {
      release.complete();
      if (identical(_mutationResourceTails[cacheKey], tail)) {
        _mutationResourceTails.remove(cacheKey);
      }
    }
  }

  /// 將 queue 的「檢查 → 寫入」與 flush 的「移除 → cache eviction → 收尾」
  /// 線性化。鎖只包本機持久化，不包網路請求，避免慢網路阻塞使用者編輯。
  Future<T> _withQueueLock<T>(Future<T> Function() action) async {
    final previous = _queueLockTail;
    final release = Completer<void>();
    _queueLockTail = release.future;
    if (previous != null) await previous;
    try {
      return await action();
    } finally {
      release.complete();
    }
  }

  Future<void> _enqueueOptimisticMutation({
    required CacheStore store,
    required String method,
    required String path,
    required Object? body,
    required Map<String, dynamic>? query,
    required OfflineOp optimistic,
    required CacheEntry? fallbackCache,
  }) async {
    final now = DateTime.now();
    final seq = _mutationCounter++;
    final id = '${now.microsecondsSinceEpoch}-$seq';
    // 穩定臨時 id:由「微秒×1000 + seq」導出唯一負值,存進 args 一次 →
    // 入佇列當下與日後 getStream 重播讀同一值(冪等);連續離線新增不碰撞、
    // 跨重啟單調遞減。已帶 tempId(測試)則尊重之。
    final args = optimistic.args.containsKey('tempId')
        ? optimistic.args
        : {
            ...optimistic.args,
            'tempId': -(now.microsecondsSinceEpoch * 1000 + (seq % 1000)),
          };
    final current =
        await store.readResponse(optimistic.cacheKey) ?? fallbackCache;
    final base = _seenBase(optimistic, body, current);
    final mutation = QueuedMutation(
      id: id,
      method: method,
      path: path,
      query: query,
      body: body,
      type: optimistic.type,
      cacheKey: optimistic.cacheKey,
      args: args,
      createdAt: now.toIso8601String(),
      base: base,
      entered: await _enteredNow(optimistic, base),
    );
    await store.appendMutation(mutation);
    final patched = optimistic.spec.patch(current?.data, {
      ...args,
      'expectedVersion': ?mutation.expectedVersion,
    });
    // null 代表無 base 可 patch(該資源未快取)→ 不寫,僅留佇列待 flush。
    if (patched != null) {
      await store.writeResponse(optimistic.cacheKey, patched);
      _remember(optimistic.cacheKey, patched);
    }
  }

  Map<String, dynamic>? _seenBase(
    OfflineOp op,
    Object? body,
    CacheEntry? cached,
  ) {
    final rebase = op.spec.rebase;
    if (rebase == null) return null;
    final expected = body is Map ? body['expectedVersion'] : null;
    final base = rebase.pick(cached?.data, op.args);
    final version = base?['version'];
    if (base != null &&
        (expected == null || version == null || expected == version)) {
      return base;
    }
    if (expected == null) return null;
    for (final (key, data) in _shown) {
      if (key != op.cacheKey) continue;
      final shown = rebase.pick(data, op.args);
      if (shown?['version'] == expected) return shown;
    }
    return null;
  }

  void _remember(String key, Object? data) {
    _shown.insert(0, (key, data));
    if (_shown.length > _maxShown) _shown.removeLast();
  }

  Future<Map<String, int>?> _enteredNow(
    OfflineOp op,
    Map<String, dynamic>? base,
  ) async {
    final rebase = op.spec.rebase;
    if (rebase == null) return null;
    final stamps = [
      _lastEntered,
      for (final q in await _store.readQueue()) ...[
        ...?q.entered?.values,
        ...?q.editToRestore?.entered?.values,
      ],
      for (final c in await _store.readConflicts()) ...[
        ...?c.entered?.values,
        ...?c.editToRestore?.entered?.values,
      ],
    ];
    _lastEntered = max(
      DateTime.now().microsecondsSinceEpoch,
      stamps.reduce(max) + 1,
    );
    return {
      for (final f in dirtyFields(base, rebase.ours(op.args))) f: _lastEntered,
    };
  }

  /// 重連後依序重播離線佇列。成功 → 移除(_send 已 evict 受影響快取);
  /// 409 STALE_ENTRY 且規格可 rebase → 重抓 server 真相
  /// 三方 merge:無衝突重送(帶新 version)、有衝突入 conflict store 並上報;
  /// 其他 HTTP 錯誤(409 非 STALE / 400 / 404 等永久無效)→ 上報並移除;
  /// 5xx / 401 / 403 / 連線錯誤 → 中止並保留剩餘佇列(下次再試)。重入時等進行中的那一輪
  /// 結束再回 empty。
  Future<FlushResult> flushQueue() async {
    final store = _store;
    final shouldStart = await _withQueueLock(() async {
      if (_flushing) {
        _flushAgain = true;
        return false;
      }
      _flushing = true;
      _flushAgain = false;
      _flushDone = Completer<void>();
      return true;
    });
    if (!shouldStart) {
      await _flushDone?.future;
      return FlushResult.empty;
    }
    final done = _flushDone!;
    // [P1] 同一輪 flush 內,同 cacheKey 的整包重抓只打一次(同 trip 多筆 STALE 共用)。
    final refetchCache = <String, Future<Object?>>{};
    try {
      final conflicts = <QueuedMutation>[];
      var synced = 0;
      while (true) {
        await _withQueueLock(() async {
          _flushAgain = false;
        });
        for (final queued in await store.readQueue()) {
          final m = (await store.readQueue())
              .where((q) => q.id == queued.id)
              .firstOrNull;
          if (m == null) continue;
          final delivery = await _deliver(m, refetchCache);
          if (delivery == _Delivery.retryLater) break;
          if (delivery == _Delivery.synced) synced++;
          if (delivery == _Delivery.conflict) conflicts.add(m);
        }
        final repeat = await _withQueueLock(() async {
          if (_flushAgain) {
            _flushAgain = false;
            return true;
          }
          _flushing = false;
          return false;
        });
        if (!repeat) {
          return FlushResult(synced: synced, conflicts: conflicts);
        }
        refetchCache.clear();
      }
    } catch (_) {
      await _withQueueLock(() async {
        _flushing = false;
      });
      rethrow;
    } finally {
      done.complete();
    }
  }

  Future<_Delivery> _deliver(
    QueuedMutation m,
    Map<String, Future<Object?>> refetchCache, {
    bool rebased = false,
  }) async {
    try {
      final saved = await _send(m.method, m.path, body: m.body, query: m.query);
      if (await _withQueueLock(() => _saved(m, saved))) {
        refetchCache.remove(m.cacheKey);
      }
      return _Delivery.synced;
    } on ApiError catch (e) {
      await _withQueueLock(() => _notSaved(m));
      final action = classifyFlushError(
        e,
        rebasable: _registry[m.type]?.rebase != null,
        deleting: m.method == 'DELETE',
      );
      switch (action) {
        case FlushErrorAction.retryLater:
          return _Delivery.retryLater;
        case FlushErrorAction.synced:
          await _withQueueLock(() => _saved(m, null));
          return _Delivery.synced;
        case FlushErrorAction.rebase:
          return rebased ? _Delivery.retryLater : _rebase(m, refetchCache);
        case FlushErrorAction.drop:
          return _withQueueLock(() => _rejected(m, e));
      }
    } on OfflineSendFailure catch (e) {
      if (e.isOffline) return _Delivery.retryLater;
      Error.throwWithStackTrace(e.cause, e.stackTrace);
    }
  }

  Future<List<QueuedMutation>> _after(QueuedMutation m) async => [
    for (final q in (await _store.readQueue()).skipWhile((q) => q.id != m.id))
      if (q.id != m.id && q.path == m.path && q.method != 'POST') q,
  ];

  Future<List<ConflictRecord>> _conflictsAt(String path) async => [
    for (final c in await _store.readConflicts())
      if (c.path == path) c,
  ];

  Future<bool> _saved(QueuedMutation m, Object? response) async {
    final version = response is Map
        ? (response['version'] as num?)?.toInt()
        : null;
    final sent = m.expectedVersion;
    final later = await _after(m);
    if (m.method == 'DELETE') {
      await _clearConflicts(m.path);
      await _dropQueued([m, ...later]);
      return false;
    }
    if (m.method == 'PUT') await _clearRejected(m.path, 'PUT');
    final rebase = _registry[m.type]?.rebase;
    if (rebase != null) {
      final saved = FieldEdit.of(m, rebase);
      for (final q in later) {
        final spec = _registry[q.type]?.rebase;
        var next = q;
        if (q.editToRestore case final editToRestore?) {
          next = q.copyWith(
            editToRestore: () => _unsettled(editToRestore, saved, orSame: true),
          );
        } else if (spec != null) {
          final left = _unsettled(q, saved);
          if (left == null) {
            await _dropQueued([q]);
            continue;
          }
          next = left;
        }
        if (version != null && sent != null && next.expectedVersion == sent) {
          next = next.withExpectedVersion(version);
        }
        if (!identical(next, q)) await _store.replaceMutation(next);
      }
      await _settleConflicts(m.path, saved);
    }
    await _dropQueued([m]);
    return later.isNotEmpty;
  }

  QueuedMutation? _unsettled(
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

  Future<void> _settleDirect(
    String method,
    String path,
    Object? body,
    OfflineOp op,
    CacheEntry? fallbackCache,
  ) async {
    if (method == 'DELETE') return _clearConflicts(path);
    if (method == 'PUT') return _clearRejected(path, 'PUT');
    final rebase = op.spec.rebase;
    if (rebase == null || (await _conflictsAt(path)).isEmpty) return;
    final cached = await _store.readResponse(op.cacheKey) ?? fallbackCache;
    final base = _seenBase(op, body, cached);
    final saved = QueuedMutation(
      id: _newId(),
      method: method,
      path: path,
      body: body,
      type: op.type,
      cacheKey: op.cacheKey,
      args: op.args,
      createdAt: DateTime.now().toIso8601String(),
      base: base,
      entered: await _enteredNow(op, base),
    );
    await _settleConflicts(path, FieldEdit.of(saved, rebase));
  }

  Future<void> _settleConflicts(String path, FieldEdit saved) async {
    for (final c in await _conflictsAt(path)) {
      final rebase = _registry[c.type]?.rebase;
      if (c.editToRestore case final editToRestore?) {
        final left = _unsettled(editToRestore, saved, orSame: true);
        await _store.replaceConflict(
          c.id,
          c.copyWith(editToRestore: () => left),
        );
      } else if (rebase != null) {
        final left = FieldEdit.ofConflict(c).withoutSettledBy(
          saved,
          seen: c.kind == ConflictKind.stale ? c.theirs : c.base,
          orSame: true,
        );
        if (left != null) await _keepUnsettled(c, left, saved, rebase);
      }
    }
  }

  Future<void> _keepUnsettled(
    ConflictRecord c,
    FieldEdit left,
    FieldEdit saved,
    OfflineRebaseSpec rebase,
  ) async {
    if (left.ours.isEmpty) return _store.removeConflict(c.id);
    if (c.kind == ConflictKind.rejected) {
      return _store.replaceConflict(
        c.id,
        _record(
          left.toMutation(_asQueued(c), rebase, id: c.id),
          kind: c.kind,
          errorCode: c.errorCode,
          reason: c.reason,
        ),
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
      await _enqueue(
        left
            .ontoCloud(theirs)
            .toMutation(_asQueued(c), rebase, version: c.newVersion),
      );
      return _store.removeConflict(c.id);
    }
    await _store.replaceConflict(
      c.id,
      _record(
        left.toMutation(_asQueued(c), rebase, id: c.id),
        kind: c.kind,
        theirs: theirs,
        newVersion: c.newVersion,
        conflictFields: conflicts,
      ),
    );
  }

  Future<void> _notSaved(QueuedMutation m) async {
    final seen = m.expectedVersion;
    if (seen == null) return;
    for (final later in await _after(m)) {
      if ((later.expectedVersion ?? seen) > seen) {
        await _store.replaceMutation(later.withExpectedVersion(seen));
      }
    }
  }

  /// 某筆資料已在佇列之外刪除成功：移除它的舊衝突與還沒送出的修改。
  Future<void> rowDeleted(String path) => _withQueueLock(() async {
    await _clearConflicts(path);
    await _dropQueued([
      for (final q in await _store.readQueue())
        if (q.path == path && q.method != 'POST') q,
    ]);
  });

  Future<void> _clearConflicts(String path) async {
    for (final c in await _conflictsAt(path)) {
      await _store.removeConflict(c.id);
    }
  }

  Future<void> _clearRejected(String path, String method) async {
    for (final c in await _conflictsAt(path)) {
      if (c.kind == ConflictKind.rejected && c.method == method) {
        await _store.removeConflict(c.id);
      }
    }
  }

  /// queue mutation（成功或永久拒絕）先在同一臨界區移除；只有該 cacheKey
  /// 已沒有後續 pending 時才 eviction。如此同資源新編輯能先從完整樂觀 cache
  /// 擷取 rebase base，最後一筆被拒絕時也不會留下孤兒 optimistic cache。
  Future<void> _dropQueued(List<QueuedMutation> mutations) async {
    for (final m in mutations) {
      await _store.removeMutation(m.id);
    }
    final queue = await _store.readQueue();
    for (final m in mutations) {
      if (queue.any((pending) => pending.cacheKey == m.cacheKey)) continue;
      await evictForMutation(_store, m.method, m.path, m.body);
    }
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_mutationCounter++}';

  Future<void> _enqueue(QueuedMutation m) async {
    await _store.appendMutation(m.copyWith(id: _newId()));
    if (_flushing) {
      _flushAgain = true;
    } else {
      _queueFlushRequests.add(null);
    }
  }

  /// STALE 重抓 server 真相 → 三方 merge → 無衝突重送 / 有衝突入 conflict store。
  Future<_Delivery> _rebase(
    QueuedMutation m,
    Map<String, Future<Object?>> refetchCache,
  ) async {
    final rebase = _registry[m.type]!.rebase!;
    final tripId = _tripIdRe.firstMatch(m.path)!.group(1)!;
    final Object? fresh;
    try {
      fresh = await refetchCache.putIfAbsent(m.cacheKey, () {
        final refetch = rebase.refetch(tripId);
        return _send('GET', refetch.path, query: refetch.query);
      });
    } on OfflineSendFailure {
      return _Delivery.retryLater;
    }
    final (delivery, next) = await _withQueueLock(
      () => _compare(m, fresh, rebase),
    );
    return next == null
        ? delivery
        : _deliver(next, refetchCache, rebased: true);
  }

  Future<(_Delivery, QueuedMutation?)> _compare(
    QueuedMutation m,
    Object? fresh,
    OfflineRebaseSpec rebase,
  ) async {
    final picked = rebase.pick(fresh, m.args);
    if (picked == null) return (await _gone(m, 'DATA_NOT_FOUND'), null);
    final version = (picked.remove('version') as num?)?.toInt();
    final edit = FieldEdit.of(m, rebase);
    final same = edit.without(edit.unsent(picked)).ours.keys;
    final editedAgain = queuedEdits([
      m,
      ...(await _after(m)).takeWhile((q) => q.method == 'PATCH'),
    ], rebase).skip(1).any((e) => same.any(e.ours.containsKey));
    if (version != null &&
        !editedAgain &&
        edit.conflictsWith(picked, rebase.fieldGroups).isEmpty) {
      return _resend(m, edit, picked, version, rebase);
    }
    final all = await _together(m, rebase, (c) => c.kind == ConflictKind.stale);
    if (all.deletion case final deletion?) {
      await _deleteWithEditToRestore(deletion, m, all);
      return (_Delivery.merged, null);
    }
    final asking = (await _conflictsAt(
      m.path,
    )).where((c) => c.kind == ConflictKind.deleteStale).firstOrNull;
    if (asking != null) {
      final restored = _editToRestore([
        ?asking.editToRestore,
        ...all.edits,
      ], all.conflicts);
      await _store.replaceConflict(
        asking.id,
        asking.copyWith(editToRestore: () => restored),
      );
      await _absorb(m, all);
      await _dropQueued([m]);
      return (_Delivery.merged, null);
    }
    final theirs = <String, dynamic>{
      ...picked,
      for (final args in [
        ...all.edits.map((q) => q.args),
        ...all.conflicts.map((c) => c.args),
      ])
        ...?rebase.pick(fresh, args),
    }..remove('version');
    final combined = all.combined;
    final conflicts = combinedConflicts(
      combined,
      queuedEdits(all.edits, rebase),
      theirs,
      rebase.fieldGroups,
      asked: {
        for (final c in all.conflicts)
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
      final next = await _resend(m, combined, theirs, version, rebase);
      await _absorb(m, all);
      return next;
    }
    await _keep(
      _record(
        combined
            .only({...conflicts, ...combined.unsent(theirs)})
            .toMutation(m, rebase),
        theirs: theirs,
        newVersion: version ?? 0,
        conflictFields: conflicts,
      ),
      all.conflicts,
    );
    await _absorb(m, all);
    await _dropQueued([m]);
    return (_Delivery.conflict, null);
  }

  Future<(_Delivery, QueuedMutation?)> _resend(
    QueuedMutation m,
    FieldEdit edit,
    Map<String, dynamic> theirs,
    int version,
    OfflineRebaseSpec rebase,
  ) async {
    final next = edit.ontoCloud(theirs).toMutation(m, rebase, version: version);
    await _store.replaceMutation(next);
    if (rebase.ours(next.args).isNotEmpty) return (_Delivery.synced, next);
    await _saved(m, null);
    return (_Delivery.synced, null);
  }

  Future<_Together> _together(
    QueuedMutation m,
    OfflineRebaseSpec rebase,
    bool Function(ConflictRecord) include,
  ) async {
    final later = await _after(m);
    final edits = [m, ...later.takeWhile((q) => q.method == 'PATCH')];
    final conflicts = [
      for (final c in await _conflictsAt(m.path))
        if (c.method == 'PATCH' && include(c)) c,
    ];
    return (
      edits: edits,
      deletion: later.where((q) => q.method == 'DELETE').firstOrNull,
      conflicts: conflicts,
      combined: combineEdits([
        ...conflicts.map(FieldEdit.ofConflict),
        ...queuedEdits(edits, rebase),
      ]),
    );
  }

  Future<void> _absorb(QueuedMutation m, _Together all) async {
    for (final c in all.conflicts) {
      await _store.removeConflict(c.id);
    }
    await _dropQueued([
      for (final q in all.edits)
        if (q.id != m.id) q,
    ]);
  }

  Future<void> _keep(
    ConflictRecord record, [
    List<ConflictRecord> replaced = const [],
  ]) async {
    if (replaced.isEmpty) return _store.appendConflict(record);
    await _store.replaceConflict(replaced.first.id, record);
    for (final c in replaced.skip(1)) {
      await _store.removeConflict(c.id);
    }
    replaced.clear();
  }

  Future<void> _deleteWithEditToRestore(
    QueuedMutation deletion,
    QueuedMutation m,
    _Together all,
  ) async {
    final version = m.expectedVersion;
    var next = deletion.copyWith(
      editToRestore: () => _editToRestore([
        m,
        ...all.edits.skip(1),
        ?deletion.editToRestore,
      ], all.conflicts),
    );
    if (version != null && next.expectedVersion != null) {
      next = next.withExpectedVersion(version);
    }
    await _store.replaceMutation(next);
    await _absorb(m, all);
    await _dropQueued([m]);
  }

  QueuedMutation? _editToRestore(
    List<QueuedMutation> edits,
    List<ConflictRecord> conflicts,
  ) {
    final all = [for (final c in conflicts) _asQueued(c), ...edits];
    final like = all.firstOrNull;
    final rebase = like == null ? null : _registry[like.type]?.rebase;
    if (like == null || rebase == null) return null;
    final combined = combineEdits([
      ...conflicts.map(FieldEdit.ofConflict),
      ...queuedEdits(edits, rebase),
    ]);
    if (combined.ours.isEmpty) return null;
    final versions = [for (final q in all) ?q.expectedVersion];
    return combined.toMutation(
      like,
      rebase,
      version: versions.isEmpty ? null : versions.reduce(min),
    );
  }

  Future<_Delivery> _gone(QueuedMutation m, String errorCode) async {
    if (!(await _store.readQueue()).any((q) => q.id == m.id)) {
      return _Delivery.merged;
    }
    final rebase = _registry[m.type]!.rebase!;
    final all = await _together(
      m,
      rebase,
      (c) => c.kind == ConflictKind.stale || c.errorCode == errorCode,
    );
    if (all.deletion case final deletion?) {
      await _deleteWithEditToRestore(deletion, m, all);
      return _Delivery.merged;
    }
    if (all.combined.ours.isNotEmpty) {
      await _keep(
        _record(
          all.combined.toMutation(m, rebase),
          kind: ConflictKind.rejected,
          errorCode: errorCode,
        ),
        all.conflicts,
      );
    }
    await _absorb(m, all);
    await _dropQueued([m]);
    return _Delivery.conflict;
  }

  /// 宣告「被拒絕時入庫」的類型存進衝突待處理；刪除撞到 STALE 且回應附上
  /// 伺服器目前那筆時，存成「刪除與修改衝突」讓人選仍要刪除或保留對方的。
  Future<_Delivery> _rejected(QueuedMutation m, ApiError e) async {
    final spec = _registry[m.type];
    if (m.method == 'PATCH' && e.status == 404 && spec?.rebase != null) {
      return _gone(m, e.code);
    }
    final inner = e.payload?['error'];
    final current = inner is Map ? inner['current'] : null;
    final reason = inner is Map ? inner['reason'] : null;
    if (m.method == 'DELETE' && e.code == 'STALE_ENTRY' && current is Map) {
      await _askBeforeDelete(m, current.cast<String, dynamic>());
      return _Delivery.conflict;
    }
    final dropped = [m];
    var rejected = m;
    if (m.method == 'PUT') {
      final later = await _after(m);
      dropped.addAll(later);
      if (later.any((q) => q.method == 'DELETE')) {
        await _dropQueued(dropped);
        return _Delivery.merged;
      }
      rejected = _withLaterFields(m, later);
    }
    if (spec != null && spec.keepWhenRejected) {
      if (m.method != 'PATCH') await _clearRejected(m.path, m.method);
      await _store.appendConflict(
        _record(
          rejected,
          kind: ConflictKind.rejected,
          errorCode: e.code,
          reason: reason is String ? reason : null,
        ),
      );
    }
    if (m.editToRestore case final editToRestore?)
      await _enqueue(editToRestore);
    if (m.method == 'PATCH' && spec?.rebase != null) {
      await _forgetRejected(m, spec!.rebase!);
    }
    await _dropQueued(dropped);
    return _Delivery.conflict;
  }

  Future<void> _askBeforeDelete(
    QueuedMutation m,
    Map<String, dynamic> current,
  ) async {
    final replaced = [
      for (final c in await _conflictsAt(m.path))
        if (c.kind != ConflictKind.rejected) c,
    ];
    await _keep(
      _record(
        m,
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
      replaced,
    );
    await _dropQueued([m]);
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

  Future<void> _forgetRejected(
    QueuedMutation m,
    OfflineRebaseSpec rebase,
  ) async {
    final edits = [
      m,
      ...(await _after(m)).takeWhile((q) => q.method == 'PATCH'),
    ];
    final fields = queuedEdits(edits, rebase);
    for (var i = 1; i < edits.length; i++) {
      final next = fields[i].afterRejected(fields.first);
      if (next == null) continue;
      if (next.ours.isEmpty) {
        await _dropQueued([edits[i]]);
      } else {
        await _store.replaceMutation(next.toMutation(edits[i], rebase));
      }
    }
  }

  ConflictRecord _record(
    QueuedMutation m, {
    ConflictKind kind = ConflictKind.stale,
    String? errorCode,
    String? reason,
    Map<String, dynamic> theirs = const {},
    int? newVersion,
    List<String> conflictFields = const [],
    QueuedMutation? editToRestore,
  }) => ConflictRecord(
    id: m.id,
    kind: kind,
    errorCode: errorCode,
    reason: reason,
    method: m.method,
    type: m.type,
    path: m.path,
    body: m.body,
    args: m.args,
    cacheKey: m.cacheKey,
    ours: _registry[m.type]?.rebase?.ours(m.args) ?? const {},
    theirs: theirs,
    newVersion: newVersion,
    conflictFields: conflictFields,
    createdAt: m.createdAt,
    base: m.base,
    entered: m.entered,
    editToRestore: editToRestore,
  );

  static final _tripIdRe = RegExp(r'/trips/([^/]+)/');

  // ─────────────────────────────────────────────────────────────────────────
  // 衝突解決 API(供 T10 衝突 UI 呼叫)
  // ─────────────────────────────────────────────────────────────────────────

  /// 衝突解決：用離線版本。選擇先排進佇列再送出，離線或中途關閉都不會遺失；
  /// 紀錄在選擇之後換過內容就不套用並回傳 false。
  Future<bool> resolveConflictKeepOurs(ConflictRecord seen) =>
      _resolve(seen, (c) {
        final rebase = _registry[c.type]?.rebase;
        if (c.kind == ConflictKind.deleteStale) {
          return _asQueued(c).copyWith(
            query: {'expectedVersion': c.newVersion},
            args: {...c.args, 'expectedVersion': c.newVersion},
            editToRestore: () => c.editToRestore,
          );
        }
        if (c.kind == ConflictKind.rejected || rebase == null) {
          return _asQueued(c);
        }
        return _chosen(
          c,
          FieldEdit.ofConflict(
            c,
          ).withWholeGroups(c.conflictFields, rebase.fieldGroups),
          rebase,
        );
      });

  /// 衝突解決：衝突的欄位採用對方的，只有我改到的欄位照樣送出；刪除衝突則保留
  /// 那筆，刪除前的修改重新送出。
  Future<bool> resolveConflictMergeTheirs(ConflictRecord seen) =>
      _resolve(seen, (c) {
        final rebase = _registry[c.type]?.rebase;
        if (c.editToRestore case final editToRestore?) return editToRestore;
        if (c.kind != ConflictKind.stale || rebase == null) return null;
        if (c.base == null) return null;
        return _chosen(
          c,
          FieldEdit.ofConflict(c).without(c.conflictFields),
          rebase,
        );
      });

  /// 衝突解決：放棄這次的離線改動（純本機，不會失敗）。
  Future<bool> resolveConflictKeepTheirs(ConflictRecord seen) =>
      _resolve(seen, (_) => null);

  /// 修正後另外存好了：移除看過的內容，之後才併進來的修改留著。
  Future<void> resolveConflictFixed(ConflictRecord seen) =>
      _withQueueLock(() async {
        final now = (await _conflictsAt(
          seen.path,
        )).where((c) => c.id == seen.id).firstOrNull;
        if (now == null) return;
        final rebase = _registry[now.type]?.rebase;
        if (rebase == null || now.sameContent(seen)) {
          return _store.removeConflict(now.id);
        }
        final fixed = FieldEdit.ofConflict(seen);
        final left = FieldEdit.ofConflict(
          now,
        ).withoutSettledBy(fixed, orSame: true);
        if (left != null) await _keepUnsettled(now, left, fixed, rebase);
      });

  QueuedMutation? _chosen(
    ConflictRecord c,
    FieldEdit edit,
    OfflineRebaseSpec rebase,
  ) {
    final chosen = edit.ontoCloud(c.theirs);
    return chosen.ours.isEmpty
        ? null
        : chosen.toMutation(_asQueued(c), rebase, version: c.newVersion);
  }

  Future<bool> _resolve(
    ConflictRecord seen,
    QueuedMutation? Function(ConflictRecord now) choose,
  ) async {
    var queued = false;
    final applied = await _withQueueLock(() async {
      final now = (await _conflictsAt(
        seen.path,
      )).where((c) => c.id == seen.id).firstOrNull;
      if (now == null || !now.sameContent(seen)) return false;
      if (choose(now) case final chosen?) {
        await _store.appendMutation(chosen.copyWith(id: _newId()));
        queued = true;
      }
      await _store.removeConflict(now.id);
      return true;
    });
    if (!queued) return applied;
    try {
      await flushQueue();
    } on Exception {
      _queueFlushRequests.add(null);
    }
    return applied;
  }

  /// ConflictRecord → QueuedMutation(重新 rebase / 入佇列用)。
  /// base 沿用原始離線 base,讓重新 rebase 的 dirty 判斷正確(只比對/重送使用者
  /// 真正改過的欄位)。
  QueuedMutation _asQueued(ConflictRecord c) {
    final expected = c.args['expectedVersion'];
    return QueuedMutation(
      id: c.id,
      method: c.method,
      path: c.path,
      query: c.method == 'DELETE' && expected != null
          ? {'expectedVersion': expected}
          : null,
      body: c.body,
      type: c.type,
      cacheKey: c.cacheKey,
      args: c.args,
      createdAt: c.createdAt,
      base: c.base,
      entered: c.entered,
    );
  }

  /// 依佇列順序套用同資源 patch，並同步規格宣告的單筆資源快取。
  /// patcher 以穩定 tempId 保持冪等，因此 queue 已寫、cache 尚未寫就崩潰時，
  /// stale leg 仍可安全重播而不會重複新增。
  Future<Object?> _applyPendingPatches(String key, Object? base) async {
    final queue = await _store.readQueue();
    var result = base;
    for (final mutation in queue) {
      final spec = _registry[mutation.type];
      if (spec == null) continue;
      final sameResource = mutation.cacheKey == key;
      final detailResource =
          mutation.cacheKey != key &&
          spec.detailCacheKey?.call(mutation.path) == key;
      if (sameResource || detailResource) {
        result = spec.patch(result, {
          ...mutation.args,
          'expectedVersion': ?mutation.expectedVersion,
        });
      }
    }
    return result;
  }
}
