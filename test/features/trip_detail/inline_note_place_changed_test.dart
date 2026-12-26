import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';

import 'inline_edit_harness.dart';

typedef _Sent = ({int poiId, String note, int? version});

const _message = '這個停留點已換成「玉陵」。你寫給「首里城」的備註還在，沒有存到。';
final _saveHere = find.byKey(const ValueKey('inline-edit-save-here'));

/// 寫備註時停留點被旅伴換成別的地點。
class _Swap {
  _Swap(this.tester);

  final WidgetTester tester;
  final repo = inlineEditRepo();
  final sent = <_Sent>[];
  Future<int?> Function(_Sent sent) answer = (_) async => 9;
  var server = inlineEditDays(
    note: '原本的',
    noteVersion: 1,
    description: null,
    hours: '08:30–18:00',
  );

  Future<void> start([String? typed = '我寫的']) async {
    stubNote(repo, (call) {
      final args = call.namedArguments;
      sent.add((
        poiId: args[#poiId] as int,
        note: args[#note] as String,
        version: args[#expectedVersion] as int?,
      ));
      return answer(sent.last);
    });
    await pumpTimeline(tester, repo, server: () => server);
    await tapAndSettle(tester, find.text('首里城'));
    await tester.tapAt(tester.getRect(noteText).topLeft + const Offset(20, 34));
    await tester.pumpAndSettle();
    if (typed == null) return;
    await tester.enterText(noteField, typed);
    await tester.pump();
  }

  Future<void> load(List<TripDay> days) async {
    server = days;
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).invalidate(tripDaysProvider('t1'));
    await tester.pumpAndSettle();
  }

  Future<void> swap({
    String? note,
    int version = 5,
    String? name = '玉陵',
    int poiId = 109,
  }) => load(
    inlineEditDays(
      version: 4,
      poiId: poiId,
      poiName: name,
      note: note,
      noteVersion: version,
      description: null,
      reservation: null,
    ),
  );

  Future<void> go(String path) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
    await tester.pumpAndSettle();
  }

  String get text => tester.widget<TextField>(noteField).controller!.text;
}

void main() {
  testWidgets('原文留著可繼續改；收鍵盤、按卡片或離開都不會存到新地點，按下按鈕才存', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap();
    expect(s.text, '我寫的');
    expect(find.text(_message), findsOneWidget);
    expect(doneButton, findsNothing);

    await tester.enterText(noteField, '我寫的，再補一句');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('玉陵').first);
    expect(s.text, '我寫的，再補一句');
    for (var i = 0; i < 2; i++) {
      await s.go('/trips');
      await s.go('/trips/t1');
      expect(s.text, '我寫的，再補一句');
      expect(find.text(_message), findsOneWidget);
    }
    expect(s.sent, isEmpty);

    await tapAndSettle(tester, _saveHere);
    expect(s.sent, [(poiId: 109, note: '我寫的，再補一句', version: 5)]);
    expect(noteField, findsNothing);
    expect(find.text('我寫的，再補一句'), findsOneWidget);
  });

  testWidgets('打到和新地點的備註相同又改掉，仍要按下才存', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap(note: '玉陵的');
    await tester.enterText(noteField, '玉陵的');
    await tester.enterText(noteField, '玉陵的加一句');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(s.sent, isEmpty);
    expect(find.text(_message), findsOneWidget);
  });

  testWidgets('新地點原本有備註：先顯示內容問是否取代，取消就不存', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap(note: '參觀約 40 分鐘');
    await tapAndSettle(tester, _saveHere);
    expect(find.text('「玉陵」原本的備註「參觀約 40 分鐘」會被取代。'), findsOneWidget);
    await tapAndSettle(tester, find.text('取消'));
    expect(s.sent, isEmpty);
    expect(s.text, '我寫的');

    await tapAndSettle(tester, _saveHere);
    await tapAndSettle(tester, find.text('存到玉陵').last);
    expect(s.sent, [(poiId: 109, note: '我寫的', version: 5)]);
    expect(noteField, findsNothing);
  });

  testWidgets('問的時候旅伴又改了新地點的備註：以新內容再問一次', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap(note: '第一版');
    await tapAndSettle(tester, _saveHere);
    await s.swap(note: '第二版', version: 6);
    await tapAndSettle(tester, find.text('存到玉陵').last);
    expect(s.sent, isEmpty);
    expect(find.text('「玉陵」原本的備註「第二版」會被取代。'), findsOneWidget);
    await tapAndSettle(tester, find.text('存到玉陵').last);
    expect(s.sent, [(poiId: 109, note: '我寫的', version: 6)]);
  });

  testWidgets('存到新地點時旅伴剛改過：留著輸入，確認後才蓋掉', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap();
    s.answer = (sent) async {
      if (sent.version == 6) return 7;
      s.server = inlineEditDays(
        version: 4,
        poiId: 109,
        poiName: '玉陵',
        note: '旅伴剛寫的',
        noteVersion: 6,
      );
      throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
    };
    await tapAndSettle(tester, _saveHere);
    expect(s.text, '我寫的');
    expect(find.textContaining('協作者也修改了備註'), findsOneWidget);
    await tapAndSettle(tester, doneButton);
    expect(s.sent, hasLength(1));
    await tapAndSettle(tester, find.text('保留我的版本'));
    expect(s.sent.last, (poiId: 109, note: '我寫的', version: 6));
  });

  testWidgets('放棄修改要先確認；取消就留著', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap(note: '玉陵的');
    await tapAndSettle(tester, find.text('放棄修改'));
    expect(find.text('這段備註會消失，無法復原。'), findsOneWidget);
    await tapAndSettle(tester, find.text('取消'));
    expect(s.text, '我寫的');

    await tapAndSettle(tester, find.text('放棄修改'));
    await tapAndSettle(tester, find.text('放棄修改').last);
    expect(noteField, findsNothing);
    expect(find.text('玉陵的'), findsOneWidget);
    expect(s.sent, isEmpty);
  });

  for (final leave in [false, true]) {
    testWidgets('又換回原本的地點：接著原本的編輯，存回原本的地點${leave ? '（中間離開過）' : ''}', (
      tester,
    ) async {
      final s = _Swap(tester);
      await s.start();
      await s.swap();
      if (leave) await s.go('/trips');
      await s.load(inlineEditDays(version: 6, note: '原本的', noteVersion: 1));
      if (leave) await s.go('/trips/t1');
      expect(s.text, '我寫的');
      expect(find.textContaining('已換成'), findsNothing);
      await tapAndSettle(tester, doneButton);
      expect(s.sent, [(poiId: 101, note: '我寫的', version: 1)]);
    });
  }

  testWidgets('連續換兩次地點：仍說明是寫給最初的地點', (tester) async {
    final s = _Swap(tester);
    await s.start();
    await s.swap();
    await s.swap(name: '識名園', poiId: 110);
    expect(find.text('這個停留點已換成「識名園」。你寫給「首里城」的備註還在，沒有存到。'), findsOneWidget);
    expect(find.text('存到識名園'), findsOneWidget);
  });

  testWidgets('換地點前已送出且存成功：關閉編輯器，新地點顯示自己的備註', (tester) async {
    final s = _Swap(tester);
    await s.start();
    final save = Completer<int?>();
    s.answer = (_) => save.future;
    await tester.tap(doneButton);
    await tester.pump();
    s.server = inlineEditDays(
      version: 4,
      poiId: 109,
      poiName: '玉陵',
      note: '玉陵的',
      noteVersion: 5,
    );
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).invalidate(tripDaysProvider('t1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    save.complete(2);
    await tester.pumpAndSettle();
    expect(s.sent, [(poiId: 101, note: '我寫的', version: 1)]);
    expect(noteField, findsNothing);
    expect(find.text('玉陵的'), findsOneWidget);
    expect(find.text('我寫的'), findsNothing);
  });

  for (final saves in [true, false]) {
    testWidgets('自己把備選設為正選：寫到一半的備註${saves ? '存好後才繼續' : '沒存成就不繼續，原文還在'}', (
      tester,
    ) async {
      final s = _Swap(tester);
      final saving = Completer<int?>();
      s.answer = (_) => saving.future;
      await s.start();
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      final setMaster = find.byKey(const ValueKey('alternate-set-master-102'));
      await tester.ensureVisible(setMaster);
      await tester.pumpAndSettle();
      await tester.tap(setMaster);
      await settle();
      expect(s.sent, [(poiId: 101, note: '我寫的', version: 1)]);
      expect(find.text('設為正選？'), findsNothing);

      saves
          ? saving.complete(9)
          : saving.completeError(
              const ApiError(status: 500, code: 'X', message: 'x'),
            );
      await settle();
      expect(find.text('設為正選？'), saves ? findsOneWidget : findsNothing);
      if (!saves) expect(s.text, '我寫的');
    });
  }

  testWidgets('還沒輸入就換了地點：直接顯示新地點的備註，沒有說明', (tester) async {
    final s = _Swap(tester);
    await s.start(null);
    await s.swap(note: '玉陵的');
    expect(s.text, '玉陵的');
    expect(find.textContaining('已換成'), findsNothing);
  });

  testWidgets('查不到名稱時用替代說法', (tester) async {
    final s = _Swap(tester);
    s.server = inlineEditDays(note: '原本的', noteVersion: 1);
    await s.start();
    await s.swap(name: null);
    expect(find.text('這個停留點已換成其他地點。你寫給「首里城」的備註還在，沒有存到。'), findsOneWidget);
    expect(find.text('存到新地點'), findsOneWidget);
  });

  testWidgets('查不到原本的地點名稱時用替代說法', (tester) async {
    final s = _Swap(tester);
    s.server = inlineEditDays(poiName: null, note: '原本的', noteVersion: 1);
    await s.start();
    await s.swap();
    expect(find.text('這個停留點已換成「玉陵」。你原本寫的備註還在，沒有存到。'), findsOneWidget);
  });

  testWidgets('地點名稱很長、字級放大、窄螢幕：不溢位，按鈕都點得到', (tester) async {
    final s = _Swap(tester);
    await s.start();
    tester.view.physicalSize = const Size(320, 1400);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await s.swap(name: '沖繩縣立博物館暨美術館附設戶外展示場與紀念品商店' * 2, note: '很長的備註' * 60);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(_saveHere);
    await tester.pumpAndSettle();
    final button = tester.getRect(_saveHere);
    expect(button.left, greaterThanOrEqualTo(0));
    expect(button.right, lessThanOrEqualTo(320));
    await tapAndSettle(tester, _saveHere);
    expect(tester.takeException(), isNull);
    expect(find.text('取代原本的備註？'), findsOneWidget);
  });
}
