import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/conflict_merge.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';
import 'package:tripline/models/expense_ledger.dart';

import 'stopping_store.dart';
import 'sync_simulation.dart';

typedef _Values = Map<String, Set<Object?>>;

/// 各欄還留在裝置上的值與輸入時間。
typedef _Held = Map<String, Map<Object?, int>>;

/// 我的一次輸入，以及輸入當下各欄看過的雲端內容。
class _Input {
  _Input(
    this.id,
    this.value,
    this.seen,
    this.screen, {
    this.restores = false,
    this.saves = 0,
    this.afterMine = false,
  }) : rank = id;

  final int id;
  final Object? value;
  final _Values seen;

  /// 輸入當下畫面上各欄的值，含我還沒存好的。
  final _Values screen;

  /// 改回當時的雲端內容；之前的修改都沒存的話，等於沒改。
  final bool restores;
  final int saves;

  /// 輸入時 App 知道雲端已經是我存好的值；改回更早的內容也要存或問。
  final bool afterMine;

  /// 先後；看過較新的內容後仍選它時會往後排。
  int rank;
}

/// 打開後還沒存的表單：畫面上的內容，以及背後看過的雲端內容。
class _Form {
  const _Form(this.row, this.seen);

  final Row row;
  final _Values seen;
}

/// 分攤是清單，換成文字才能逐欄比對。
Object? _plain(Object? value) => value is List ? jsonEncode(value) : value;

Row _plainRow(Map<String, dynamic> row) => {
  for (final MapEntry(:key, :value) in row.entries) key: _plain(value),
};

class _Player {
  _Player(this.subject, int seed, {required this.stops, required this.repeats})
    : random = Random(seed) {
    sim = SyncSimulation(subject, store: store);
    sim.onSave = (changes) => _checkSave(_plainRow(changes));
    sim.onRefused = (row) => _fail('送出湊不起來的內容 $row');
    sim.beforeRequest = _onRequest;
    sim.loseResponse = () {
      if (!_chance(_bumpy, 12)) return false;
      _unconfirmed.addAll(_justSaved);
      _knownMine.removeAll(_justSaved);
      return true;
    };
  }

  final Subject subject;
  final Random random;

  /// 任一次寫入都可能讓 App 被關掉。
  final bool stops;

  /// 每欄只有三種值，我和旅伴常輸入相同的內容。
  final bool repeats;
  final StoppingStore store = StoppingStore();
  late final SyncSimulation sim;
  final List<String> log = [];

  Row? screen;
  _Form? _form;
  Row? _atDelete;
  bool _bumpy = false;
  bool _deleting = false;
  bool _finished = false;
  int _clock = 0;

  /// 畫面背後的雲端內容，不含蓋在上面的自己的修改。
  final Row _cloud = {};
  int _cloudVersion = 0;
  final Map<String, List<_Input>> _inputs = {};
  final Map<String, _Input> _last = {};
  final Set<String> _byPartner = {};
  final Map<String, int> _byMe = {};

  /// 我存好的內容；還沒確認存好前，之前存的也算看過。
  final _Values _mySaved = {};
  final Map<String, int> _saves = {};
  final Map<String, int> _savedUpTo = {};
  final Map<String, int> _givenUpTo = {};
  final Map<String, int> _replacedUpTo = {};
  final Map<String, int> _sameAsPartner = {};
  final Set<String> _asking = {};

  /// 上一次檢查時還留在裝置上的內容。
  _Held _previous = const {};

  /// 雲端存好了但 App 沒收到回應的欄位；後來又被旅伴改掉就無從得知存過。
  final Set<String> _unconfirmed = {};
  Set<String> _justSaved = const {};

  /// 雲端是我存的，而且這次開啟的 App 收到了回應。
  final Set<String> _knownMine = {};

  /// 處理衝突時，還要送出的修改背後的雲端內容。
  final Row _seenBehind = {};
  final _Values _seenAtDelete = {};

  bool _chance(bool when, int oneIn) => when && random.nextInt(oneIn) == 0;

  Object? _value(String field, String who, Object? not) {
    if (!repeats) return '$who${++_clock}';
    final values = [subject.original[field], 'A', 'B']..remove(not);
    return values[random.nextInt(values.length)];
  }

  /// 看著 [row] 改 [count] 欄。
  Row _changes(String who, Row row, int count) {
    if (subject case final _FormSubject form) {
      return form.changes(random, row, repeats: repeats, clock: ++_clock);
    }
    final fields = [...subject.fields]..shuffle(random);
    return {for (final f in fields.take(count)) f: _value(f, who, row[f])};
  }

  _Values _seenNow() => {
    for (final f in subject.fields)
      f: {if (_cloud.containsKey(f)) _cloud[f], ...?_mySaved[f]},
  };

  _Form _open() => _Form({...screen!}, _seenNow());

  /// 還沒存好就又改同一欄：底仍是第一次改時看到的內容。
  Iterable<Object?> _seenBefore(String f) {
    return _pending(f)?.seen[f]! ?? const [];
  }

  /// 最後一次輸入，已存好或放棄時是 null。
  _Input? _pending(String f) => switch (_last[f]) {
    final last? when !_done(f, last) => last,
    _ => null,
  };

  /// 這次輸入已經存好或放棄。
  bool _done(String f, _Input input) =>
      input.id <= max(_savedUpTo[f] ?? 0, _givenUpTo[f] ?? 0);

  _Input? _inputOf(String field, Object? value) =>
      _inputs[field]?.where((i) => i.value == value).lastOrNull;

  /// 送出的是哪一次輸入：同樣的值輸入過多次時，取不早於雲端那次的第一個。
  _Input? _sent(String field, Object? value) => _inputs[field]
      ?.where((i) => i.value == value && i.rank >= (_byMe[field] ?? 0))
      .firstOrNull;

  Iterable<String> _together(String field) => {
    field,
    for (final group in subject.groups)
      if (group.contains(field)) ...group.where(subject.fields.contains),
  };

  Never _fail(String message) => fail('$message\n${log.join('\n')}');

  void _raise(Map<String, int> to, String field, int id) =>
      to[field] = max(to[field] ?? 0, id);

  void _checkSave(Row changes) {
    final row = _plainRow(sim.row!);
    if (changes.keys.any(_splitFields.contains) &&
        !_splitsShown.contains(_splitOf({...row, ...changes}))) {
      _fail('分攤方式與分攤沒有一起出現過 ${_splitOf({...row, ...changes})}');
    }
    final next = {...row, ...changes};
    if (subject is _FormSubject &&
        !_groupsShown.containsAll(_groupsOf(next, changes.keys))) {
      _fail('存好後的整組內容我沒看過 ${_groupsOf(next, changes.keys)}');
    }
    for (final MapEntry(key: f, :value) in changes.entries) {
      final input = _inputOf(f, value);
      if (row[f] == value) continue;
      for (final g in _together(f)) {
        if (!_byPartner.contains(g) || g != f && changes.containsKey(g)) {
          continue;
        }
        final seen = {
          ...?input?.seen[g],
          for (final other in _together(f))
            if (changes.containsKey(other))
              for (final i in _inputs[other] ?? const <_Input>[])
                if (i.value == changes[other] && !_done(other, i))
                  ...?i.seen[g],
          for (final other in _together(f)) ...?_last[other]?.seen[g],
          if (g != f && _last.containsKey(g)) _last[g]!.value,
          ...?_mySaved[g],
        };
        if (!seen.contains(row[g])) {
          _fail('存 $f=$value 時沒看過旅伴的 $g=${row[g]}');
        }
      }
      if (input != null &&
          _together(f).any(
            (g) => !changes.containsKey(g) && (_byMe[g] ?? 0) > input.rank,
          )) {
        _fail('較舊的 $f=$value 拆開配上較新的同組內容');
      }
      if (input != null && _sent(f, value) == null) {
        _fail('較舊的 $f=$value 蓋掉較新的 ${row[f]}');
      }
    }
    bool together(String f, String g) =>
        _inputs[f]?.any(
          (i) =>
              i.value == changes[f] &&
              (i.id == 0 || (i.screen[g]?.contains(changes[g]) ?? true)),
        ) ??
        true;
    bool isOnOneScreen(String f, String g) => _together(f).any(
      (h) =>
          changes.containsKey(h) &&
          (_inputs[h] ?? const <_Input>[]).any(
            (i) =>
                i.value == changes[h] &&
                (i.screen[f]?.contains(changes[f]) ?? false) &&
                (i.screen[g]?.contains(changes[g]) ?? false),
          ),
    );
    bool isLast(String f) => switch (_last[f]) {
      final last? => last.value == changes[f] && !_done(f, last),
      _ => false,
    };
    for (final f in changes.keys) {
      for (final g in _together(f).where(changes.containsKey)) {
        if (g != f &&
            !together(f, g) &&
            !together(g, f) &&
            !isOnOneScreen(f, g) &&
            !(isLast(f) && isLast(g))) {
          _fail('$f=${changes[f]} 配上輸入時沒看到的 $g=${changes[g]}');
        }
      }
    }
    for (final MapEntry(key: f, :value) in changes.entries) {
      final input = _sent(f, value) ?? _inputOf(f, value);
      _byPartner.remove(f);
      (_mySaved[f] ??= {})
        ..remove(value)
        ..add(value);
      _saves[f] = (_saves[f] ?? 0) + 1;
      if (input == null) continue;
      _byMe[f] = input.rank;
      final last = _last[f];
      _raise(
        _savedUpTo,
        f,
        last != null && last.value == value ? last.id : input.id,
      );
      for (final g in _together(f).where(_asking.contains)) {
        _raise(_givenUpTo, g, _inputOf(f, value)!.id);
      }
    }
    _justSaved = changes.keys.toSet();
    _unconfirmed.removeAll(_justSaved);
    _knownMine.addAll(_justSaved);
    log.add('    存好 $changes');
  }

  void _onRequest(String method) {
    if (_chance(_bumpy, 12)) offline();
    if (method == 'DELETE' && sim.row != null) _atDelete = {...sim.row!};
    if (method == 'GET' || !_bumpy) return;
    if (_chance(sim.row != null, 6)) partner();
    if (method == 'DELETE' && sim.row != null) _atDelete = {...sim.row!};
    if (_chance(true, 12)) {
      log.add('    拒絕 $method');
      throw failure(400, 'DATA_VALIDATION');
    }
  }

  /// 我看過的整組內容：打開的畫面、存檔時的表單，以及處理衝突時選的那一邊。
  final Set<String> _groupsShown = {};

  Iterable<String> _groupsOf(
    Map<String, dynamic> row, [
    Iterable<String>? of,
  ]) => [
    for (final group in subject.groups)
      if (of == null || of.any(group.contains))
        '${[for (final f in group.where(subject.fields.contains)) _plain(row[f])]}',
  ];

  static const _splitFields = {'splitMethod', 'splits'};
  final Set<String> _splitsShown = {};

  /// 選「你的」時整組的內容。
  final List<Row> _chosen = [];

  static String _splitOf(Map<String, dynamic> row) =>
      '${row['splitMethod']} ${_plain(row['splits'])}';

  Future<void> look() async {
    final online = sim.online;
    sim.online = false;
    final cached = await sim.look();
    sim.online = online;
    var fresh = online;
    try {
      screen = online ? await sim.look() : cached;
    } on OfflineSendFailure {
      screen = cached;
      fresh = false;
    }
    if (screen == null) return;
    _groupsShown.addAll(_groupsOf(screen!));
    final mine = await _held(conflicts: false);
    if (!_splitFields.any(mine.containsKey)) {
      _splitsShown.add(_splitOf(screen!));
    }
    if (!fresh) return;
    for (final f in subject.fields) {
      if (!mine.containsKey(f)) _cloud[f] = _plain(screen![f]);
    }
    _cloudVersion = sim.row?['version'] as int? ?? 0;
  }

  void partner() {
    final changes = _changes('P', sim.row!, 1);
    for (final MapEntry(key: f, :value) in _plainRow(changes).entries) {
      if (value == _plain(sim.row![f])) continue;
      if (_last[f] case final mine? when mine.value == _plain(sim.row![f])) {
        _sameAsPartner[f] = mine.id;
      }
      _byPartner.add(f);
      _knownMine.remove(f);
      _byMe.remove(f);
    }
    log.add('  旅伴 $changes');
    sim.partner(changes);
    _splitsShown.add(_splitOf(sim.row!));
  }

  Future<void> edit() async {
    if (screen == null) return;
    final form = _form != null && random.nextBool() ? _form! : _open();
    final isOld =
        identical(form, _form) && (form.row['version'] as int) < _cloudVersion;
    if (identical(form, _form)) _form = null;
    final seen = form.row;
    final behind = {
      for (final f in subject.fields)
        f: {...form.seen[f]!, if (isOld) _plain(seen[f])},
    };
    final sent = _changes('M', seen, 1 + random.nextInt(2));
    final changes = _plainRow(sent);
    _splitsShown.add(_splitOf({...seen, ...sent}));
    _groupsShown.addAll(_groupsOf({...seen, ...sent}));
    log.add('改 $changes（看到 v${seen['version']}，${sim.online ? '連線' : '離線'}）');
    final before = {..._last};
    for (final MapEntry(key: f, :value) in changes.entries) {
      final input = _Input(
        ++_clock,
        value,
        {
          for (final g in subject.fields) g: {...behind[g]!},
        }..[f]!.addAll(_seenBefore(f)),
        {
          for (final g in subject.fields)
            g: {_plain(seen[g]), changes[g] ?? _plain(seen[g])},
        },
        restores:
            behind[f]!.contains(value) ||
            _seenBefore(f).contains(value) ||
            _seenBehind.containsKey(f) && _seenBehind[f] == value,
        saves: _saves[f] ?? 0,
        afterMine: _knownMine.contains(f),
      );
      (_inputs[f] ??= []).add(input);
      _last[f] = input;
    }
    try {
      await subject.patch(sim.engine, seen, sent);
      await look();
    } on ApiError catch (e) {
      log.add('  表單顯示 ${e.code}');
      _undo(before);
    }
  }

  void _undo(Map<String, _Input> before, [bool Function(String f)? when]) {
    for (final f in _last.keys.toList()) {
      final older = before[f];
      if (identical(older, _last[f]) || !(when?.call(f) ?? true)) continue;
      _inputs[f]!.remove(_last[f]);
      older == null ? _last.remove(f) : _last[f] = older;
    }
  }

  Future<void> remove() async {
    final seen = screen;
    if (seen == null) return;
    log.add('刪除（看到 v${seen['version']}）');
    _deleting = true;
    _seenAtDelete.addAll(_seenNow());
    try {
      await subject.delete(sim.engine, seen);
      await look();
    } on ApiError catch (e) {
      log.add('  畫面顯示 ${e.code}');
    }
  }

  Future<void> resolve({bool? ours}) async {
    final conflicts = await sim.conflicts();
    if (conflicts.isEmpty) return;
    final c = conflicts[random.nextInt(conflicts.length)];
    final (oursOf, theirsOf, baseOf) = (
      _plainRow(c.ours),
      _plainRow(c.theirs),
      _plainRow(c.base ?? const {}),
    );
    _splitsShown
      ..add(_splitOf(theirsOf))
      ..add(_splitOf({...baseOf, ...oursOf}));
    _groupsShown.addAll(_groupsOf({...theirsOf, ...baseOf, ...oursOf}));
    final choice = ours ?? random.nextBool();
    log.add(
      '選${choice ? '你的' : '對方的'} ${c.kind.name} ${c.conflictFields} '
      '${c.ours} / ${c.theirs}',
    );
    if (c.kind == ConflictKind.rejected) {
      _give(oursOf.entries);
      await sim.engine.resolveConflictKeepTheirs(c);
      return;
    }
    final asked = c.kind == ConflictKind.deleteStale
        ? subject.fields
        : c.conflictFields.where(subject.fields.contains);
    for (final f in asked.where(c.theirs.containsKey)) {
      if ((c.newVersion ?? 0) >= _cloudVersion) _cloud[f] = theirsOf[f];
      (_seenAtDelete[f] ??= {}).add(theirsOf[f]);
      if (!choice) continue;
      for (final input in _inputs.values.expand((inputs) => inputs)) {
        (input.seen[f] ??= {}).add(theirsOf[f]);
      }
    }
    if (c.kind == ConflictKind.stale) {
      _seenBehind.addAll({
        for (final f in c.ours.keys)
          if (c.theirs.containsKey(f)) f: theirsOf[f],
      });
      for (final input in _inputs.values.expand((inputs) => inputs)) {
        oursOf.forEach((f, value) => (input.screen[f] ??= {}).add(value));
      }
    }
    if (!choice) {
      _give(
        oursOf.entries.where(
          (e) => c.base == null || c.conflictFields.contains(e.key),
        ),
      );
      await sim.engine.resolveConflictMergeTheirs(c);
      return;
    }
    if (c.kind == ConflictKind.stale) {
      if (subject is _FormSubject) _chosen.add({...?c.base, ...c.ours});
      for (final f in asked) {
        final chosen = c.ours.containsKey(f) ? oursOf[f] : baseOf[f];
        for (final input in _inputs.values.expand((inputs) => inputs)) {
          (input.screen[f] ??= {}).add(chosen);
        }
        if (!c.ours.containsKey(f) && _last.containsKey(f)) {
          _raise(_givenUpTo, f, _last[f]!.id);
        }
        if (_last[f] case final last? when last.value == theirsOf[f]) {
          _sameAsPartner[f] = last.id;
        }
        if (chosen == theirsOf[f]) continue;
        final input = _inputOf(f, chosen);
        if (input == null) {
          (_inputs[f] ??= []).add(
            _Input(0, chosen, _seenNow(), {})..rank = ++_clock,
          );
        } else if (_together(f).any(_byMe.containsKey) ||
            !c.ours.containsKey(f)) {
          input.rank = ++_clock;
        }
      }
    }
    await sim.engine.resolveConflictKeepOurs(c);
  }

  void _give(Iterable<MapEntry<String, dynamic>> values) {
    for (final MapEntry(key: f, :value) in values) {
      if (_inputOf(f, value) case final input?) _raise(_givenUpTo, f, input.id);
    }
  }

  Future<void> flush() async {
    log.add('同步');
    final result = await sim.engine.flushQueue();
    log.add('  存好 ${result.synced} 筆、要問 ${result.conflicts.length} 筆');
  }

  Future<void> step() async {
    if (!stops || random.nextInt(5) != 0) return act();
    final before = {..._last};
    final given = {..._givenUpTo};
    final heldBefore = await _held();
    store.writesLeft = random.nextInt(8);
    _justSaved = const {};
    try {
      await act();
    } on StoppedApp {
      log.add('  App 被關掉');
    }
    if (!store.stopped) {
      store.restart();
      return;
    }
    _unconfirmed.addAll(_justSaved);
    _knownMine.clear();
    await pumpEventQueue();
    store.restart();
    sim.openEngine();
    final held = await _held();
    for (final f in _givenUpTo.keys.toList()) {
      if (held[f]?.containsKey(_last[f]?.value) ?? false) {
        _givenUpTo[f] = given[f] ?? 0;
      }
    }
    int newest(Iterable<Map<Object?, int>?> values) =>
        [0, for (final v in values) ...?v?.values].reduce(max);
    final earlier = newest(heldBefore.values);
    _undo(
      before,
      (f) =>
          newest([held[f]]) <= earlier && (_savedUpTo[f] ?? 0) < _last[f]!.id,
    );
    await look();
  }

  Future<void> act() async {
    switch (random.nextInt(20)) {
      case < 6:
        await edit();
      case < 9:
        if (sim.row != null) partner();
      case < 11:
        await look();
      case < 13:
        sim.online = !sim.online;
        log.add(sim.online ? '連線' : '離線');
      case < 16:
        await flush();
      case 16:
        await Future.wait([flush(), edit()]);
      case 17:
        log.add('重開 App');
        _knownMine.clear();
        sim.openEngine();
        await look();
      case 18:
        await resolve();
        await look();
      default:
        if (random.nextInt(4) == 0) {
          await remove();
        } else if (screen != null) {
          log.add('打開表單');
          _form = _open();
        }
    }
  }

  Future<void> play(int steps) async {
    await look();
    _bumpy = true;
    for (var i = 0; i < steps && !_finished; i++) {
      await step();
      await _checkNothingLost();
    }
    _bumpy = false;
    sim.online = true;
    for (var i = 0; i < 12; i++) {
      await flush();
      await _checkNothingLost();
      await resolve(ours: true);
    }
    await flush();
    await _checkNothingLost();
    expect(await sim.conflicts(), isEmpty, reason: log.join('\n'));
    expect(await sim.store.readQueue(), isEmpty, reason: log.join('\n'));
  }

  /// 還沒存好、仍留在裝置上的各欄內容。
  Future<_Held> _held({bool conflicts = true}) async {
    final _Held held = {};
    void add(Map<String, dynamic> ours, Map<String, int> entered) =>
        _plainRow(ours).forEach((f, value) {
          final times = held[f] ??= {};
          times[value] = max(times[value] ?? 0, entered[f] ?? 0);
        });
    void addEdit(QueuedMutation? m) {
      final rebase = m?.method == 'PATCH'
          ? SyncSimulation.registry[m!.type]?.rebase
          : null;
      if (rebase == null) return;
      final edit = FieldEdit.of(m!, rebase);
      add(edit.ours, edit.entered);
      if (subject is! _FormSubject || !conflicts) return;
      final together = edit.ours.keys.expand(_together).toSet();
      add({
        for (final f in together)
          if (!edit.ours.containsKey(f) && (edit.base?.containsKey(f) ?? false))
            f: edit.base![f],
      }, const {});
    }

    for (final q in await sim.store.readQueue()) {
      addEdit(q);
      if (conflicts) addEdit(q.editToRestore);
    }
    if (!conflicts) return held;
    for (final c in await sim.conflicts()) {
      add(c.ours, c.entered ?? const {});
      if (c.kind == ConflictKind.stale) {
        add({
          for (final f in c.conflictFields)
            if (!c.ours.containsKey(f) && (c.base?.containsKey(f) ?? false))
              f: c.base![f],
        }, const {});
      }
      addEdit(c.editToRestore);
    }
    return held;
  }

  /// 裝置上還有我輸入的 [f]；衝突裡只是同組補上的不算。
  bool _isTyped(String f, _Held held) =>
      held[f]?.entries.any((e) => e.value > 0 || e.key == _last[f]!.value) ??
      false;

  bool _isSafe(String f, _Held held) {
    final last = _last[f]!;
    return (_savedUpTo[f] ?? 0) >= last.id ||
        (_givenUpTo[f] ?? 0) >= last.id ||
        (held[f]?.containsKey(last.value) ?? false) ||
        (_replacedUpTo[f] ?? 0) >= last.id ||
        _replaced(f) ||
        last.restores &&
            !(last.afterMine && _knownMine.contains(f)) &&
            (_byPartner.contains(f) || !_unconfirmed.contains(f)) &&
            (last.saves == (_saves[f] ?? 0) ||
                _unconfirmed.contains(f) && _byPartner.contains(f));
  }

  /// 各欄最後的輸入合起來不成立：整組改用最後一次輸入時畫面上的，較早的不留。
  bool _replaced(String f) {
    if (subject is! _FormSubject || _together(f).length == 1) return false;
    final group = _together(f);
    final later = group.any(
      (g) => (_last[g]?.id ?? 0) > _last[f]!.id || _chosen.isNotEmpty,
    );
    if (!later) return false;
    final latest = [
      for (final g in group) ?_last[g],
    ].reduce((a, b) => b.id > a.id ? b : a);
    final lastScreen = {
      ...?sim.row,
      for (final g in group)
        if (latest.screen[g] case final shown?) g: _unplain(g, shown.first),
    };
    return [sim.row, lastScreen, ..._chosen].nonNulls.any(
      (row) => [_previous, null].any((held) {
        final combined = {
          ...?sim.row,
          ...row,
          for (final g in group)
            if (_last[g] case final last? when held == null || !_done(g, last))
              g: _unplain(g, last.value)
            else if (_newestTyped(held?[g]) case final value?)
              g: _unplain(g, value),
        };
        return !subject.accepts(combined) ||
            !_splitsShown.contains(_splitOf(combined));
      }),
    );
  }

  static Object? _newestTyped(Map<Object?, int>? values) {
    final typed = {...?values}..removeWhere((_, at) => at == 0);
    if (typed.isEmpty) return null;
    return typed.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  static Object? _unplain(String field, Object? value) =>
      field == 'splits' ? jsonDecode(value! as String) : value;

  Future<void> _checkNothingLost() async {
    if (_deleting && sim.row == null) {
      if (subject.asksBeforeDelete) {
        for (final f in _byPartner) {
          final seen = {...?_seenAtDelete[f], ...?_mySaved[f]};
          if (!seen.contains(_plain(_atDelete?[f]))) {
            _fail('刪掉沒看過的旅伴 $f=${_atDelete?[f]}');
          }
        }
      }
      _finished = true;
      return;
    }
    final conflicts = await sim.conflicts();
    final held = await _held();
    for (final MapEntry(key: f, value: values) in _mySaved.entries) {
      if (!held.containsKey(f)) _mySaved[f] = {values.last};
    }
    final settled = <String>{};
    for (final MapEntry(key: f, value: last) in _last.entries) {
      final same =
          _plain(sim.row?[f]) == last.value || _sameAsPartner[f] == last.id;
      if (!same || _isTyped(f, held)) continue;
      if (_isTyped(f, _previous)) settled.add(f);
      if (!_done(f, last)) {
        _raise(_savedUpTo, f, last.id);
        _mySaved[f] = {last.value};
        settled.add(f);
      }
    }
    for (final f in settled) {
      for (final g in _together(f).where(_asking.contains)) {
        if (!settled.contains(g)) _raise(_givenUpTo, g, _last[f]!.id);
      }
    }
    for (final MapEntry(key: f, value: last) in _last.entries) {
      if (!_isSafe(f, held)) _fail('$f=${last.value} 不見了');
      if (!(held[f]?.containsKey(last.value) ?? false) && _replaced(f)) {
        _raise(_replacedUpTo, f, last.id);
      }
    }
    _previous = held;
    final asking = conflicts.where((c) => c.kind != ConflictKind.rejected);
    expect(asking.length, lessThanOrEqualTo(1), reason: log.join('\n'));
    _asking.clear();
    for (final m in await sim.store.readQueue()) {
      _asking.addAll((m.entered ?? const {}).keys);
      _asking.addAll((m.editToRestore?.entered ?? const {}).keys);
    }
    for (final c in asking) {
      _asking.addAll(c.ours.keys);
      _asking.addAll((c.editToRestore?.entered ?? const {}).keys);
      expect(
        c.kind == ConflictKind.deleteStale || c.conflictFields.isNotEmpty,
        isTrue,
        reason: log.join('\n'),
      );
    }
  }
}

/// 有同組欄位的表單，每次改的內容都湊得起來。
abstract interface class _FormSubject {
  /// 看著 [row] 改一次。
  Row changes(
    Random random,
    Row row, {
    required bool repeats,
    required int clock,
  });
}

/// 還款的金額、幣別與付錢、收錢的人。
class _RepaymentSubject extends LedgerSubject implements _FormSubject {
  const _RepaymentSubject() : super(LedgerCollection.repayments, 'r1');

  @override
  String get name => '還款';
  @override
  List<String> get fields => const [
    'note',
    'amount',
    'currency',
    'fromId',
    'toId',
  ];
  @override
  Row get original => {
    'id': 'r1',
    'currency': 'JPY',
    'amount': 100,
    'fromId': 'm1',
    'toId': 'm2',
    'date': '2027-01-01',
    'note': 'note0',
    'version': 1,
  };

  @override
  bool accepts(Row row) => row['fromId'] != row['toId'];

  @override
  Row changes(
    Random random,
    Row row, {
    required bool repeats,
    required int clock,
  }) {
    final n = repeats ? random.nextInt(2) : clock;
    String other() => (['m1', 'm2', 'm3', 'm4']
      ..removeWhere(
        (m) => m == row['fromId'] || m == row['toId'],
      ))[random.nextInt(2)];
    final next = switch (random.nextInt(6)) {
      0 => {'note': 'N$n'},
      1 => {'currency': 'C$n'},
      2 => {'amount': 200 + n},
      3 => {'fromId': other()},
      4 => {'toId': other()},
      _ => {'fromId': row['toId'], 'toId': row['fromId']},
    };
    final same = next.entries.every((e) => row[e.key] == e.value);
    if (same) return {'note': row['note'] == 'N0' ? 'N1' : 'N0'};
    return accepts({...row, ...next}) ? next : {'toId': other()};
  }
}

/// 金額、幣別、分攤方式與分攤值；每次改的內容都湊得起來。
class _MoneySubject extends ExpenseSubject implements _FormSubject {
  const _MoneySubject();

  @override
  String get name => '支出的金額與幣別';
  @override
  List<String> get fields => const [
    'title',
    'amount',
    'currency',
    'splitMethod',
    'splits',
  ];

  static List<Row> _split(String method, int amount, int first) => [
    for (final (i, value) in switch (method) {
      'exact' => [first, amount - first],
      'shares' => [first, 1],
      _ => [null, null],
    }.indexed)
      {'memberId': 'm${i + 1}', 'value': ?value},
  ];

  @override
  Row changes(
    Random random,
    Row row, {
    required bool repeats,
    required int clock,
  }) {
    int number() => repeats ? 100 * (1 + random.nextInt(2)) : 1000 + 2 * clock;
    int share(String method) => method == 'shares'
        ? 1 + random.nextInt(2)
        : 10 * (1 + random.nextInt(repeats ? 2 : 9));
    final method = row['splitMethod'] as String;
    // 金額和分攤對不起來時表單不能儲存，要先把分攤改對。
    if (!accepts(row)) {
      return {'splits': _split(method, row['amount'] as int, share(method))};
    }
    final next = switch (random.nextInt(6)) {
      0 => {'title': repeats ? 'T${random.nextInt(2)}' : 'T$clock'},
      1 => {'currency': repeats ? 'C${random.nextInt(2)}' : 'C$clock'},
      2 || 3 => switch (number()) {
        final amount => {
          'amount': amount,
          if (method == 'exact')
            'splits': _split(method, amount, share(method)),
        },
      },
      4 => switch ((['equal', 'exact', 'shares']
        ..remove(method))[random.nextInt(2)]) {
        final method => {
          'splitMethod': method,
          'splits': _split(method, row['amount'] as int, share(method)),
        },
      },
      _ => {
        'splits': _split(method, row['amount'] as int, share(method)),
        if (random.nextBool())
          'currency': repeats ? 'C${random.nextInt(2)}' : 'C$clock',
      },
    };
    final changed = {
      for (final MapEntry(:key, :value) in next.entries)
        if (_plain(value) != _plain(row[key])) key: value,
    };
    return changed.isEmpty
        ? {'title': row['title'] == 'T0' ? 'T1' : 'T0'}
        : changed;
  }
}

void main() {
  void run(
    Subject subject,
    String when, {
    required bool Function(int seed) stops,
    bool repeats = false,
    List<int> more = const [],
  }) => test(
    '${subject.name}$when：固定種子的隨機操作，我最後輸入的值不會不見，旅伴的值不會沒問就被蓋掉或刪掉',
    () async {
      for (final seed in [
        for (var seed = 1; seed <= 300; seed++) seed,
        ...more,
      ]) {
        final player = _Player(
          subject,
          seed,
          stops: stops(seed),
          repeats: repeats,
        );
        try {
          await player.play(30);
        } on TestFailure catch (e) {
          fail('種子 $seed：${e.message}');
        }
      }
    },
  );

  for (final subject in const [
    ...subjects,
    _MoneySubject(),
    _RepaymentSubject(),
  ]) {
    run(subject, '', stops: (_) => false);
    run(subject, '（隨時可能被關掉）', stops: (_) => true, more: const [1060]);
    run(
      subject,
      '（常輸入相同的值，一半會被關掉）',
      stops: (seed) => seed.isEven,
      repeats: true,
      more: const [481, 669, 935],
    );
  }
}
