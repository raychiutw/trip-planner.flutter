/// 離線佇列引擎:樂觀入佇列、重連 flush、STALE_ENTRY 三方 rebase、衝突解決。
///
/// 只認兩樣東西:一個會送請求的函式([OfflineSend])與一個 [CacheStore]。
/// 測試用 function literal 當 send 就能驅動,不需要 dio。決策(ADR-0006 快取層級、
/// ADR-0007 rebase 政策)不變,這裡只是把程式碼從 ApiClient 搬到自己的 module。
///
/// 這裡只管送出與重試的順序；鎖與佇列在 offline_queue，畫面快取在 optimistic_cache，
/// 存好之後的收尾在 saved_edits，沒存進去的處理在 unsaved_edits，使用者的選擇在
/// conflict_choice。
library;

import 'dart:async';

import '../api_error.dart';
import 'cache_store.dart';
import 'conflict_choice.dart';
import 'flush_policy.dart';
import 'offline_op.dart';
import 'offline_queue.dart';
import 'optimistic_cache.dart';
import 'saved_edits.dart';
import 'unsaved_edits.dart';

export 'offline_queue.dart' show evictForMutation;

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

/// 同步輪次裡送出一筆時的狀態：快取是哪一代，以及這一輪已重抓過的整包內容。
typedef _Round = ({int generation, Map<String, Future<Object?>> refetched});

/// 管理離線佇列、樂觀快取與 OCC 衝突；只依賴送出函式與持久化快取。
class OfflineSyncEngine {
  /// [send] 由 transport 注入；引擎自行處理快取與佇列副作用。
  OfflineSyncEngine({
    required OfflineSend send,
    required CacheStore store,
    required OfflineOpRegistry registry,
  }) : _send = send,
       _store = store,
       _registry = registry,
       _queue = OfflineQueue(store),
       _cache = OptimisticCache(store, registry);

  final OfflineSend _send;
  final CacheStore _store;
  final OfflineOpRegistry _registry;
  final OfflineQueue _queue;
  final OptimisticCache _cache;
  final _notAdopted = StreamController<NotAdopted>.broadcast();
  late final SavedEdits _saved = SavedEdits(
    _registry,
    onNotAdopted: _notAdopted.add,
  );
  late final UnsavedEdits _unsaved = UnsavedEdits(_registry, _saved);
  final Map<String, Future<void>> _mutationResourceTails = {};

  /// 新寫入排在 idle queue 後時通知同步層；由同步層統一處理結果、錯誤與 provider refresh。
  Stream<void> get queueFlushRequests => _queue.flushRequests;

  /// 較早的輸入因後來的存檔而沒有採用時發出。
  Stream<NotAdopted> get notAdopted => _notAdopted.stream;

  /// 在佇列臨界區讀 stale，並補回當機前已入隊但尚未寫入快取的 patch。
  Future<CacheEntry?> readStale(String key) =>
      _queue.locked((queue) => _cache.read(queue, key));

  /// 將網路 fresh 與仍在佇列中的 patch 合成同一份畫面及快取資料。
  /// 請求送出後快取清掉過（[generation] 已不同）就不寫入。
  Future<Object?> reconcileFresh(
    String key,
    Object? fresh, {
    int? generation,
  }) async =>
      await _queue.lockedSince<Object?>(
        generation ?? _store.generation,
        (queue) => _cache.reconcile(queue, key, fresh),
      ) ??
      fresh;

  /// 離線新增的 [id] 存好後，換成伺服器給的編號；其他編號原樣回傳。
  int currentId(int id) => _cache.currentId(id);

  /// [path] 裡已存好的臨時編號換成伺服器給的編號。
  String currentPath(String path) => _cache.currentPath(path);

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
    final generation = _store.generation;
    // 只有等待同資源前一筆寫入時才預先保存快取；一般 enqueue 仍在
    // queue lock 內讀取，避免與 flush 收尾的 eviction 交錯。
    final cachedBeforeWait =
        _mutationResourceTails.containsKey(optimistic.cacheKey)
        ? _store.readResponse(optimistic.cacheKey)
        : null;
    return _withMutationResourceLock(optimistic.cacheKey, () async {
      final fallback = await cachedBeforeWait;
      if (_store.generation != generation) throw _signedOut;
      Write write() => _cache.current((
        path: path,
        body: body,
        query: query,
        op: optimistic,
      ));
      Future<void> enqueue(LockedQueue queue) =>
          _cache.enqueue(queue, method, write(), fallback: fallback);
      final prepared = await _queue.lockedSince(generation, (queue) async {
        final pending = await queue.mutations();
        if (pending.any((m) => m.cacheKey == optimistic.cacheKey)) {
          await enqueue(queue);
          return (direct: null, needsFlush: !queue.flushing);
        }
        final direct = await _cache.describe(
          queue,
          method,
          write(),
          fallback: fallback,
        );
        return (direct: direct, needsFlush: false);
      });
      if (prepared == null) throw _signedOut;
      final direct = prepared.direct;
      if (direct == null) {
        if (prepared.needsFlush) _queue.requestFlush();
        return null;
      }
      if (_store.generation != generation) throw _signedOut;
      try {
        final result = await _sendDirect(direct);
        await _queue.lockedSince(generation, (queue) async {
          if (method == 'DELETE') return _saved.deleted(queue, direct.path);
          await _cache.saved(direct, result);
          await _saved.direct(queue, direct);
        });
        if (_store.generation == generation) {
          await evictForMutation(_store, method, direct.path, body);
        }
        return result;
      } on OfflineSendFailure catch (e) {
        if (!e.isOffline || _store.generation != generation) {
          Error.throwWithStackTrace(e.cause, e.stackTrace);
        }
        await _queue.lockedSince(generation, enqueue);
        return null;
      }
    });
  }

  Future<Object?> _sendOut(QueuedMutation m) {
    final outgoing = m.outgoing;
    return _send(m.method, m.path, body: outgoing.body, query: outgoing.query);
  }

  /// 連線直接送出 [m]。刪除被版本擋下時重抓比對：內容沒變就用新版本再送，已經不在就算完成，
  /// 其餘原樣丟出。
  Future<Object?> _sendDirect(QueuedMutation m) async {
    try {
      return await _sendOut(m);
    } on ApiError catch (e, stackTrace) {
      final spec = _registry[m.type]!;
      if (e.code != staleEntry ||
          m.method != 'DELETE' ||
          spec.refetch == null) {
        rethrow;
      }
      final Object? fresh;
      try {
        fresh = await _fetchLatest(m);
      } on Exception {
        Error.throwWithStackTrace(e, stackTrace);
      }
      final current = spec.pick!(fresh, m.args);
      if (current == null) return null;
      final next = _unsaved.unchangedDeletion(m, current);
      if (next == null) rethrow;
      return _sendOut(next);
    }
  }

  static const _signedOut = ApiError(
    status: 401,
    code: 'AUTH_REQUIRED',
    message: '已登出，這次的變更沒有送出。',
  );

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

  /// 重連後依序重播離線佇列。成功 → 移除(_send 已 evict 受影響快取);
  /// 409 STALE_ENTRY 且規格可 rebase → 重抓 server 真相
  /// 三方 merge:無衝突重送(帶新 version)、有衝突入 conflict store 並上報;
  /// 其他 HTTP 錯誤(409 非 STALE / 400 / 404 等永久無效)→ 上報並移除;
  /// 5xx / 429 → 同一個 cacheKey 後面的先保留,其他行程照送;401 / 連線錯誤 → 中止並
  /// 保留剩餘佇列(下次再試)。途中快取被清掉(登出)時,之後才到的結果一律不寫入。
  /// 重入時等進行中的那一輪結束再回 empty。
  Future<FlushResult> flushQueue() async {
    // [P1] 同一輪 flush 內,同 cacheKey 的整包重抓只打一次(同 trip 多筆 STALE 共用)。
    final refetchCache = <String, Future<Object?>>{};
    final conflicts = <QueuedMutation>[];
    var synced = 0;
    await _queue.flush(() async {
      refetchCache.clear();
      final waiting = <String>{};
      for (final queued in await _store.readQueue()) {
        if (waiting.contains(queued.cacheKey)) continue;
        final generation = _store.generation;
        final m = await _queue.lockedSince(generation, (queue) async {
          await _unsaved.adoptOlderFormat(queue, queued.path);
          return (await queue.mutations())
              .where((q) => q.id == queued.id)
              .firstOrNull;
        });
        if (m == null) continue;
        final delivery = await _deliver(m, (
          generation: generation,
          refetched: refetchCache,
        ));
        if (delivery == Delivery.stopped) break;
        if (delivery == Delivery.retryLater) waiting.add(m.cacheKey);
        if (delivery == Delivery.synced) synced++;
        if (delivery == Delivery.conflict) conflicts.add(m);
      }
    });
    return FlushResult(synced: synced, conflicts: conflicts);
  }

  Future<Delivery> _deliver(
    QueuedMutation m,
    _Round round, {
    bool rebased = false,
  }) async {
    if (_store.generation != round.generation) return Delivery.stopped;
    try {
      final saved = await _sendOut(m);
      final more = await _queue.lockedSince(round.generation, (q) async {
        await _cache.saved(m, saved);
        return _saved.fromQueue(q, m, saved);
      });
      if (more ?? false) round.refetched.remove(m.cacheKey);
      return Delivery.synced;
    } on ApiError catch (e) {
      await _queue.lockedSince(
        round.generation,
        (q) => _unsaved.holdVersion(q, m),
      );
      return _notSaved(m, e, round, rebased: rebased);
    } on OfflineSendFailure catch (e) {
      if (e.isOffline) return Delivery.stopped;
      Error.throwWithStackTrace(e.cause, e.stackTrace);
    }
  }

  Future<Delivery> _notSaved(
    QueuedMutation m,
    ApiError e,
    _Round round, {
    required bool rebased,
  }) async {
    final action = classifyFlushError(
      e,
      rebasable: _refetchOf(m) != null,
      deleting: m.method == 'DELETE',
    );
    switch (action) {
      case FlushErrorAction.stop:
        return Delivery.stopped;
      case FlushErrorAction.retryLater:
        return Delivery.retryLater;
      case FlushErrorAction.synced:
        await _queue.lockedSince(
          round.generation,
          (q) => _saved.fromQueue(q, m, null),
        );
        return Delivery.synced;
      case FlushErrorAction.rebase:
        return rebased ? Delivery.retryLater : _rebase(m, round);
      case FlushErrorAction.drop:
        Object? cloud;
        if (await _queue.lockedSince(
              round.generation,
              (q) => _unsaved.isRestoredLater(q, m),
            ) ??
            false) {
          try {
            cloud = await _latest(m, round);
          } on OfflineSendFailure catch (e) {
            return e.isOffline ? Delivery.stopped : Delivery.retryLater;
          } on ApiError catch (e) {
            final failed = classifyFlushError(e, rebasable: false);
            if (failed == FlushErrorAction.stop) return Delivery.stopped;
            if (failed == FlushErrorAction.retryLater) {
              return Delivery.retryLater;
            }
          }
        }
        final outcome = await _queue.lockedSince(
          round.generation,
          (q) => _unsaved.rejected(q, m, e, cloud: cloud),
        );
        return outcome ?? Delivery.stopped;
    }
  }

  /// 某筆資料已在佇列之外刪除成功：移除它的舊衝突與還沒送出的修改。
  /// 請求送出後快取清掉過（[generation] 已不同）就不動。
  Future<void> rowDeleted(String path, {required int generation}) =>
      _queue.lockedSince(generation, (queue) => _saved.deleted(queue, path));

  Future<Object?> _latest(QueuedMutation m, _Round round) =>
      round.refetched.putIfAbsent(m.cacheKey, () => _fetchLatest(m));

  OfflineRefetch Function(String tripId)? _refetchOf(QueuedMutation m) {
    final spec = _registry[m.type];
    return spec?.rebase?.refetch ?? spec?.refetch;
  }

  Future<Object?> _fetchLatest(QueuedMutation m) {
    final tripId = _tripIdRe.firstMatch(m.path)!.group(1)!;
    final refetch = _refetchOf(m)!(tripId);
    return _send('GET', refetch.path, query: refetch.query);
  }

  /// STALE 重抓 server 真相 → 三方 merge → 無衝突重送 / 有衝突入 conflict store。
  Future<Delivery> _rebase(QueuedMutation m, _Round round) async {
    final rebase = _registry[m.type]!.rebase;
    final Object? fresh;
    try {
      fresh = await _latest(m, round);
    } on OfflineSendFailure catch (e) {
      return e.isOffline ? Delivery.stopped : Delivery.retryLater;
    } on ApiError catch (e) {
      return _notSaved(m, e, round, rebased: true);
    }
    final compared = await _queue.lockedSince(
      round.generation,
      (queue) => rebase == null
          ? _unsaved.staleDeletion(queue, m, fresh)
          : _unsaved.stale(queue, m, fresh, rebase),
    );
    return switch (compared) {
      null => Delivery.stopped,
      (:final outcome, resend: null) => outcome,
      (outcome: _, :final resend?) => _deliver(resend, round, rebased: true),
    };
  }

  static final _tripIdRe = RegExp(r'/trips/([^/]+)/');

  // ─────────────────────────────────────────────────────────────────────────
  // 衝突解決 API(供 T10 衝突 UI 呼叫)
  // ─────────────────────────────────────────────────────────────────────────

  /// 衝突解決：用離線版本。選擇先排進佇列再送出，離線或中途關閉都不會遺失；
  /// 紀錄在選擇之後換過內容就不套用並回傳 false。
  Future<bool> resolveConflictKeepOurs(ConflictRecord seen) =>
      _resolve(seen, keepOurs, mine: true);

  /// 衝突解決：衝突的欄位採用對方的，只有我改到的欄位照樣送出；刪除衝突則保留
  /// 那筆，刪除前的修改重新送出。
  Future<bool> resolveConflictMergeTheirs(ConflictRecord seen) =>
      _resolve(seen, mergeTheirs);

  /// 衝突解決：放棄這次的離線改動（純本機，不會失敗）。
  Future<bool> resolveConflictKeepTheirs(ConflictRecord seen) =>
      _resolve(seen, (_, _) => null);

  /// 修正後另外存好了：移除看過的內容，之後才併進來的修改留著。
  Future<void> resolveConflictFixed(ConflictRecord seen) =>
      _queue.locked((queue) async {
        await _unsaved.adoptOlderFormat(queue, seen.path);
        await _saved.corrected(queue, seen);
        await _cache.forget(seen, givenUp: seen.ours.keys);
      });

  Future<bool> _resolve(
    ConflictRecord seen,
    QueuedMutation? Function(ConflictRecord now, OfflineRebaseSpec? rebase)
    choose, {
    bool mine = false,
  }) async {
    var queued = false;
    final applied = await _queue.locked((queue) async {
      final now = await queue.current(seen);
      if (now == null || !now.sameContent(seen)) return false;
      await _unsaved.adoptOlderFormat(queue, now.path);
      final chosen = choose(now, _registry[now.type]?.rebase);
      await queue.removeConflicts([now]);
      if (mine) await _saved.keptMine(queue, now);
      if (chosen != null) {
        await queue.append(
          chosen.copyWith(
            id: queue.newStamp().id,
            entered: chosen.method == 'PATCH'
                ? null
                : chosen.entered ?? const {},
          ),
        );
        queued = true;
      }
      final rebase = _registry[now.type]?.rebase;
      final sent = chosen == null || rebase == null
          ? const <String>[]
          : rebase.ours(chosen.args).keys;
      await _cache.forget(
        now,
        givenUp: mine
            ? const []
            : now.ours.keys.where((f) => !sent.contains(f)),
      );
      return true;
    });
    if (!queued) return applied;
    try {
      await flushQueue();
    } on Exception {
      _queue.requestFlush();
    }
    return applied;
  }
}
