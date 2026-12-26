import 'package:tripline/api/cache/cache_store.dart';

class StoppedApp implements Exception {}

/// 寫入幾次之後 App 就被關掉的快取；[restart] 之後是重開後讀到的內容。
class StoppingStore extends InMemoryCacheStore {
  int? writesLeft;
  bool stopped = false;

  void restart() {
    stopped = false;
    writesLeft = null;
  }

  void _write() {
    if (stopped) throw StoppedApp();
    final left = writesLeft;
    if (left == null) return;
    writesLeft = left - 1;
    if (left > 0) return;
    stopped = true;
    throw StoppedApp();
  }

  void _read() {
    if (stopped) throw StoppedApp();
  }

  @override
  Future<CacheEntry?> readResponse(String key) async {
    _read();
    return super.readResponse(key);
  }

  @override
  Future<List<QueuedMutation>> readQueue() async {
    _read();
    return super.readQueue();
  }

  @override
  Future<List<ConflictRecord>> readConflicts() async {
    _read();
    return super.readConflicts();
  }

  @override
  Future<void> writeResponse(
    String key,
    Object? data, {
    DateTime? cachedAt,
  }) async {
    _write();
    await super.writeResponse(key, data, cachedAt: cachedAt);
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _write();
    await super.evictByPrefix(prefix);
  }

  @override
  Future<void> appendMutation(QueuedMutation mutation) async {
    _write();
    await super.appendMutation(mutation);
  }

  @override
  Future<void> removeMutation(String id) async {
    _write();
    await super.removeMutation(id);
  }

  @override
  Future<void> replaceMutation(QueuedMutation mutation) async {
    _write();
    await super.replaceMutation(mutation);
  }

  @override
  Future<void> appendConflict(ConflictRecord conflict) async {
    _write();
    await super.appendConflict(conflict);
  }

  @override
  Future<void> removeConflict(String id) async {
    _write();
    await super.removeConflict(id);
  }

  @override
  Future<void> replaceConflict(String id, ConflictRecord conflict) async {
    _write();
    await super.replaceConflict(id, conflict);
  }
}
