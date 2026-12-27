/// 離線佇列與衝突區的唯一寫入口：鎖、同步輪次、編號與輸入時間都在這裡。
///
/// 會改佇列或衝突區的程式都要拿到 [LockedQueue]，而它只在 [OfflineQueue.locked] 裡
/// 給出來，所以「檢查 → 寫入」不會和另一個操作交錯。
library;

import 'dart:async';
import 'dart:math';

import 'cache_keys.dart';
import 'cache_store.dart';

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

/// 把所有對佇列與衝突區的操作排成一列，並確保同時只有一輪同步。
class OfflineQueue {
  /// 佇列與衝突區都存在 [store]。
  OfflineQueue(this._store);

  final CacheStore _store;
  final StreamController<void> _flushRequests =
      StreamController<void>.broadcast(sync: true);
  Future<void>? _tail;
  Completer<void>? _flushDone;
  bool _flushing = false;
  bool _flushAgain = false;
  int _sequence = 0;
  int _lastInput = 0;

  /// 有新的待送操作、需要同步層啟動一輪時發出。
  Stream<void> get flushRequests => _flushRequests.stream;

  /// 請同步層啟動一輪。
  void requestFlush() => _flushRequests.add(null);

  /// 將 queue 的「檢查 → 寫入」與 flush 的「移除 → cache eviction → 收尾」
  /// 線性化。鎖只包本機持久化，不包網路請求，避免慢網路阻塞使用者編輯。
  /// [action] 的寫入是同一個交易：中途 App 被關掉就全部不算數。
  Future<T> locked<T>(Future<T> Function(LockedQueue queue) action) async {
    final previous = _tail;
    final release = Completer<void>();
    _tail = release.future;
    if (previous != null) await previous;
    final queue = LockedQueue._(this);
    try {
      return await _store.transaction(() => action(queue));
    } finally {
      release.complete();
      if (queue._needsFlush) requestFlush();
    }
  }

  /// 同 [locked]，但快取在 [generation] 之後清掉過（登出）就不執行並回傳 null。
  Future<T?> lockedSince<T>(
    int generation,
    Future<T> Function(LockedQueue queue) action,
  ) => locked(
    (queue) async =>
        _store.generation == generation ? await action(queue) : null,
  );

  /// 執行 [round]，期間有新操作就再跑一次。已有一輪進行中時不執行，等它結束後
  /// 回傳 false。
  Future<bool> flush(Future<void> Function() round) async {
    final started = await locked((_) async {
      if (_flushing) {
        _flushAgain = true;
        return false;
      }
      _flushing = true;
      _flushDone = Completer<void>();
      return true;
    });
    if (!started) {
      await _flushDone?.future;
      return false;
    }
    final done = _flushDone!;
    try {
      var repeat = true;
      while (repeat) {
        await locked((_) async => _flushAgain = false);
        await round();
        repeat = await locked((_) async => _flushing = _flushAgain);
      }
      return true;
    } catch (_) {
      await locked((_) async => _flushing = false);
      rethrow;
    } finally {
      done.complete();
    }
  }
}

/// 鎖住期間的佇列與衝突區；只在 [OfflineQueue.locked] 的函式裡使用。
class LockedQueue {
  LockedQueue._(this._queue);

  final OfflineQueue _queue;
  bool _needsFlush = false;

  CacheStore get _store => _queue._store;

  /// 是否有一輪同步進行中；這時加入的操作會由它接著送。
  bool get flushing => _queue._flushing;

  /// 依排入順序的待送操作。
  Future<List<QueuedMutation>> mutations() => _store.readQueue();

  /// 排在 [m] 之後、同一筆資料的修改與刪除。
  Future<List<QueuedMutation>> after(QueuedMutation m) async => [
    for (final q in (await mutations()).skipWhile((q) => q.id != m.id))
      if (q.id != m.id && q.path == m.path && q.method != 'POST') q,
  ];

  /// 這筆資料在衝突區的紀錄。
  Future<List<ConflictRecord>> conflictsAt(String path) async => [
    for (final c in await conflicts())
      if (c.path == path) c,
  ];

  /// 衝突區的所有紀錄。
  Future<List<ConflictRecord>> conflicts() => _store.readConflicts();

  /// 畫面上看到的 [seen] 目前的內容；已不在時是 null。
  Future<ConflictRecord?> current(ConflictRecord seen) async =>
      (await conflictsAt(seen.path)).where((c) => c.id == seen.id).firstOrNull;

  // 穩定臨時 id:由「微秒×1000 + seq」導出唯一負值,存進 args 一次 →
  // 入佇列當下與日後 getStream 重播讀同一值(冪等);連續離線新增不碰撞、
  // 跨重啟單調遞減。
  /// 新操作的編號、臨時資料 id 與時間。
  ({String id, int tempId, DateTime at}) newStamp() {
    final at = DateTime.now();
    final seq = _queue._sequence++;
    return (
      id: '${at.microsecondsSinceEpoch}-$seq',
      tempId: -(at.microsecondsSinceEpoch * 1000 + (seq % 1000)),
      at: at,
    );
  }

  /// 這次輸入的時間（微秒）；一定比佇列與衝突區裡已有的都晚。
  Future<int> newInputTime() async {
    final earlier = [
      _queue._lastInput,
      for (final q in await mutations()) ...[
        ...?q.entered?.values,
        ...?q.editToRestore?.entered?.values,
      ],
      for (final c in await _store.readConflicts()) ...[
        ...?c.entered?.values,
        ...?c.editToRestore?.entered?.values,
      ],
    ];
    return _queue._lastInput = max(
      DateTime.now().microsecondsSinceEpoch,
      earlier.reduce(max) + 1,
    );
  }

  /// 排進佇列最後。
  Future<void> append(QueuedMutation m) async {
    await _store.appendMutation(m);
    if (flushing) _queue._flushAgain = true;
  }

  /// 以新編號重新排進佇列，並確保會有一輪同步送出它。
  Future<void> requeue(QueuedMutation m) async {
    await append(m.copyWith(id: newStamp().id));
    if (!flushing) _needsFlush = true;
  }

  /// 換掉同編號那筆的內容，位置不變。
  Future<void> replace(QueuedMutation m) => _store.replaceMutation(m);

  /// queue mutation（成功或永久拒絕）先在同一臨界區移除；只有該 cacheKey
  /// 已沒有後續 pending 時才 eviction。如此同資源新編輯能先從完整樂觀 cache
  /// 擷取 rebase base，最後一筆被拒絕時也不會留下孤兒 optimistic cache。
  Future<void> drop(List<QueuedMutation> dropped) async {
    for (final m in dropped) {
      await _store.removeMutation(m.id);
    }
    final left = await mutations();
    for (final m in dropped) {
      if (left.any((pending) => pending.cacheKey == m.cacheKey)) continue;
      await evictForMutation(_store, m.method, m.path, m.body);
    }
  }

  /// 存進衝突區；取代 [replacing] 時沿用第一筆的位置，其餘移除。編號和別筆重複時
  /// 換新的。
  Future<void> saveConflict(
    ConflictRecord record, {
    List<ConflictRecord> replacing = const [],
  }) async {
    final taken = (await _store.readConflicts()).map((c) => c.id).toSet()
      ..removeAll(replacing.map((c) => c.id));
    final unique = taken.contains(record.id)
        ? record.copyWith(id: newStamp().id)
        : record;
    if (replacing.isEmpty) return _store.appendConflict(unique);
    await _store.replaceConflict(replacing.first.id, unique);
    await removeConflicts(replacing.skip(1));
  }

  /// 從衝突區移除。
  Future<void> removeConflicts(Iterable<ConflictRecord> conflicts) async {
    for (final c in conflicts) {
      await _store.removeConflict(c.id);
    }
  }
}
