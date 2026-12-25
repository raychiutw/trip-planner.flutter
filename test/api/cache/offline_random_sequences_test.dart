import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';

import 'stopping_store.dart';
import 'sync_simulation.dart';

class _Player {
  _Player(this.subject, int seed, {required this.stops})
    : random = Random(seed) {
    sim = SyncSimulation(subject, store: store);
    sim.onSave = _checkSave;
    sim.beforeRequest = _onRequest;
    sim.loseResponse = () => _chance(_bumpy, 12);
  }

  final Subject subject;
  final Random random;

  /// 任一次寫入都可能讓 App 被關掉。
  final bool stops;
  final StoppingStore store = StoppingStore();
  late final SyncSimulation sim;
  final List<String> log = [];

  Row? screen;
  Row? _atDelete;
  bool _bumpy = false;
  bool _deleting = false;
  bool _finished = false;
  int _clock = 0;
  final Map<String, int> _enteredAt = {};
  final Map<String, String> _last = {};
  final Set<String> _partners = {};
  final Map<String, Set<String>> _seen = {};
  final Map<String, Set<String>> _allowed = {};
  final Set<String> _saved = {};
  final Set<String> _given = {};

  bool _chance(bool when, int oneIn) => when && random.nextInt(oneIn) == 0;

  String _key(String field, Object? value) => '$field=$value';

  void _checkSave(Row changes) {
    for (final MapEntry(key: f, :value) in changes.entries) {
      final before = sim.row![f];
      if (before == value) continue;
      final mine = _key(f, value);
      final current = _key(f, before);
      if (_partners.contains(current) &&
          !(_allowed[mine]?.contains(current) ?? false)) {
        fail('沒問就蓋掉旅伴的 $current，改成 $value\n${log.join('\n')}');
      }
      final older = _enteredAt[mine];
      final newer = _enteredAt[current];
      if (older != null && newer != null && older < newer) {
        fail('較舊的 $mine 蓋掉較新的 $current\n${log.join('\n')}');
      }
    }
    for (final e in changes.entries) {
      _saved.add(_key(e.key, e.value));
    }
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

  Future<void> look() async {
    final online = sim.online;
    sim.online = false;
    final cached = await sim.look();
    sim.online = online;
    try {
      screen = online ? await sim.look() : cached;
    } on OfflineSendFailure {
      screen = cached;
    }
    if (screen == null) return;
    for (final f in subject.fields) {
      (_seen[f] ??= {}).add(_key(f, screen?[f]));
    }
  }

  void partner() {
    final f = subject.fields[random.nextInt(3)];
    final value = 'P${++_clock}';
    _partners.add(_key(f, value));
    log.add('  旅伴 $f=$value');
    sim.partner({f: value});
  }

  Future<void> edit() async {
    final seen = screen;
    if (seen == null) return;
    final fields = [...subject.fields]..shuffle(random);
    final changes = {
      for (final f in fields.take(1 + random.nextInt(2))) f: 'M${++_clock}',
    };
    log.add('改 $changes（看到 v${seen['version']}，${sim.online ? '連線' : '離線'}）');
    final before = {..._last};
    for (final MapEntry(key: f, :value) in changes.entries) {
      _enteredAt[_key(f, value)] = _clock;
      _allowed[_key(f, value)] = {...?_seen[f]};
      _last[f] = value;
    }
    try {
      await subject.patch(sim.engine, seen, changes);
      await look();
    } on ApiError catch (e) {
      log.add('  表單顯示 ${e.code}');
      _last
        ..clear()
        ..addAll(before);
    }
  }

  Future<void> remove() async {
    final seen = screen;
    if (seen == null) return;
    log.add('刪除（看到 v${seen['version']}）');
    _deleting = true;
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
    final choice = ours ?? random.nextBool();
    log.add(
      '選${choice ? '你的' : '對方的'} ${c.kind.name} ${c.conflictFields} '
      '${c.ours} / ${c.theirs}',
    );
    if (c.kind == ConflictKind.rejected) {
      _give(c.ours.entries);
      await sim.engine.resolveConflictKeepTheirs(c);
      return;
    }
    if (c.kind == ConflictKind.deleteStale || choice) {
      for (final f in subject.fields) {
        if (c.theirs.containsKey(f)) {
          (_seen[f] ??= {}).add(_key(f, c.theirs[f]));
        }
      }
    }
    if (choice) {
      for (final f in {...c.ours.keys, ...c.conflictFields}) {
        final chosen = c.ours.containsKey(f) ? c.ours[f] : c.base?[f];
        final key = _key(f, chosen);
        (_seen[f] ??= {}).add(_key(f, c.theirs[f]));
        final asked =
            c.kind == ConflictKind.deleteStale || c.conflictFields.contains(f);
        if (asked) {
          for (final mine in {key, _key(f, _last[f])}) {
            (_allowed[mine] ??= {}).add(_key(f, c.theirs[f]));
          }
        }
        final sawNewer =
            c.conflictFields.contains(f) &&
            _enteredAt.containsKey(_key(f, c.theirs[f]));
        if (chosen != c.theirs[f] &&
            (c.base == null || !c.ours.containsKey(f) || sawNewer)) {
          _enteredAt[key] = ++_clock;
        }
      }
      await sim.engine.resolveConflictKeepOurs(c);
    } else {
      _give(c.ours.entries.where((e) => c.conflictFields.contains(e.key)));
      if (c.base == null) _give(c.ours.entries);
      await sim.engine.resolveConflictMergeTheirs(c);
    }
  }

  void _give(Iterable<MapEntry<String, dynamic>> values) =>
      _given.addAll(values.map((e) => _key(e.key, e.value)));

  Future<void> flush() async {
    log.add('同步');
    final result = await sim.engine.flushQueue();
    log.add('  存好 ${result.synced} 筆、要問 ${result.conflicts.length} 筆');
  }

  Future<void> step() async {
    if (!stops || random.nextInt(5) != 0) return act();
    final before = {..._last};
    final given = {..._given};
    store.writesLeft = random.nextInt(8);
    try {
      await act();
    } on StoppedApp {
      log.add('  App 被關掉');
    }
    if (!store.stopped) {
      store.restart();
      return;
    }
    await pumpEventQueue();
    store.restart();
    sim.openEngine();
    final kept = await _kept();
    _given.removeWhere(
      (key) => !given.contains(key) && _holds(kept, key.split('=').last),
    );
    for (final MapEntry(key: f, :value) in _last.entries.toList()) {
      final older = before[f];
      if (older == value || _found(f, value, kept)) continue;
      older == null ? _last.remove(f) : _last[f] = older;
    }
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
        sim.openEngine();
        await look();
      case 18:
        await resolve();
      default:
        if (random.nextInt(4) == 0) await remove();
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

  Future<String> _kept() async =>
      '${[
        for (final q in await sim.store.readQueue()) ...[q.args, q.editToRestore?.args],
        for (final c in await sim.conflicts()) ...[c.ours, c.editToRestore?.args],
      ]}';

  bool _holds(String kept, String value) =>
      RegExp('\\b$value\\b').hasMatch(kept);

  bool _found(String field, String value, String kept) {
    final key = _key(field, value);
    return _saved.contains(key) || _given.contains(key) || _holds(kept, value);
  }

  Future<void> _checkNothingLost() async {
    if (_deleting && sim.row == null) {
      if (subject.needsVersion) {
        for (final f in subject.fields) {
          final deleted = _key(f, _atDelete?[f]);
          if (_partners.contains(deleted) &&
              !(_seen[f]?.contains(deleted) ?? false)) {
            fail('刪掉沒看過的旅伴 $deleted\n${log.join('\n')}');
          }
        }
      }
      _finished = true;
      return;
    }
    final conflicts = await sim.conflicts();
    final kept = await _kept();
    for (final MapEntry(key: f, :value) in _last.entries) {
      if (!_found(f, value, kept)) {
        fail('${_key(f, value)} 不見了\n${log.join('\n')}');
      }
    }
    final asking = conflicts.where((c) => c.kind != ConflictKind.rejected);
    expect(asking.length, lessThanOrEqualTo(1), reason: log.join('\n'));
    for (final c in asking) {
      expect(
        c.kind == ConflictKind.deleteStale || c.conflictFields.isNotEmpty,
        isTrue,
        reason: log.join('\n'),
      );
    }
  }
}

class _MoneySubject extends ExpenseSubject {
  const _MoneySubject();

  @override
  String get name => '支出的金額與分攤';
  @override
  List<String> get fields => const ['title', 'amount', 'splitMethod'];
}

void main() {
  for (final subject in const [...subjects, _MoneySubject()]) {
    for (final stops in [false, true]) {
      final when = stops ? '（隨時可能被關掉）' : '';
      test(
        '${subject.name}$when：固定種子的隨機操作，我最後輸入的值不會不見，旅伴的值不會沒問就被蓋掉或刪掉',
        () async {
          for (var seed = 1; seed <= 300; seed++) {
            final player = _Player(subject, seed, stops: stops);
            try {
              await player.play(30);
            } on TestFailure catch (e) {
              fail('種子 $seed：${e.message}');
            }
          }
        },
      );
    }
  }
}
