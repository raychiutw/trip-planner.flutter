/// 離線時畫面看到的內容：快取疊上待送修改，並記得修改當下看到的是哪一版。
library;

import 'cache_store.dart';
import 'offline_op.dart';
import 'offline_queue.dart';
import 'rebase_merge.dart' show dirtyFields;

/// 快取與待送修改合成的畫面資料；排入修改時據此記下它的底。
class OptimisticCache {
  /// 回應快取存在 [store]，各操作的套用方式由 [registry] 宣告。
  OptimisticCache(this._store, this._registry);

  static const _maxShown = 12;

  final CacheStore _store;
  final OfflineOpRegistry _registry;
  final List<(String, Object?)> _shown = [];
  int _shownGeneration = 0;

  /// 讀 stale，並補回當機前已入隊但尚未寫入快取的 patch。
  Future<CacheEntry?> read(LockedQueue queue, String key) async {
    final cached = await _store.readResponse(key);
    if (cached == null) return null;
    final patched = await _withPending(queue, key, cached.data);
    if (!identical(patched, cached.data)) {
      await _store.writeResponse(key, patched, cachedAt: cached.cachedAt);
    }
    _remember(key, patched);
    return CacheEntry(data: patched, cachedAt: cached.cachedAt);
  }

  /// 將網路 fresh 與仍在佇列中的 patch 合成同一份畫面及快取資料。
  Future<Object?> reconcile(
    LockedQueue queue,
    String key,
    Object? fresh,
  ) async {
    final patched = await _withPending(queue, key, fresh);
    final isEmpty = patched == null || (patched is String && patched.isEmpty);
    if (!isEmpty) await _show(key, patched);
    return patched;
  }

  /// 排進佇列並立刻反映在畫面上。快取已被清掉時以 [fallback] 為準。
  Future<void> enqueue(
    LockedQueue queue, {
    required String method,
    required String path,
    required Object? body,
    required Map<String, dynamic>? query,
    required OfflineOp op,
    required CacheEntry? fallback,
  }) async {
    final cached = await _store.readResponse(op.cacheKey) ?? fallback;
    final mutation = await _describe(
      queue,
      method: method,
      path: path,
      body: body,
      query: query,
      op: op,
      cached: cached,
    );
    await queue.append(mutation);
    final patched = op.spec.patch(cached?.data, {
      ...mutation.args,
      'expectedVersion': ?mutation.expectedVersion,
    });
    // null 代表無 base 可 patch(該資源未快取)→ 不寫,僅留佇列待 flush。
    if (patched != null) await _show(op.cacheKey, patched);
  }

  /// 連線直接送出的寫入，以同樣的方式描述它的底與輸入時間，但不排進佇列。
  Future<QueuedMutation> describe(
    LockedQueue queue, {
    required String method,
    required String path,
    required Object? body,
    required OfflineOp op,
    required CacheEntry? fallback,
  }) async => _describe(
    queue,
    method: method,
    path: path,
    body: body,
    query: null,
    op: op,
    cached: await _store.readResponse(op.cacheKey) ?? fallback,
  );

  Future<QueuedMutation> _describe(
    LockedQueue queue, {
    required String method,
    required String path,
    required Object? body,
    required Map<String, dynamic>? query,
    required OfflineOp op,
    required CacheEntry? cached,
  }) async {
    final stamp = queue.newStamp();
    final rebase = op.spec.rebase;
    final base = rebase == null ? null : _seenBase(op, rebase, body, cached);
    final entered = rebase == null ? 0 : await queue.newInputTime();
    return QueuedMutation(
      id: stamp.id,
      method: method,
      path: path,
      query: query,
      body: body,
      type: op.type,
      cacheKey: op.cacheKey,
      args: op.args.containsKey('tempId')
          ? op.args
          : {...op.args, 'tempId': stamp.tempId},
      createdAt: stamp.at.toIso8601String(),
      base: base,
      entered: rebase == null
          ? const {}
          : {
              for (final f in dirtyFields(base, rebase.ours(op.args)))
                f: entered,
            },
    );
  }

  Map<String, dynamic>? _seenBase(
    OfflineOp op,
    OfflineRebaseSpec rebase,
    Object? body,
    CacheEntry? cached,
  ) {
    final expected = body is Map ? body['expectedVersion'] : null;
    final base = rebase.pick(cached?.data, op.args);
    final version = base?['version'];
    if (base != null &&
        (expected == null || version == null || expected == version)) {
      return base;
    }
    if (expected == null) return null;
    _forgetCleared();
    for (final (key, data) in _shown) {
      if (key != op.cacheKey) continue;
      final shown = rebase.pick(data, op.args);
      if (shown?['version'] == expected) return shown;
    }
    return null;
  }

  Future<void> _show(String key, Object? data) async {
    await _store.writeResponse(key, data);
    _remember(key, data);
  }

  void _forgetCleared() {
    if (_shownGeneration == _store.generation) return;
    _shown.clear();
    _shownGeneration = _store.generation;
  }

  void _remember(String key, Object? data) {
    _forgetCleared();
    _shown.insert(0, (key, data));
    if (_shown.length > _maxShown) _shown.removeLast();
  }

  /// 依佇列順序套用同資源 patch，並同步規格宣告的單筆資源快取。
  /// patcher 以穩定 tempId 保持冪等，因此 queue 已寫、cache 尚未寫就崩潰時，
  /// stale leg 仍可安全重播而不會重複新增。
  Future<Object?> _withPending(
    LockedQueue queue,
    String key,
    Object? base,
  ) async {
    var result = base;
    for (final mutation in await queue.mutations()) {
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
