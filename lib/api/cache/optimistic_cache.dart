/// 離線時畫面看到的內容：快取疊上待送修改，並記得修改當下看到的是哪一版。
library;

import 'dart:math';

import 'cache_store.dart';
import 'conflict_merge.dart';
import 'offline_op.dart';
import 'offline_queue.dart';
import 'rebase_merge.dart' show dirtyFields, sameValue, snakeToCamel;

typedef _GivenUp = ({int? version, FieldEdit edit});
typedef _SavedValue = ({int version, Object? value});

/// 一次寫入的請求與它的離線操作。
typedef Write = ({
  String path,
  Object? body,
  Map<String, dynamic>? query,
  OfflineOp op,
});

/// 快取與待送修改合成的畫面資料；排入修改時據此記下它的底。
class OptimisticCache {
  /// 回應快取存在 [store]，各操作的套用方式由 [registry] 宣告。
  OptimisticCache(this._store, this._registry);

  final CacheStore _store;
  final OfflineOpRegistry _registry;

  /// 各筆放棄的修改，連同當時看到的版本；只有還開著的畫面會用到，不必存下來。
  final Map<String, List<_GivenUp>> _givenUp = {};

  /// 各筆欄位最近存好的值與存好後的版本；畫面還停在更早的版本時，拿它當底。
  final Map<String, Map<String, _SavedValue>> _savedValues = {};

  /// 離線新增的臨時編號對到伺服器給的編號與版本；只有還開著的畫面會用到，不必存下來。
  final Map<int, ({int id, int version})> _added = {};

  /// 各筆由我存好的版本：送出時的版本對到存好後的版本。
  final Map<String, Map<int, int>> _ownVersions = {};
  int _generation = 0;

  /// 離線新增的 [id] 存好後，換成伺服器給的編號；其他編號原樣回傳。
  int currentId(int id) {
    _forgetCleared();
    return _added[id]?.id ?? id;
  }

  /// [path] 裡已存好的臨時編號換成伺服器給的編號；地點的編號另外配發，不在這裡換。
  String currentPath(String path) => path.replaceAllMapped(
    _tempIdInPath,
    (m) => '${currentId(int.parse(m[0]!))}',
  );

  static final _tempIdInPath = RegExp(r'(?<=/)(?<!/pois/)-\d+(?=/|$)');

  /// 畫面還拿著臨時編號而那筆已經存好時，[write] 換成伺服器的編號與畫面內容所在的版本。
  Write current(Write write) {
    _forgetCleared();
    final op = write.op;
    final key = op.spec.rowIdKey;
    final added = key == null ? null : _added[op.args[key]];
    if (added == null) return write;
    final path = currentPath(write.path);
    int latest(Object? shown) {
      final saved = _ownVersions[path] ?? const {};
      var version = max((shown as num).toInt(), added.version);
      while (saved.containsKey(version)) {
        version = saved[version]!;
      }
      return version;
    }

    Map<String, dynamic>? withLatest(Object? fields) => switch (fields) {
      final Map<dynamic, dynamic> fields => {
        ...fields.cast<String, dynamic>(),
        if (fields['expectedVersion'] case final shown?)
          'expectedVersion': latest(shown),
      },
      _ => null,
    };
    return (
      path: path,
      body: withLatest(write.body) ?? write.body,
      query: withLatest(write.query),
      op: OfflineOp(op.spec, op.tripId, {
        ...op.args,
        key!: added.id,
      }, seen: op.seen),
    );
  }

  /// 讀 stale，並補回當機前已入隊但尚未寫入快取的 patch。
  Future<CacheEntry?> read(LockedQueue queue, String key) async {
    final cached = await _store.readResponse(key);
    if (cached == null) return null;
    final patched = await _withPending(queue, key, cached.data);
    if (!identical(patched, cached.data)) {
      await _store.writeResponse(key, patched, cachedAt: cached.cachedAt);
    }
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
    if (!isEmpty) await _store.writeResponse(key, patched);
    return patched;
  }

  /// 排進佇列並立刻反映在畫面上。快取已被清掉時以 [fallback] 為準。
  Future<void> enqueue(
    LockedQueue queue,
    String method,
    Write write, {
    required CacheEntry? fallback,
  }) async {
    final op = write.op;
    final cached = await _store.readResponse(op.cacheKey) ?? fallback;
    final mutation = await _describe(queue, method, write, cached: cached);
    await queue.append(mutation);
    final patched = op.spec.patch(cached?.data, {
      ...mutation.args,
      'expectedVersion': ?mutation.expectedVersion,
    });
    // null 代表無 base 可 patch(該資源未快取)→ 不寫,僅留佇列待 flush。
    if (patched != null) await _store.writeResponse(op.cacheKey, patched);
  }

  /// 連線直接送出的寫入，以同樣的方式描述它的內容、底與輸入時間，但不排進佇列。
  Future<QueuedMutation> describe(
    LockedQueue queue,
    String method,
    Write write, {
    required CacheEntry? fallback,
  }) async => _describe(
    queue,
    method,
    write,
    cached: await _store.readResponse(write.op.cacheKey) ?? fallback,
  );

  Future<QueuedMutation> _describe(
    LockedQueue queue,
    String method,
    Write write, {
    required CacheEntry? cached,
  }) async {
    final (:path, :body, :query, :op) = write;
    final stamp = queue.newStamp();
    final rebase = op.spec.rebase;
    final pick = rebase?.pick ?? op.spec.pick;
    final sent = QueuedMutation(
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
      entered: switch (body) {
        _ when rebase != null => null,
        final Map<dynamic, dynamic> body when method == 'PUT' => await _stamped(
          queue,
          body.keys.cast<String>().map(snakeToCamel),
        ),
        _ => const {},
      },
    );
    if (pick == null) return sent;
    final latest = pick(cached?.data, op.args);
    final version = sent.expectedVersion;
    final isLatest =
        latest != null &&
        (version == null ||
            latest['version'] == null ||
            latest['version'] == version);
    final shown = _shownRow(op, version, latest) ?? (isLatest ? latest : null);
    final own = await _ownEdits(queue, path, shown);
    final seen = cloudBase(shown, _visible(own, shown));
    final cloud = isLatest ? cloudBase(latest, _visible(own, latest)) : null;
    final different = {
      for (final f in _givenUpOn(path, seen))
        if (!(cloud?.containsKey(f) ?? false)) f,
      for (final f in {...?seen?.keys})
        if (f != 'version' &&
            (cloud?.containsKey(f) ?? false) &&
            !sameValue(seen![f], cloud![f]))
          f,
    };
    if (rebase == null) {
      return sent.copyWith(
        mustCompare: different.isNotEmpty,
        base: op.spec.refetch == null || shown == null
            ? null
            : {...shown, ..._savedSince(path, shown, shown.keys)},
      );
    }

    final typedAt = await queue.newInputTime();
    final ours = rebase.ours(op.args);
    final typed = {
      ...dirtyFields(shown, ours),
      if (shown != null) ...ours.keys.where((f) => !shown.containsKey(f)),
    };
    final edit = FieldEdit.of(
      sent.copyWith(entered: {for (final f in typed) f: typedAt}),
      rebase,
    );
    final saved = _savedSince(path, shown, typed);
    final related = withGroupFields(typed, rebase.fieldGroups);
    final carried = <String, FieldEdit>{
      for (final e in _visible(own, shown))
        for (final f in e.ours.keys)
          if (related.contains(f) && !typed.contains(f)) f: e,
    };
    final next = edit.copyWith(
      ours: {
        ...edit.ours,
        for (final f in carried.keys) f: carried[f]!.ours[f],
      },
      base: seen == null
          ? null
          : ({...seen, ...saved}..removeWhere(
              (f, _) =>
                  typed.contains(f) && different.contains(f) ||
                  saved.containsKey(f) && sameValue(ours[f], saved[f]),
            )),
      entered: {
        ...edit.entered,
        for (final f in carried.keys) f: carried[f]!.entered[f]!,
      },
      wire: {
        ...edit.wire,
        for (final f in carried.keys) f: carried[f]!.wire[f] ?? f,
      },
      isMixed: related.any(different.contains),
    );
    final mutation = next.toMutation(sent, rebase);
    return carried.isEmpty
        ? mutation.copyWith(body: sent.body, args: sent.args)
        : mutation;
  }

  Future<Map<String, int>> _stamped(
    LockedQueue queue,
    Iterable<String> fields,
  ) async {
    final typedAt = await queue.newInputTime();
    return {for (final f in fields) f: typedAt};
  }

  void _forgetCleared() {
    if (_generation == _store.generation) return;
    _givenUp.clear();
    _savedValues.clear();
    _added.clear();
    _ownVersions.clear();
    _generation = _store.generation;
  }

  /// [m] 存好了，[response] 是伺服器回的那一筆。
  Future<void> saved(QueuedMutation m, Object? response) async {
    _forgetCleared();
    if (m.method == 'POST') return _addedRow(m, response);
    final rebase = m.method == 'PATCH' ? _registry[m.type]?.rebase : null;
    final version = response is Map ? response['version'] : null;
    if (rebase == null || version is! num) return;
    if (m.expectedVersion case final sent?) {
      (_ownVersions[m.path] ??= {})[sent] = version.toInt();
    }
    (_savedValues[m.path] ??= {}).addAll({
      for (final MapEntry(:key, :value) in FieldEdit.of(m, rebase).ours.entries)
        key: (version: version.toInt(), value: value),
    });
  }

  /// 離線新增的 [m] 存好了：記下它的編號，快取裡的那筆也換過來。
  Future<void> _addedRow(QueuedMutation m, Object? response) async {
    final tempId = m.args['tempId'];
    if (tempId is! int || response is! Map) return;
    final id = response['id'];
    final version = response['version'];
    if (id is! num || version is! num) return;
    _added[tempId] = (id: id.toInt(), version: version.toInt());
    Object? renamed(Object? data) => switch (data) {
      final List<dynamic> rows => [for (final row in rows) renamed(row)],
      final Map<dynamic, dynamic> row => {
        for (final MapEntry(:key, :value)
            in row.cast<String, dynamic>().entries)
          key: renamed(value),
        if (row['id'] == tempId) ...{
          'id': id.toInt(),
          'version': version.toInt(),
        },
      },
      _ => data,
    };
    if (await _store.readResponse(m.cacheKey) case final cached?) {
      await _store.writeResponse(
        m.cacheKey,
        renamed(cached.data),
        cachedAt: cached.cachedAt,
      );
    }
  }

  /// [fields] 裡，畫面 [shown] 還沒反映、我已經存好的值。
  Map<String, Object?> _savedSince(
    String path,
    Map<String, dynamic>? shown,
    Iterable<String> fields,
  ) {
    _forgetCleared();
    final version = shown?['version'];
    return {
      for (final f in fields)
        if (_savedValues[path]?[f] case final saved?
            when version is num && saved.version > version)
          f: saved.value,
    };
  }

  /// [shown] 畫面上我已經放棄的內容是哪些欄位。
  Set<String> _givenUpOn(String path, Map<String, dynamic>? shown) {
    _forgetCleared();
    final version = (shown?['version'] as num?)?.toInt() ?? 0;
    return {
      for (final givenUp in _givenUp[path] ?? const <_GivenUp>[])
        if ((givenUp.version ?? version) >= version)
          for (final edit in _visible([givenUp.edit], shown)) ...edit.ours.keys,
    };
  }

  /// 呼叫端給的畫面內容；[latest] 是空值而畫面把它顯示成空白的，照 [latest]。沒給時是 null。
  Map<String, dynamic>? _shownRow(
    OfflineOp op,
    int? version,
    Map<String, dynamic>? latest,
  ) => switch (op.seen) {
    null => null,
    final row => {
      for (final MapEntry(:key, :value) in row.entries)
        key:
            latest != null && latest[key] == null && (value == '' || value == 0)
            ? null
            : value,
      'version': version ?? row['version'],
    },
  };

  /// 同一筆還沒存進雲端的修改，依輸入順序：以 [shown] 那一版或更新的版本改、已經進衝突區
  /// 的，以及還在佇列裡的。
  Future<List<FieldEdit>> _ownEdits(
    LockedQueue queue,
    String path,
    Map<String, dynamic>? shown,
  ) async {
    final seen = (shown?['version'] as num?)?.toInt() ?? 0;
    FieldEdit? edit(QueuedMutation? m) {
      final rebase = m?.method == 'PATCH' ? _registry[m!.type]?.rebase : null;
      return rebase == null ? null : FieldEdit.of(m!, rebase);
    }

    return [
      for (final c in await queue.conflictsAt(path))
        if ((c.expectedVersion ?? 0) >= seen)
          if (c.method == 'PATCH')
            FieldEdit.ofConflict(c)
          else
            ?edit(c.editToRestore),
      for (final m in await queue.mutations())
        if (m.path == path) ...[?edit(m), ?edit(m.editToRestore)],
    ];
  }

  /// [own] 裡就是 [shown] 畫面上那個值的部分。
  List<FieldEdit> _visible(List<FieldEdit> own, Map<String, dynamic>? shown) =>
      [
        for (final edit in own)
          edit.only([
            for (final f in edit.ours.keys)
              if (shown != null &&
                  shown.containsKey(f) &&
                  sameValue(edit.ours[f], shown[f]))
                f,
          ]),
      ];

  /// 使用者處理完 [c]：快取裡我的值換成已看過的對方內容，沒有時換回原值。
  /// [givenUp] 是沒有再送出的欄位，之後從先前的畫面存檔時才知道畫面上是放棄的內容。
  Future<void> forget(
    ConflictRecord c, {
    required Iterable<String> givenUp,
  }) async {
    final spec = _registry[c.type];
    final rebase = spec?.rebase;
    final cloud = {...?c.base, ...c.theirs};
    if (rebase == null || cloud.isEmpty) return;
    final edit = FieldEdit.ofConflict(c);
    _forgetCleared();
    (_givenUp[c.path] ??= []).add((
      version: c.expectedVersion,
      edit: edit.only(givenUp),
    ));
    final args = edit
        .copyWith(
          ours: {
            for (final f in {...edit.ours.keys, ...c.conflictFields})
              if (cloud.containsKey(f)) f: cloud[f],
          },
        )
        .toMutation(c.toMutation(), rebase)
        .args;
    Object? restored(Object? data) {
      final version = rebase.pick(data, c.args)?['version'];
      return version is num && version <= (c.expectedVersion ?? 0)
          ? spec!.patch(data, {...args}..remove('expectedVersion'))
          : data;
    }

    if (await _store.readResponse(c.cacheKey) case final cached?) {
      await _store.writeResponse(
        c.cacheKey,
        restored(cached.data),
        cachedAt: cached.cachedAt,
      );
    }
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
