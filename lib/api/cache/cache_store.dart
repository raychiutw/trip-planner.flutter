/// 離線快取持久化抽象與記憶體實作（沿用 SessionStore 慣例）。
library;

import 'dart:async';

import '../../models/field_merge.dart';
import 'cache_keys.dart';

/// 一筆回應快取:原始 wire JSON + 寫入時間。
class CacheEntry {
  const CacheEntry({required this.data, required this.cachedAt});
  final Object? data;
  final DateTime cachedAt;
}

/// 離線寫入佇列的一筆 mutation(待重連後重播,見 PR-4)。
/// 同時帶 [type]/[cacheKey]/[args] 供樂觀 patch 與不變式重算。
class QueuedMutation {
  const QueuedMutation({
    required this.id,
    required this.method,
    required this.path,
    this.query,
    this.body,
    required this.type,
    required this.cacheKey,
    required this.args,
    required this.createdAt,
    this.base,
    this.entered,
    this.versions,
    this.editToRestore,
    this.mustCompare = false,
  });

  final String id;
  final String method;
  final String path;
  final Map<String, dynamic>? query;
  final Object? body;
  final String type; // 樂觀 op 類型(對應一個 patcher)
  final String cacheKey; // 受影響的 GET 快取 key
  final Map<String, dynamic> args; // patcher 參數
  final String createdAt;

  /// rebase 三方比對用:離線寫入當下受影響欄位的原始值,缺漏舊資料降級為 null。
  /// 刪除時是畫面上那一筆的內容，含自己還沒存好的修改。
  final Map<String, dynamic>? base;

  /// 各欄位的輸入時間（微秒），沒有可比對的欄位時是空的；0.55.4 以前排入的是 null，
  /// 它帶的版本可能是猜的。
  final Map<String, int>? entered;

  /// 多次輸入合成的修改裡，各欄位輸入時畫面上的版本；沒有時都是同一版。
  final Map<String, int>? versions;

  /// 刪除前還沒存好的修改；刪除沒成時重新送出。
  final QueuedMutation? editToRestore;

  /// 畫面上的內容和雲端不同但版本相同，或是分次輸入拼起來的：送出前要先和雲端比對。
  final bool mustCompare;

  /// 換掉指定的內容；[editToRestore] 用函式傳入，才能換成 null。
  QueuedMutation copyWith({
    String? id,
    String? path,
    Map<String, dynamic>? query,
    Object? body,
    Map<String, dynamic>? args,
    Map<String, dynamic>? base,
    Map<String, int>? entered,
    QueuedMutation? Function()? editToRestore,
    bool? mustCompare,
  }) => QueuedMutation(
    id: id ?? this.id,
    method: method,
    path: path ?? this.path,
    query: query ?? this.query,
    body: body ?? this.body,
    type: type,
    cacheKey: cacheKey,
    args: args ?? this.args,
    createdAt: createdAt,
    base: base ?? this.base,
    entered: entered ?? this.entered,
    versions: versions,
    editToRestore: editToRestore == null ? this.editToRestore : editToRestore(),
    mustCompare: mustCompare ?? this.mustCompare,
  );

  static const _neverReached = 0x7fffffff;

  /// 實際送出的內容；[mustCompare] 時改帶一定不符的版本，讓伺服器擋下來。
  QueuedMutation get outgoing => switch (expectedVersion) {
    final version? when mustCompare => withExpectedVersion(
      version > 1 ? version - 1 : _neverReached,
    ),
    _ => this,
  };

  /// 送出時帶的 OCC 版本。
  int? get expectedVersion => switch (body) {
    {'expectedVersion': final num version} => version.toInt(),
    _ => (query?['expectedVersion'] as num?)?.toInt(),
  };

  /// 換成伺服器給的 [version]。
  QueuedMutation withExpectedVersion(int version) => copyWith(
    body: switch (body) {
      final Map<dynamic, dynamic> body
          when body.containsKey('expectedVersion') =>
        <String, dynamic>{...body, 'expectedVersion': version},
      _ => null,
    },
    query: switch (query) {
      final query? when query.containsKey('expectedVersion') => {
        ...query,
        'expectedVersion': version,
      },
      _ => null,
    },
    args: args.containsKey('expectedVersion')
        ? {...args, 'expectedVersion': version}
        : null,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'method': method,
    'path': path,
    'query': query,
    'body': body,
    'type': type,
    'cacheKey': cacheKey,
    'args': args,
    'createdAt': createdAt,
    'base': base,
    'entered': ?entered,
    'versions': ?versions,
    'undone': ?editToRestore?.toMap(),
    if (mustCompare) 'mustCompare': true,
  };

  factory QueuedMutation.fromMap(Map<String, Object?> m) => QueuedMutation(
    id: m['id'] as String,
    method: m['method'] as String,
    path: m['path'] as String,
    query: (m['query'] as Map?)?.cast<String, dynamic>(),
    body: m['body'],
    type: m['type'] as String,
    cacheKey: m['cacheKey'] as String,
    args: (m['args'] as Map).cast<String, dynamic>(),
    createdAt: m['createdAt'] as String,
    base: (m['base'] as Map?)?.cast<String, dynamic>(),
    entered: _intsFrom(m['entered']),
    versions: _intsFrom(m['versions']),
    editToRestore: _editToRestoreFrom(m['undone']),
    mustCompare: m['mustCompare'] == true,
  );
}

Map<String, int>? _intsFrom(Object? raw) => raw is Map
    ? {for (final e in raw.entries) e.key as String: (e.value as num).toInt()}
    : null;

QueuedMutation? _editToRestoreFrom(Object? raw) =>
    raw is Map ? QueuedMutation.fromMap(raw.cast<String, Object?>()) : null;

enum ConflictKind { stale, rejected, deleteStale }

/// 一筆待使用者解決的同步衝突(真衝突:同欄位 base/ours/theirs 三方不同)。
class ConflictRecord {
  const ConflictRecord({
    required this.id,
    this.kind = ConflictKind.stale,
    this.errorCode,
    this.reason,
    this.method = 'PATCH',
    required this.type,
    required this.path,
    required this.body,
    required this.args,
    required this.cacheKey,
    required this.ours,
    required this.theirs,
    required this.newVersion,
    required this.conflictFields,
    required this.createdAt,
    this.base,
    this.entered,
    this.versions,
    this.editToRestore,
  });

  /// 沒送成的 [m] 記成衝突；[ours] 是它改的欄位（camelCase）。
  ConflictRecord.of(
    QueuedMutation m, {
    required this.ours,
    this.kind = ConflictKind.stale,
    this.errorCode,
    this.reason,
    this.theirs = const {},
    this.newVersion,
    this.conflictFields = const [],
    this.editToRestore,
  }) : id = m.id,
       method = m.method,
       type = m.type,
       path = m.path,
       body = m.body,
       args = m.args,
       cacheKey = m.cacheKey,
       createdAt = m.createdAt,
       base = m.base,
       entered = m.entered,
       versions = m.versions;

  final String id;
  final ConflictKind kind;
  final String? errorCode;
  final String? reason;
  final String method;
  final String type;
  final String path;
  final Object? body; // 原始離線 body(選「你的」重送用)
  final Map<String, dynamic> args;
  final String cacheKey;
  final Map<String, dynamic> ours; // 你的版本(離線值)
  final Map<String, dynamic> theirs; // 對方版本(server 最新)
  final int? newVersion; // 重抓到的 server version
  final List<String> conflictFields;
  final String createdAt;

  /// 離線寫入當下的 base(camelCase),供「保留你的」重送算 dirty 欄位;
  /// 缺漏(舊資料/降級)為 null → 重送全送(last-write-wins)。
  final Map<String, dynamic>? base;

  /// 各欄位的輸入時間（微秒）；舊資料沒有。
  final Map<String, int>? entered;

  /// 多次輸入合成的修改裡，各欄位輸入時畫面上的版本；沒有時都是同一版。
  final Map<String, int>? versions;

  /// 刪除前還沒存好的修改；刪除沒成時重新送出。
  final QueuedMutation? editToRestore;

  /// 換掉指定的內容；[editToRestore] 用函式傳入，才能換成 null。
  ConflictRecord copyWith({
    String? id,
    QueuedMutation? Function()? editToRestore,
  }) => ConflictRecord(
    id: id ?? this.id,
    kind: kind,
    errorCode: errorCode,
    reason: reason,
    method: method,
    type: type,
    path: path,
    body: body,
    args: args,
    cacheKey: cacheKey,
    ours: ours,
    theirs: theirs,
    newVersion: newVersion,
    conflictFields: conflictFields,
    createdAt: createdAt,
    base: base,
    entered: entered,
    versions: versions,
    editToRestore: editToRestore == null ? this.editToRestore : editToRestore(),
  );

  /// 離線送出時帶的 OCC 版本。
  int? get expectedVersion => switch (body) {
    {'expectedVersion': final num version} => version.toInt(),
    _ when method == 'DELETE' => (args['expectedVersion'] as num?)?.toInt(),
    _ => null,
  };

  /// 還原成可重新送出的佇列操作；[base] 沿用離線當時的，dirty 判斷才會正確。
  /// 不含 [editToRestore]。
  QueuedMutation toMutation() {
    final expected = args['expectedVersion'];
    return QueuedMutation(
      id: id,
      method: method,
      path: path,
      query: method == 'DELETE' && expected != null
          ? {'expectedVersion': expected}
          : null,
      body: body,
      type: type,
      cacheKey: cacheKey,
      args: args,
      createdAt: createdAt,
      base: base,
      entered: entered,
      versions: versions,
    );
  }

  /// 送出的欄位（camelCase 或 snake_case 依各操作），不含版本。
  Map<String, dynamic> get sentFields => {
    if (body case final Map<dynamic, dynamic> body)
      for (final MapEntry(:key, :value) in body.entries)
        if (key != 'expectedVersion') key as String: value,
  };

  /// 只有我改到、對方沒動的欄位；沒有 [base] 時分不出來，視為沒有。
  List<String> get autoMergedFields => base == null
      ? const []
      : [
          for (final field in dirtyFields(base, ours))
            if (!conflictFields.contains(field)) field,
        ];

  /// 和 [other] 是不是同一份內容；不比版本號。
  bool sameContent(ConflictRecord other) =>
      kind == other.kind &&
      method == other.method &&
      sameValue(sentFields, other.sentFields) &&
      sameValue(ours, other.ours) &&
      sameValue(
        {...theirs, 'version': null},
        {...other.theirs, 'version': null},
      ) &&
      sameValue(editToRestore?.args, other.editToRestore?.args);

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'errorCode': errorCode,
    'reason': reason,
    'method': method,
    'type': type,
    'path': path,
    'body': body,
    'args': args,
    'cacheKey': cacheKey,
    'ours': ours,
    'theirs': theirs,
    'newVersion': newVersion,
    'conflictFields': conflictFields,
    'createdAt': createdAt,
    'base': base,
    'entered': ?entered,
    'versions': ?versions,
    'undone': ?editToRestore?.toMap(),
  };

  factory ConflictRecord.fromMap(Map<String, Object?> m) => ConflictRecord(
    id: m['id'] as String,
    kind:
        ConflictKind.values.where((k) => k.name == m['kind']).firstOrNull ??
        ConflictKind.stale,
    errorCode: m['errorCode'] as String?,
    reason: m['reason'] as String?,
    method: m['method'] as String? ?? 'PATCH',
    type: m['type'] as String,
    path: m['path'] as String,
    body: m['body'],
    args: (m['args'] as Map).cast<String, dynamic>(),
    cacheKey: m['cacheKey'] as String,
    ours: (m['ours'] as Map).cast<String, dynamic>(),
    theirs: (m['theirs'] as Map).cast<String, dynamic>(),
    newVersion: (m['newVersion'] as num?)?.toInt(),
    conflictFields: (m['conflictFields'] as List).cast<String>(),
    createdAt: m['createdAt'] as String,
    base: (m['base'] as Map?)?.cast<String, dynamic>(),
    entered: _intsFrom(m['entered']),
    versions: _intsFrom(m['versions']),
    editToRestore: _editToRestoreFrom(m['undone']),
  );
}

/// 回應快取 + 離線寫入佇列介面。
abstract class CacheStore {
  /// 期間的寫入一起生效，完成後才通知 [changes]；[action] 丟例外就全部取消。
  Future<T> transaction<T>(Future<T> Function() action);

  /// 每次 [clear] 就換一個值，讓登出前開始的工作認得出資料已經清掉。
  int get generation;

  // 回應快取
  Future<CacheEntry?> readResponse(String key);
  Future<void> writeResponse(String key, Object? data, {DateTime? cachedAt});
  Future<void> evictByPrefix(String prefix);

  /// 只保留 [prefix] 底下最新的 [maxEntries] 筆(依 `cachedAt`),其餘丟棄。
  ///
  /// 給「每個 query 都是新 key、且沒有任何 mutation 會 evict 它們」的 GET 用
  /// (POI 搜尋、路線)—— 這類快取只增不減,沒有上限就會無界成長。前綴比對語意
  /// 與 [evictByPrefix] 一致(見 `cacheKeyMatchesPrefix`)。
  Future<void> enforceCapacity(String prefix, int maxEntries);

  // 離線寫入佇列(插入序 = 重播序)
  Future<List<QueuedMutation>> readQueue();
  Future<void> appendMutation(QueuedMutation mutation);
  Future<void> removeMutation(String id);

  /// 換掉同 id 那筆的內容，位置不變；不存在時不動作。
  Future<void> replaceMutation(QueuedMutation mutation);

  // 衝突區(待使用者解決;1A 獨立於主佇列)
  Future<List<ConflictRecord>> readConflicts();
  Future<void> appendConflict(ConflictRecord conflict);
  Future<void> removeConflict(String id);

  /// 把 [id] 那筆換成 [conflict]，位置不變；不存在時不動作。
  Future<void> replaceConflict(String id, ConflictRecord conflict);

  /// 佇列變動(append/remove/clear)事件流,供待同步筆數等 UI 反應式刷新。
  Stream<void> get changes;

  /// 清回應快取 + 佇列(登出 / 換帳號用)。
  Future<void> clear();
}

/// 測試用純記憶體實作。
class InMemoryCacheStore implements CacheStore {
  final Map<String, CacheEntry> _entries = {};
  final List<QueuedMutation> _queue = [];
  final List<ConflictRecord> _conflicts = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  Future<void>? _transaction;
  bool _inTransaction = false;
  bool _changed = false;
  int _generation = 0;

  @override
  int get generation => _generation;

  @override
  Future<T> transaction<T>(Future<T> Function() action) async {
    while (_transaction != null) {
      await _transaction;
    }
    final done = Completer<void>();
    _transaction = done.future;
    final entries = {..._entries};
    final queue = [..._queue];
    final conflicts = [..._conflicts];
    _inTransaction = true;
    try {
      return await action();
    } catch (_) {
      _entries
        ..clear()
        ..addAll(entries);
      _queue
        ..clear()
        ..addAll(queue);
      _conflicts
        ..clear()
        ..addAll(conflicts);
      _changed = false;
      rethrow;
    } finally {
      _inTransaction = false;
      _transaction = null;
      done.complete();
      if (_changed) _notify();
    }
  }

  void _notify() {
    _changed = _inTransaction;
    if (!_inTransaction) _changes.add(null);
  }

  @override
  Future<CacheEntry?> readResponse(String key) async => _entries[key];

  @override
  Future<void> writeResponse(
    String key,
    Object? data, {
    DateTime? cachedAt,
  }) async {
    _entries[key] = CacheEntry(
      data: data,
      cachedAt: cachedAt ?? DateTime.now(),
    );
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _entries.removeWhere((key, _) => cacheKeyMatchesPrefix(key, prefix));
  }

  @override
  Future<void> enforceCapacity(String prefix, int maxEntries) async {
    final matched = _entries.keys
        .where((key) => cacheKeyMatchesPrefix(key, prefix))
        .toList();
    if (matched.length <= maxEntries) return;
    // 新→舊排序後,第 maxEntries 筆之後的全丟。
    matched.sort(
      (a, b) => _entries[b]!.cachedAt.compareTo(_entries[a]!.cachedAt),
    );
    for (final key in matched.skip(maxEntries)) {
      _entries.remove(key);
    }
  }

  @override
  Future<List<QueuedMutation>> readQueue() async => List.unmodifiable(_queue);

  @override
  Future<void> appendMutation(QueuedMutation mutation) async {
    _queue.add(mutation);
    _notify();
  }

  @override
  Future<void> removeMutation(String id) async {
    _queue.removeWhere((m) => m.id == id);
    _notify();
  }

  @override
  Future<void> replaceMutation(QueuedMutation mutation) async {
    final index = _queue.indexWhere((m) => m.id == mutation.id);
    if (index < 0) return;
    _queue[index] = mutation;
    _notify();
  }

  @override
  Future<List<ConflictRecord>> readConflicts() async =>
      List.unmodifiable(_conflicts);

  @override
  Future<void> appendConflict(ConflictRecord conflict) async {
    _conflicts.add(conflict);
    _notify();
  }

  @override
  Future<void> removeConflict(String id) async {
    _conflicts.removeWhere((c) => c.id == id);
    _notify();
  }

  @override
  Future<void> replaceConflict(String id, ConflictRecord conflict) async {
    final index = _conflicts.indexWhere((c) => c.id == id);
    if (index < 0) return;
    _conflicts[index] = conflict;
    _notify();
  }

  @override
  Future<void> clear() async {
    _generation++;
    while (_transaction != null) {
      await _transaction;
    }
    _entries.clear();
    _queue.clear();
    _conflicts.clear();
    _notify();
  }
}
