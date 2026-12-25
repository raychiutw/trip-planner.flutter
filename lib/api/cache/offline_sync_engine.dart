/// 離線佇列引擎:樂觀入佇列、重連 flush、STALE_ENTRY 三方 rebase、衝突解決。
///
/// 只認兩樣東西:一個會送請求的函式([OfflineSend])與一個 [CacheStore]。
/// 測試用 function literal 當 send 就能驅動,不需要 dio。決策(ADR-0006 快取層級、
/// ADR-0007 rebase 政策)不變,這裡只是把程式碼從 ApiClient 搬到自己的 module。
library;

import 'dart:async';

import '../api_error.dart';
import 'cache_keys.dart';
import 'cache_store.dart';
import 'flush_policy.dart';
import 'offline_op.dart';
import 'optimistic_patchers.dart' show snakeToCamel;
import 'rebase_merge.dart';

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

/// rebase 單筆結果:成功重送 / 真衝突已入庫 / 離線中止 / 重送暫時失敗待下次。
enum RebaseOutcome { synced, conflict, offline, retryLater }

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

  final OfflineSend _send;
  final CacheStore _store;
  final OfflineOpRegistry _registry;
  int _mutationCounter = 0;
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
    return CacheEntry(data: patched, cachedAt: cached.cachedAt);
  });

  /// 將網路 fresh 與仍在佇列中的 patch 合成同一份畫面及快取資料。
  Future<Object?> reconcileFresh(String key, Object? fresh) => _withQueueLock(
    () async {
      final patched = await _applyPendingPatches(key, fresh);
      final isEmpty = patched == null || (patched is String && patched.isEmpty);
      if (!isEmpty) await _store.writeResponse(key, patched);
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
    final base = optimistic.spec.rebase?.pick(current?.data, optimistic.args);
    await store.appendMutation(
      QueuedMutation(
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
      ),
    );
    final patched = optimistic.spec.patch(current?.data, args);
    // null 代表無 base 可 patch(該資源未快取)→ 不寫,僅留佇列待 flush。
    if (patched != null) {
      await store.writeResponse(optimistic.cacheKey, patched);
    }
  }

  /// 重連後依序重播離線佇列。成功 → 移除(_send 已 evict 受影響快取);
  /// 409 STALE_ENTRY 且規格可 rebase → 重抓 server 真相
  /// 三方 merge:無衝突重送(帶新 version)、有衝突入 conflict store 並上報;
  /// 其他 HTTP 錯誤(409 非 STALE / 400 / 404 等永久無效)→ 上報並移除;
  /// 5xx / 401 / 403 / 連線錯誤 → 中止並保留剩餘佇列(下次再試)。重入時直接回 empty。
  Future<FlushResult> flushQueue() async {
    final store = _store;
    final shouldStart = await _withQueueLock(() async {
      if (_flushing) {
        _flushAgain = true;
        return false;
      }
      _flushing = true;
      _flushAgain = false;
      return true;
    });
    if (!shouldStart) return FlushResult.empty;
    // [P1] 同一輪 flush 內,同 cacheKey 的整包重抓只打一次(同 trip 多筆 STALE 共用)。
    final refetchCache = <String, Future<Object?>>{};
    try {
      final conflicts = <QueuedMutation>[];
      var synced = 0;
      while (true) {
        await _withQueueLock(() async {
          _flushAgain = false;
        });
        final queued = await store.readQueue();
        final remainingByPath = <String, int>{};
        for (final mutation in queued) {
          remainingByPath.update(
            mutation.path,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
        for (final queuedMutation in queued) {
          final m = (await store.readQueue())
              .where((q) => q.id == queuedMutation.id)
              .firstOrNull;
          if (m == null) continue;
          remainingByPath[m.path] = remainingByPath[m.path]! - 1;
          try {
            final saved = await _send(
              m.method,
              m.path,
              body: m.body,
              query: m.query,
            );
            await _continueFrom(m, m.expectedVersion, saved);
            await _removeQueuedMutation(store, m);
            synced++;
            if (remainingByPath[m.path]! > 0) {
              refetchCache.remove(m.cacheKey);
            }
          } on ApiError catch (e) {
            await _notSaved(m);
            final action = classifyFlushError(
              e,
              rebasable: _registry[m.type]?.rebase != null,
              deleting: m.method == 'DELETE',
            );
            if (action == FlushErrorAction.rebase) {
              final outcome = await _tryRebase(
                m,
                refetchCache,
                evictAfterSuccess: false,
              );
              if (outcome == RebaseOutcome.synced) {
                await _removeQueuedMutation(store, m);
                synced++;
                if (remainingByPath[m.path]! > 0) {
                  refetchCache.remove(m.cacheKey);
                }
              } else if (outcome == RebaseOutcome.conflict) {
                await _removeQueuedMutation(store, m);
                conflicts.add(m);
              } else {
                break; // offline / retryLater → 保留佇列待下次
              }
            } else if (action == FlushErrorAction.retryLater) {
              break;
            } else if (action == FlushErrorAction.synced) {
              await _removeQueuedMutation(store, m);
              synced++;
            } else {
              conflicts.add(m);
              await _keepRejected(m, e.code, error: e);
              await _removeQueuedMutation(store, m);
            }
          } on OfflineSendFailure catch (e) {
            if (e.isOffline) break;
            Error.throwWithStackTrace(e.cause, e.stackTrace);
          }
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
    }
  }

  Future<void> _continueFrom(QueuedMutation m, int? sent, Object? saved) async {
    final version = saved is Map ? (saved['version'] as num?)?.toInt() : null;
    if (version == null || sent == null) return;
    await _updateLater(
      m,
      (later) => later.expectedVersion == sent
          ? later.withExpectedVersion(version)
          : null,
    );
  }

  Future<void> _notSaved(QueuedMutation m) async {
    final seen = m.expectedVersion;
    if (seen == null) return;
    await _updateLater(
      m,
      (later) => (later.expectedVersion ?? seen) > seen
          ? later.withExpectedVersion(seen)
          : null,
    );
  }

  Future<void> _updateLater(
    QueuedMutation m,
    QueuedMutation? Function(QueuedMutation later) update,
  ) => _withQueueLock(() async {
    final queue = await _store.readQueue();
    for (final later in queue.skipWhile((q) => q.id != m.id).skip(1)) {
      if (later.path != m.path) continue;
      if (update(later) case final next?) await _store.replaceMutation(next);
    }
  });

  /// queue mutation（成功或永久拒絕）先在同一臨界區移除；只有該 cacheKey
  /// 已沒有後續 pending 時才 eviction。如此同資源新編輯能先從完整樂觀 cache
  /// 擷取 rebase base，最後一筆被拒絕時也不會留下孤兒 optimistic cache。
  Future<void> _removeQueuedMutation(
    CacheStore store,
    QueuedMutation mutation,
  ) => _withQueueLock(() async {
    await store.removeMutation(mutation.id);
    final queue = await store.readQueue();
    if (!queue.any((pending) => pending.cacheKey == mutation.cacheKey)) {
      await evictForMutation(
        _store,
        mutation.method,
        mutation.path,
        mutation.body,
      );
    }
  });

  /// STALE 重抓 server 真相 → 三方 merge → 無衝突重送 / 有衝突入 conflict store。
  Future<RebaseOutcome> _tryRebase(
    QueuedMutation m,
    Map<String, Future<Object?>> refetchCache, {
    bool evictAfterSuccess = true,
  }) async {
    final store = _store;
    final rebase = _registry[m.type]?.rebase;
    final tripId = _tripIdFromPath(m.path);
    if (rebase == null || tripId == null) return RebaseOutcome.conflict;
    final Object? fresh;
    try {
      fresh = await refetchCache.putIfAbsent(m.cacheKey, () {
        final refetch = rebase.refetch(tripId);
        return _send('GET', refetch.path, query: refetch.query);
      });
    } on OfflineSendFailure catch (e) {
      return e.isOffline ? RebaseOutcome.offline : RebaseOutcome.conflict;
    }
    final theirs = rebase.pick(fresh, m.args);
    if (theirs == null) {
      // row 可能已被刪
      await _keepRejected(m, 'DATA_NOT_FOUND');
      return RebaseOutcome.conflict;
    }
    final newVersion = (theirs.remove('version') as num?)?.toInt();
    final ours = rebase.ours(m.args);
    final conflictFields = rebaseMerge(
      m.base,
      ours,
      theirs,
      groups: rebase.fieldGroups,
    );
    // newVersion 缺失(server row 無 version,異常)→ 無法安全重送(會送回舊
    // expectedVersion 造成永久 STALE livelock)→ 當衝突上報,交使用者處理。
    // conflictFields 可能為空(僅 version 異常),此時退而標記所有 ours 欄位。
    if (newVersion == null) {
      await store.appendConflict(
        _conflictFor(
          m,
          ours,
          theirs,
          0,
          conflictFields.isEmpty ? ours.keys.toList() : conflictFields,
        ),
      );
      return RebaseOutcome.conflict;
    }
    if (conflictFields.isEmpty) {
      try {
        final saved = await _send(
          m.method,
          m.path,
          body: rebasedBody(m.base, ours, m.body, newVersion),
          query: m.query,
        );
        await _continueFrom(m, newVersion, saved);
        if (evictAfterSuccess) {
          await evictForMutation(store, m.method, m.path, m.body);
        }
        return RebaseOutcome.synced;
      } on ApiError catch (e) {
        if (classifyFlushError(e, rebasable: true) != FlushErrorAction.drop) {
          return RebaseOutcome.retryLater;
        }
        await _keepRejected(m, e.code, error: e);
        return RebaseOutcome.conflict;
      } on OfflineSendFailure catch (e) {
        return e.isOffline ? RebaseOutcome.offline : RebaseOutcome.retryLater;
      }
    }
    await store.appendConflict(
      _conflictFor(m, ours, theirs, newVersion, conflictFields),
    );
    return RebaseOutcome.conflict;
  }

  /// 宣告「被拒絕時入庫」的類型存進衝突待處理；刪除撞到 STALE 且回應附上
  /// 伺服器目前那筆時，存成「刪除與修改衝突」讓人選仍要刪除或保留對方的。
  Future<void> _keepRejected(
    QueuedMutation m,
    String errorCode, {
    ApiError? error,
  }) async {
    final spec = _registry[m.type];
    if (spec == null || !spec.keepWhenRejected) return;
    final inner = error?.payload?['error'];
    final current = inner is Map ? inner['current'] : null;
    final reason = inner is Map ? inner['reason'] : null;
    final deleteStale =
        m.method == 'DELETE' && errorCode == 'STALE_ENTRY' && current is Map;
    await _store.appendConflict(
      ConflictRecord(
        id: m.id,
        kind: deleteStale ? ConflictKind.deleteStale : ConflictKind.rejected,
        errorCode: errorCode,
        reason: reason is String ? reason : null,
        method: m.method,
        type: m.type,
        path: m.path,
        body: m.body,
        args: m.args,
        cacheKey: m.cacheKey,
        ours: spec.rebase?.ours(m.args) ?? const {},
        theirs: deleteStale ? current.cast<String, dynamic>() : const {},
        newVersion: deleteStale ? (current['version'] as num?)?.toInt() : null,
        conflictFields: const [],
        createdAt: m.createdAt,
        base: m.base,
      ),
    );
  }

  /// 由單筆 mutation + 三方 merge 結果組 ConflictRecord(真衝突與 version 缺失共用)。
  ConflictRecord _conflictFor(
    QueuedMutation m,
    Map<String, dynamic> ours,
    Map<String, dynamic> theirs,
    int newVersion,
    List<String> conflictFields,
  ) => ConflictRecord(
    id: m.id,
    method: m.method,
    type: m.type,
    path: m.path,
    body: m.body,
    args: m.args,
    cacheKey: m.cacheKey,
    ours: ours,
    theirs: theirs,
    newVersion: newVersion,
    conflictFields: conflictFields,
    createdAt: m.createdAt,
    base: m.base, // 「保留你的」重送時據此只送 dirty 欄位
  );

  static final _tripIdRe = RegExp(r'/trips/([^/]+)/');
  String? _tripIdFromPath(String path) => _tripIdRe.firstMatch(path)?.group(1);

  // ─────────────────────────────────────────────────────────────────────────
  // 衝突解決 API(供 T10 衝突 UI 呼叫)
  // ─────────────────────────────────────────────────────────────────────────

  /// 衝突解決:保留離線版本 → 重送原 body(換上 newVersion)。
  /// 成功才 removeConflict;離線 → 往上拋保留衝突記錄;
  /// 再 409 STALE → 重新 rebase(同 flushQueue 邏輯)。
  Future<void> resolveConflictKeepOurs(ConflictRecord c) async {
    if (c.kind == ConflictKind.deleteStale) return _deleteAnyway(c);
    final store = _store;
    try {
      await _send(
        c.method,
        c.path,
        body: c.kind == ConflictKind.rejected
            ? c.body
            : rebasedBody(c.base, c.ours, c.body, c.newVersion),
      );
      await evictForMutation(store, c.method, c.path, c.body);
      await store.removeConflict(c.id);
    } on ApiError catch (e) {
      if (e.status == 409 && e.code == 'STALE_ENTRY') {
        await store.removeConflict(c.id);
        final outcome = await _tryRebase(
          _asQueued(c),
          <String, Future<Object?>>{},
        );
        // synced → 已解;conflict → _tryRebase 內已重新 appendConflict;
        // offline/retryLater → 重新入主佇列待下次 flush。
        if (outcome == RebaseOutcome.offline ||
            outcome == RebaseOutcome.retryLater) {
          await store.appendMutation(_asQueued(c));
        }
        return;
      }
      rethrow; // 其他 4xx → 往上報給呼叫端
    } on OfflineSendFailure catch (e) {
      // 連線失敗保留衝突記錄，並把原例外交回畫面。
      Error.throwWithStackTrace(e.cause, e.stackTrace);
    }
  }

  /// 刪除與修改衝突選「仍要刪除」：帶對方的版本重送刪除。又被改過就換成最新的
  /// 衝突；那筆已不存在視為已刪除。
  Future<void> _deleteAnyway(ConflictRecord c) async {
    try {
      await _send('DELETE', c.path, query: {'expectedVersion': c.newVersion});
      await evictForMutation(_store, 'DELETE', c.path, null);
      await _store.removeConflict(c.id);
    } on ApiError catch (e) {
      if (e.status == 404) {
        await evictForMutation(_store, 'DELETE', c.path, null);
        await _store.removeConflict(c.id);
        return;
      }
      if (e.status == 409 && e.code == 'STALE_ENTRY') {
        await _store.removeConflict(c.id);
        await _keepRejected(_asQueued(c), e.code, error: e);
        return;
      }
      rethrow;
    } on OfflineSendFailure catch (e) {
      Error.throwWithStackTrace(e.cause, e.stackTrace);
    }
  }

  /// 衝突解決:採用 server 版本 → 丟棄離線改動(純本機,不會失敗)。
  Future<void> resolveConflictKeepTheirs(ConflictRecord c) =>
      _store.removeConflict(c.id);

  /// 衝突解決：衝突的欄位採用對方的，只有我改到的欄位照樣送出；沒有這種欄位時等同
  /// [resolveConflictKeepTheirs]。
  Future<void> resolveConflictMergeTheirs(ConflictRecord c) {
    final fields = autoMergedFields(c).toSet();
    if (fields.isEmpty) return resolveConflictKeepTheirs(c);
    Object? only(Object? body) => body is! Map
        ? body
        : <String, dynamic>{
            for (final e in body.entries)
              if (e.key == 'expectedVersion' ||
                  fields.contains(snakeToCamel(e.key as String)))
                e.key as String: e.value,
          };
    return resolveConflictKeepOurs(
      ConflictRecord(
        id: c.id,
        method: c.method,
        type: c.type,
        path: c.path,
        body: only(c.body),
        args: {
          ...c.args,
          if (c.args['body'] case final Map<dynamic, dynamic> body)
            'body': only(body),
        },
        cacheKey: c.cacheKey,
        ours: {
          for (final e in c.ours.entries)
            if (fields.contains(e.key)) e.key: e.value,
        },
        theirs: c.theirs,
        newVersion: c.newVersion,
        conflictFields: const [],
        createdAt: c.createdAt,
        base: c.base,
      ),
    );
  }

  /// ConflictRecord → QueuedMutation(重新 rebase / 入佇列用)。
  /// base 沿用原始離線 base,讓重新 rebase 的 dirty 判斷正確(只比對/重送使用者
  /// 真正改過的欄位);c.base 為 null(降級)→ 全送 last-write-wins,可接受。
  QueuedMutation _asQueued(ConflictRecord c) => QueuedMutation(
    id: c.id,
    method: c.method,
    path: c.path,
    body: c.body,
    type: c.type,
    cacheKey: c.cacheKey,
    args: c.args,
    createdAt: c.createdAt,
    base: c.base, // 原始離線 base 供 dirty-aware 三方 merge
  );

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
        result = spec.patch(result, mutation.args);
      }
    }
    return result;
  }
}
