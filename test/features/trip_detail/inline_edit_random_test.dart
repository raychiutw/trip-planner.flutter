import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/ui/tp_button.dart';
import 'package:tripline/ui/tp_compact_time_field.dart';

import 'inline_edit_harness.dart';

const _seeds = [1, 4, 6, 9, 12, 26, 42, 44, 82];

const _small = {
  'start': ['06:00', '07:00', '08:00'],
  'end': ['19:00', '20:00', '21:00'],
  'note': ['A', 'B', 'C'],
};

class _Input {
  _Input(this.value);

  final String value;

  /// 曾經存進雲端，或畫面收到的雲端內容就是它。
  bool saved = false;

  /// 改回畫面收到的雲端內容，等於不改；之後更早的輸入存成了才又要存。回應遺失時不知道有沒有存成，不算。
  bool reverted = false;
}

class _Request {
  _Request(this.changes, this.respond);

  final Map<String, String> changes;
  final void Function(String how) respond;
}

/// 使用者與旅伴交錯改同一個停留點，回應的順序與結果都隨機。
class _Player {
  _Player(this.tester, int seed, this.fields, {required this.repeats})
    : random = Random(seed);

  final WidgetTester tester;
  final Random random;
  final List<String> fields;

  /// 每欄只有三種值，我和旅伴常輸入相同的內容。
  final bool repeats;

  final log = <String>[];
  final cloud = {'start': '05:00', 'end': '18:00', 'note': 'N0'};
  final requests = <_Request>[];
  var version = 1;
  var _screenVersion = 1;
  var _count = 0;
  var _away = false;

  final _last = <String, _Input>{};

  /// 旅伴最後改到該欄的版本；之後我又存過就沒有。
  final _partnerWrote = <String, int>{};

  /// 我看過的該欄雲端內容。
  final _seen = <String, ({int version, String value})>{};
  late Map<String, String> _screen;

  /// 這次輸入前，輸入框實際顯示的內容。
  String? _shown;

  late final GoRouter _router = GoRouter.of(
    tester.element(find.byType(Scaffold).first),
  );
  late final ProviderContainer _container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  );
  final _reload = find.byKey(const ValueKey('inline-edit-reload'));
  final _discard = find.byKey(const ValueKey('inline-edit-discard'));
  final _keepMine = find.text('保留我的版本');

  Never _fail(String why) => fail('$why\n${log.join('\n')}');

  Future<void> _settle() async {
    await tester.pump();
    for (final ms in const [50, 400, 400]) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> _tap(Finder finder) async {
    if (finder.evaluate().isEmpty) return;
    await tester.ensureVisible(finder.first);
    await _settle();
    await tester.tap(finder.first, warnIfMissed: false);
    await _settle();
  }

  Future<int?> _send(Map<String, String> changes, int? expected) {
    final done = Completer<int?>();
    requests.add(
      _Request(changes, (how) {
        log.add('  回應 $how $changes（v$expected，雲端 v$version $cloud）');
        if (how == '500') {
          return done.completeError(
            const ApiError(status: 500, code: 'X', message: 'x'),
          );
        }
        if (how == 'offline') return done.completeError(_offline);
        if (expected != version) {
          return done.completeError(
            const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x'),
          );
        }
        version++;
        final written = <String>{};
        for (final MapEntry(key: f, :value) in changes.entries) {
          if (cloud[f] == value) continue;
          written.add(f);
          final wrote = _partnerWrote.remove(f) ?? 0;
          final seen = _seen[f];
          if (wrote > (seen?.version ?? 0) && cloud[f] != seen?.value) {
            _fail('$f=$value 沒問就蓋掉旅伴的 ${cloud[f]}');
          }
          cloud[f] = value;
        }
        for (final MapEntry(key: f, value: input) in _last.entries) {
          if (cloud[f] == input.value) {
            input.saved = true;
          } else if (written.contains(f) && how != 'lost') {
            input.reverted = false;
          }
        }
        how == 'lost' ? done.completeError(_offline) : done.complete(version);
      }),
    );
    return done.future;
  }

  static final _offline = DioException.connectionError(
    requestOptions: RequestOptions(path: '/'),
    reason: 'x',
  );

  Future<void> _land(String how) async {
    requests.removeAt(random.nextInt(requests.length)).respond(how);
    await _settle();
  }

  String _next(String f) {
    if (repeats) return _small[f]![random.nextInt(3)];
    final n = _count++;
    if (f == 'note') return '第$n次';
    final hour = (f == 'start' ? 6 : 19) + n % 4;
    return '${'$hour'.padLeft(2, '0')}:${'${n ~/ 4 % 60}'.padLeft(2, '0')}';
  }

  Future<void> _type() async {
    final f = fields[random.nextInt(fields.length)];
    final value = _next(f);
    final typed = f == 'note' ? await _typeNote(value) : await _pick(f, value);
    if (!typed) return;
    if ((_last[f]?.saved ?? true) || _shown == _screen[f]) _see(f);
    _last[f] = _Input(value)..reverted = value == _screen[f];
    log.add('改 $f：$_shown → $value（看到 v$_screenVersion）');
  }

  Future<bool> _typeNote(String value) async {
    if (noteField.evaluate().isEmpty) {
      if (noteText.evaluate().isEmpty) await _tap(find.text('首里城'));
      if (noteText.evaluate().isEmpty) return false;
      await tester.tapAt(
        tester.getRect(noteText).topLeft + const Offset(20, 34),
      );
      await _settle();
    }
    if (noteField.evaluate().isEmpty) return false;
    _shown = tester.widget<TextField>(noteField).controller!.text;
    if (_shown == value) return false;
    await tester.enterText(noteField, value);
    await _settle();
    return true;
  }

  Future<bool> _pick(String f, String value) async {
    if (timeEditor.evaluate().isEmpty) await _tap(timeButton);
    final button = find.byKey(ValueKey('entry-time-$f'));
    final field = find.ancestor(
      of: button,
      matching: find.byType(TpCompactTimeField),
    );
    final wheel = find.descendant(
      of: field,
      matching: find.byType(CupertinoDatePicker),
    );
    if (button.evaluate().isEmpty) return false;
    if (!tester.widget<TpCompactTimeField>(field).enabled) return false;
    if (wheel.evaluate().isEmpty) await _tap(button);
    if (wheel.evaluate().isEmpty) return false;
    final TimeOfDay(:hour, :minute) = tester
        .widget<TpCompactTimeField>(field)
        .value!;
    _shown = [
      for (final part in [hour, minute]) '$part'.padLeft(2, '0'),
    ].join(':');
    final [h, m] = value.split(':').map(int.parse).toList();
    tester
        .widget<CupertinoDatePicker>(wheel.first)
        .onDateTimeChanged(DateTime(2000, 1, 1, h, m));
    await _settle();
    return true;
  }

  void _partner() {
    final f = fields[random.nextInt(fields.length)];
    final value = _next(f);
    if (cloud[f] == value) return;
    version++;
    cloud[f] = value;
    _partnerWrote[f] = version;
    log.add('旅伴 $f=$value（v$version）');
    if (random.nextBool()) _container.invalidate(tripDaysProvider('t1'));
  }

  Future<void> _press() async {
    if (_keepMine.evaluate().isEmpty) {
      log.add('按完成');
      return _tap(doneButton);
    }
    final keep = random.nextBool();
    log.add(keep ? '保留我的版本（看到 v$_screenVersion）' : '繼續編輯');
    keep ? await _confirm() : await _tap(find.text('繼續編輯'));
  }

  Future<void> _confirm() async {
    fields.forEach(_see);
    await _tap(_keepMine);
  }

  void _see(String f) =>
      _seen[f] = (version: _screenVersion, value: _screen[f]!);

  void _go() {
    _away = !_away;
    log.add(_away ? '離開' : '回來');
    _router.go(_away ? '/trips' : '/trips/t1');
  }

  Future<void> play() async {
    final repo = inlineEditRepo();
    stubTime(
      repo,
      (call) => _send({
        'start': call.namedArguments[#startTime] as String,
        'end': call.namedArguments[#endTime] as String,
      }, call.namedArguments[#expectedVersion] as int),
    );
    stubNote(
      repo,
      (call) => _send({
        'note': call.namedArguments[#note] as String,
      }, call.namedArguments[#expectedVersion] as int?),
    );
    await pumpTimeline(
      tester,
      repo,
      server: () {
        _screenVersion = version;
        _screen = {...cloud};
        for (final MapEntry(key: f, value: input) in _last.entries) {
          if (cloud[f] == input.value) input.saved = true;
        }
        return inlineEditDays(
          version: version,
          noteVersion: version,
          start: cloud['start'],
          end: cloud['end'],
          note: cloud['note'],
        );
      },
    );
    for (var i = 0; i < 26; i++) {
      final asking = _keepMine.evaluate().isNotEmpty;
      switch (random.nextInt(20)) {
        case < 6 when !_away && !asking:
          await _type();
        case >= 6 && < 9 when !asking:
          _go();
        case >= 9 && < 13 when requests.isNotEmpty:
          await _land(
            const ['ok', 'ok', 'ok', '500', 'offline', 'lost'][random.nextInt(
              6,
            )],
          );
        case >= 13 && < 15 when !_away:
          await _press();
        case >= 15 && < 18:
          _partner();
        case 18 when !_away && !asking && _discard.evaluate().isNotEmpty:
          if (tester.widget<TpButton>(_discard).onPressed == null) break;
          await _tap(_discard);
          _last.clear();
          log.add('放棄修改');
        case 19 when !_away && _reload.evaluate().isNotEmpty:
          await _tap(_reload);
      }
      await _settle();
    }
    await _finish();
  }

  /// 之後一切正常，一直按到存好：最後輸入的都要在雲端。
  Future<void> _finish() async {
    log.add('收尾');
    if (_away) _go();
    _container.invalidate(tripDaysProvider('t1'));
    await _settle();
    for (var i = 0; ; i++) {
      if (i == 25) _fail('一直無法存好');
      if (requests.isNotEmpty) {
        await _land('ok');
      } else if (_keepMine.evaluate().isNotEmpty) {
        await _confirm();
      } else if (_reload.evaluate().isNotEmpty) {
        await _tap(_reload);
        if (_reload.evaluate().isNotEmpty) _fail('重新載入新版後仍不能儲存');
      } else if (doneButton.evaluate().isNotEmpty) {
        await _tap(doneButton);
      } else {
        await _settle();
        if (requests.isEmpty && doneButton.evaluate().isEmpty) break;
      }
    }
    for (final MapEntry(key: f, value: input) in _last.entries) {
      if (!input.saved && !input.reverted && cloud[f] != input.value) {
        _fail('最後輸入的 $f=${input.value} 不見了，雲端是 ${cloud[f]}');
      }
    }
  }
}

void main() {
  for (final (what, fields) in [
    ('時間', ['start', 'end']),
    ('備註', ['note']),
  ]) {
    for (final repeats in [false, true]) {
      testWidgets('就地改$what${repeats ? '（常輸入相同的值）' : ''}：固定種子的隨機操作，最後輸入的不會不見，'
          '旅伴的不會沒問就被蓋掉', (tester) async {
        for (final seed in _seeds) {
          try {
            await _Player(tester, seed, fields, repeats: repeats).play();
          } on TestFailure catch (e) {
            fail('種子 $seed：${e.message}');
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 30));
        }
      });
    }
  }
}
