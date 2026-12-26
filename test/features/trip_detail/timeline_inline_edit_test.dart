import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/features/trip_detail/trip_timeline_screen.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/ui/swipe_to_delete.dart';

import '../../helpers/note_link_channels.dart';

import 'inline_edit_harness.dart';

void main() {
  group('直接改時間', () {
    testWidgets('點時間在卡片裡改開始與結束，按完成後時間軸更新，不必先展開', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubTime(repo, (_) async {
        server = inlineEditDays(version: 4, start: '10:15');
        return 4;
      });
      await pumpTimeline(tester, repo, server: () => server);

      await tapAndSettle(tester, timeButton);
      expect(timeEditor, findsOneWidget);
      expect(find.byKey(const ValueKey('entry-alternates-11')), findsNothing);

      await pickTime(tester, 'start', 10, 15);
      verifyNever(
        () => repo.updateEntry(
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          expectedVersion: any(named: 'expectedVersion'),
          description: any(named: 'description'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
        ),
      );
      await tapAndSettle(tester, doneButton);

      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 3,
          description: '走石板路',
          startTime: '10:15',
          endTime: '13:00',
        ),
      ).called(1);
      expect(timeEditor, findsNothing);
      expect(find.text('10:15 - 13:00'), findsOneWidget);
    });

    testWidgets('可以清除時間；沒有時間的停留點顯示「設定時間」', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(
        tester,
        repo,
        server: () => inlineEditDays(version: 4, end: null),
      );
      expect(find.text('設定時間'), findsOneWidget);

      await tapAndSettle(tester, timeButton);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('entry-time-start-clear')),
      );
      await tapAndSettle(tester, timeButton);

      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 4,
          description: '走石板路',
          startTime: null,
          endTime: null,
        ),
      ).called(1);
      expect(timeEditor, findsNothing, reason: '再點一次時間等同完成');
    });

    testWidgets('沒改就按完成不送出；結束早於開始時不能完成', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await tapAndSettle(tester, doneButton);
      expect(timeEditor, findsNothing);

      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 14, 0);
      expect(find.text('結束時間需晚於開始時間'), findsOneWidget);
      await tapAndSettle(tester, doneButton);
      expect(timeEditor, findsOneWidget);
      verifyNever(
        () => repo.updateEntry(
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          expectedVersion: any(named: 'expectedVersion'),
          description: any(named: 'description'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
        ),
      );
    });

    testWidgets('失敗時保留輸入並可重試，也可以放棄', (tester) async {
      final repo = inlineEditRepo();
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 500, code: 'X', message: 'x'),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);

      expect(find.text('時間沒有存到，輸入的內容還在。可以再試一次。'), findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);

      stubTime(repo, (_) async => null);
      await tapAndSettle(tester, doneButton);
      expect(timeEditor, findsNothing);
      expect(find.text('時間沒有存到，輸入的內容還在。可以再試一次。'), findsNothing);
    });

    testWidgets('失敗後放棄修改：回到原本的時間，不再送出', (tester) async {
      final repo = inlineEditRepo();
      var calls = 0;
      stubTime(repo, (_) async {
        calls++;
        throw const ApiError(status: 500, code: 'X', message: 'x');
      });
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('inline-edit-discard')),
      );

      expect(timeEditor, findsNothing);
      expect(find.text('11:30 - 13:00'), findsOneWidget);
      expect(calls, 1);
    });

    testWidgets('連改兩次時間：第二次帶伺服器回來的新版本，不等車程重算', (tester) async {
      final repo = inlineEditRepo();
      final recompute = Completer<RecomputeTravelStats>();
      when(
        () => repo.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: any(named: 'day'),
        ),
      ).thenAnswer((_) => recompute.future);
      final versions = <int>[];
      var current = 3;
      var start = '11:30';
      stubTime(repo, (call) async {
        final expected = call.namedArguments[#expectedVersion] as int;
        versions.add(expected);
        if (expected != current) {
          throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
        }
        start = call.namedArguments[#startTime] as String;
        return ++current;
      });
      var reads = 0;
      final slow = Completer<List<TripDay>>();
      await pumpTimeline(
        tester,
        repo,
        server: () => inlineEditDays(version: current, start: start),
        read: (server) => reads++ == 0 ? Future(server) : slow.future,
      );
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 45);
      await tapAndSettle(tester, doneButton);

      expect(versions, [3, 4]);
      expect(find.textContaining('協作者'), findsNothing);
      expect(find.text('10:45 - 13:00'), findsOneWidget);

      slow.complete(inlineEditDays(version: 4, start: '10:15'));
      await tester.pumpAndSettle();
      expect(find.text('10:45 - 13:00'), findsOneWidget, reason: '晚到的舊資料不蓋掉');
      recompute.complete(const RecomputeTravelStats());
      await tester.pumpAndSettle();
    });

    testWidgets('存好之後協作者又改了：第二次仍被擋下，載入對方的版本', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubTime(repo, (call) async {
        if (call.namedArguments[#expectedVersion] != 3) {
          server = inlineEditDays(version: 9, start: '09:00');
          throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
        }
        server = inlineEditDays(version: 4, start: '10:15');
        return 4;
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 45);
      await tapAndSettle(tester, doneButton);

      expect(find.textContaining('協作者也修改了開始時間'), findsOneWidget);
      expect(find.text('10:45'), findsOneWidget);
    });

    testWidgets('改時間只重算當天的車程', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      verify(() => repo.recomputeTravel(tripId: 't1', day: '1')).called(1);
      verifyNever(() => repo.recomputeTravel(tripId: 't1', day: 'all'));
    });

    testWidgets('協作者改了別的欄位：載入新版後保留修改，再按一次就存成新版', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubTime(repo, (_) async {
        server = inlineEditDays(version: 9, end: '15:00');
        throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);

      expect(timeEditor, findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);
      expect(find.text('15:00'), findsOneWidget, reason: '沒改的欄位帶入對方的值');

      stubTime(repo, (_) async => null);
      await tapAndSettle(tester, doneButton);
      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 9,
          description: '走石板路',
          startTime: '10:15',
          endTime: '15:00',
        ),
      ).called(1);
    });

    testWidgets('協作者改了同一個時間：先問是否保留我的版本', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubTime(repo, (_) async {
        server = inlineEditDays(version: 9, start: '09:00');
        throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      expect(find.textContaining('協作者也修改了開始時間'), findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);

      stubTime(repo, (_) async => null);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, find.text('保留我的版本'));
      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 9,
          description: '走石板路',
          startTime: '10:15',
          endTime: '13:00',
        ),
      ).called(1);
    });

    testWidgets('編輯中的停留點被協作者刪除：收掉編輯器並說明', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      server = const [TripDay(id: 1, dayNum: 1, version: 2)];
      ProviderScope.containerOf(
        tester.element(find.byType(TripTimelineScreen)),
      ).invalidate(tripDaysProvider('t1'));
      await tester.pumpAndSettle();
      expect(find.text('此停留點已被刪除，你的修改無法儲存'), findsOneWidget);
      expect(timeEditor, findsNothing);
    });

    testWidgets('時間按鈕至少 44pt；長按時間開選單，不進編輯', (tester) async {
      await pumpTimeline(tester, inlineEditRepo(), server: inlineEditDays);
      final size = tester.getSize(timeButton);
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));

      await tester.longPress(timeButton);
      await tester.pumpAndSettle();
      expect(find.text('刪除停留點'), findsOneWidget);
      expect(timeEditor, findsNothing);
    });

    testWidgets('改到一半按返回：先存再離開；存不了時先確認', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 500, code: 'X', message: 'x'),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('捨棄未儲存的變更？'), findsOneWidget);
      await tapAndSettle(tester, find.text('取消'));
      expect(timeEditor, findsOneWidget);

      stubTime(repo, (_) async => null);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey('trip-timeline-back')),
      );
      expect(find.text('trips-page'), findsOneWidget);
      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 3,
          description: '走石板路',
          startTime: '10:15',
          endTime: '13:00',
        ),
      ).called(2);
    });
  });

  group('直接改備註', () {
    testWidgets('展開後點備註直接編輯，完成後更新正選景點的備註', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubNote(repo, (_) async {
        server = inlineEditDays(note: '改走小路');
        return null;
      });
      await pumpTimeline(tester, repo, server: () => server);
      expect(noteText, findsNothing, reason: '收合時不顯示備註');
      await tapAndSettle(tester, find.text('首里城'));

      final box = tester.getRect(noteText);
      await tester.tapAt(box.topLeft + const Offset(20, 34));
      await tester.pumpAndSettle();
      expect(noteField, findsOneWidget);
      await tester.enterText(noteField, '改走小路');
      await tapAndSettle(tester, doneButton);

      verify(
        () => repo.updateEntryPoi(
          tripId: 't1',
          entryId: 11,
          poiId: 101,
          note: '改走小路',
        ),
      ).called(1);
      expect(noteField, findsNothing);
      expect(find.text('改走小路'), findsOneWidget);
    });

    testWidgets('點備註裡的網址開連結，不進編輯；沒有備註時顯示「加上備註」', (tester) async {
      final calls = mockUrlLauncher(tester);
      await pumpTimeline(tester, inlineEditRepo(), server: inlineEditDays);
      await tapAndSettle(tester, find.text('首里城'));
      final semantics = tester.ensureSemantics();
      await tester.pump();
      tester.semantics.tap(
        find.semantics.byPredicate(
          (node) => node.label == 'https://shuri.example/t',
        ),
      );
      await tester.pumpAndSettle();
      semantics.dispose();
      expect(calls.single['url'], 'https://shuri.example/t');
      expect(noteField, findsNothing);

      await tapAndSettle(tester, find.text('波上宮'));
      await tapAndSettle(tester, find.text('加上備註'));
      expect(find.byKey(const ValueKey('entry-note-field-12')), findsOneWidget);
    });

    testWidgets('清空備註會送出空白；離線時保留輸入並說明原因', (tester) async {
      final repo = inlineEditRepo();
      stubNote(
        repo,
        (_) async => throw DioException.connectionError(
          requestOptions: RequestOptions(path: '/'),
          reason: 'offline',
        ),
      );
      var server = inlineEditDays();
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, find.text('首里城'));
      final box = tester.getRect(noteText);
      await tester.tapAt(box.topLeft + const Offset(20, 34));
      await tester.pumpAndSettle();
      await tester.enterText(noteField, '');
      await tapAndSettle(tester, doneButton);

      expect(find.textContaining('無法連線'), findsOneWidget);
      expect(noteField, findsOneWidget);
      stubNote(repo, (_) async {
        server = inlineEditDays(note: '');
        return null;
      });
      await tapAndSettle(tester, doneButton);
      verify(
        () => repo.updateEntryPoi(
          tripId: 't1',
          entryId: 11,
          poiId: 101,
          note: '',
        ),
      ).called(greaterThanOrEqualTo(2));
      expect(find.text('加上備註'), findsOneWidget);
    });

    testWidgets('改到一半打開時間編輯會先存備註，同時只有一個編輯器', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, find.text('首里城'));
      final box = tester.getRect(noteText);
      await tester.tapAt(box.topLeft + const Offset(20, 34));
      await tester.pumpAndSettle();
      await tester.enterText(noteField, '新的');
      await tapAndSettle(tester, timeButton);
      expect(noteField, findsNothing);
      expect(timeEditor, findsOneWidget);
      verify(
        () => repo.updateEntryPoi(
          tripId: 't1',
          entryId: 11,
          poiId: 101,
          note: '新的',
        ),
      ).called(1);
    });

    testWidgets('協作者改了同一則備註：保留輸入，確認後才覆蓋', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, find.text('首里城'));
      final box = tester.getRect(noteText);
      await tester.tapAt(box.topLeft + const Offset(20, 34));
      await tester.pumpAndSettle();
      await tester.enterText(noteField, '我的');
      server = inlineEditDays(version: 4, note: '對方的');
      ProviderScope.containerOf(
        tester.element(find.byType(TripTimelineScreen)),
      ).invalidate(tripDaysProvider('t1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('協作者也修改了備註'), findsOneWidget);
      expect(find.text('我的'), findsOneWidget);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, find.text('保留我的版本'));
      verify(
        () => repo.updateEntryPoi(
          tripId: 't1',
          entryId: 11,
          poiId: 101,
          note: '我的',
        ),
      ).called(1);
    });
  });

  testWidgets('備註：按完成後繼續打字，前一段存好後接著存後面的，失敗時輸入還在', (tester) async {
    final repo = inlineEditRepo();
    final saves = <Completer<int?>>[];
    final sent = <String?>[];
    var server = inlineEditDays();
    stubNote(repo, (call) {
      sent.add(call.namedArguments[#note] as String?);
      saves.add(Completer<int?>());
      return saves.last.future;
    });
    await pumpTimeline(tester, repo, server: () => server);
    await tapAndSettle(tester, find.text('首里城'));
    await tester.tapAt(tester.getRect(noteText).topLeft + const Offset(20, 34));
    await tester.pumpAndSettle();
    await tester.enterText(noteField, '前段');
    await tester.tap(doneButton);
    await tester.pump();
    await tester.enterText(noteField, '前段加後段');
    server = inlineEditDays(note: '前段');
    saves[0].complete();
    await tester.pump();
    await tester.pump();
    expect(sent, ['前段', '前段加後段']);
    expect(find.textContaining('協作者'), findsNothing);
    saves[1].completeError(
      const ApiError(status: 500, code: 'X', message: 'x'),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '前段加後段'), findsOneWidget);
    expect(find.text('備註沒有存到，輸入的內容還在。可以再試一次。'), findsOneWidget);

    await tester.tap(doneButton);
    await tester.pump();
    saves[2].complete();
    await tester.pumpAndSettle();
    expect(noteField, findsNothing);
    expect(sent.last, '前段加後段');
  });

  group('離開畫面後才知道沒存到', () {
    Future<void> leave(WidgetTester tester) async {
      GoRouter.of(tester.element(find.byType(TripTimelineScreen))).go('/trips');
      await tester.pumpAndSettle();
      expect(find.text('trips-page'), findsOneWidget);
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.text('回去處理'));
      await tester.pumpAndSettle();
      expect(find.byType(TripTimelineScreen), findsOneWidget);
    }

    testWidgets('時間沒存到：說明原因，回去時輸入還在並可再存', (tester) async {
      final repo = inlineEditRepo();
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 500, code: 'X', message: 'x'),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await leave(tester);
      expect(find.text('「首里城」的時間沒有存到，輸入的內容還在。可以再試一次。'), findsOneWidget);

      await back(tester);
      expect(timeEditor, findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);

      stubTime(repo, (_) async => 4);
      await tapAndSettle(tester, doneButton);
      expect(timeEditor, findsNothing);
      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 3,
          description: '走石板路',
          startTime: '10:15',
          endTime: '13:00',
        ),
      ).called(2);
    });

    testWidgets('按完成後還在儲存就離開，失敗一樣會說明並留住輸入', (tester) async {
      final repo = inlineEditRepo();
      final save = Completer<int?>();
      stubTime(repo, (_) => save.future);
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tester.tap(doneButton);
      await tester.pump();
      GoRouter.of(tester.element(find.byType(TripTimelineScreen))).go('/trips');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      save.completeError(const ApiError(status: 500, code: 'X', message: 'x'));
      await tester.pumpAndSettle();
      expect(find.textContaining('「首里城」的時間沒有存到，輸入的內容還在。'), findsOneWidget);
      await back(tester);
      expect(find.text('10:15'), findsOneWidget);
    });

    testWidgets('備註離線時不排隊：離開後說明，回去時文字還在', (tester) async {
      final repo = inlineEditRepo();
      stubNote(
        repo,
        (_) async => throw DioException.connectionError(
          requestOptions: RequestOptions(path: '/'),
          reason: 'offline',
        ),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, find.text('首里城'));
      await tester.tapAt(
        tester.getRect(noteText).topLeft + const Offset(20, 34),
      );
      await tester.pumpAndSettle();
      await tester.enterText(noteField, '離線寫的');
      await leave(tester);
      expect(
        find.text('「首里城」的備註沒有存到，輸入的內容還在。目前無法連線，請檢查網路後再試。'),
        findsOneWidget,
      );

      await back(tester);
      expect(find.widgetWithText(TextField, '離線寫的'), findsOneWidget);
    });

    testWidgets('協作者改了同一個時間：不覆蓋對方，回去時先問', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubTime(repo, (_) async {
        server = inlineEditDays(version: 9, start: '09:00');
        throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await leave(tester);
      expect(find.textContaining('協作者更新了此停留點'), findsOneWidget);

      await back(tester);
      expect(find.textContaining('協作者也修改了開始時間'), findsOneWidget);
      expect(find.text('10:15'), findsOneWidget);
      stubTime(repo, (_) async => 10);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, find.text('保留我的版本'));
      verify(
        () => repo.updateEntry(
          seen: any(named: 'seen', that: isNotNull),
          tripId: 't1',
          entryId: 11,
          expectedVersion: 9,
          description: '走石板路',
          startTime: '10:15',
          endTime: '13:00',
        ),
      ).called(1);
    });

    testWidgets('填到一半的無效時間也留著，不送出', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 15, 0);
      await leave(tester);
      expect(find.text('「首里城」的時間沒有存到，輸入的內容還在。結束時間需晚於開始時間'), findsOneWidget);
      await back(tester);
      expect(find.text('15:00'), findsOneWidget);
      verifyNever(
        () => repo.updateEntry(
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          expectedVersion: any(named: 'expectedVersion'),
          description: any(named: 'description'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
        ),
      );
    });

    testWidgets('存檔失敗後又改成無效時間：說明現在的原因，不說可以再試', (tester) async {
      final repo = inlineEditRepo();
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 500, code: 'X', message: 'x'),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tapAndSettle(tester, doneButton);
      await pickTime(tester, 'start', 15, 0);
      await leave(tester);
      expect(find.text('「首里城」的時間沒有存到，輸入的內容還在。結束時間需晚於開始時間'), findsOneWidget);
    });

    testWidgets('沒有編輯權限：只說明，不說內容還在', (tester) async {
      final repo = inlineEditRepo();
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 403, code: 'X', message: 'x'),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await leave(tester);
      expect(find.text('「首里城」的時間沒有存到。你沒有編輯這趟行程的權限。'), findsOneWidget);
      expect(find.text('回去處理'), findsNothing);
    });

    testWidgets('停留點已被刪除：只說明，不留下回不去的按鈕', (tester) async {
      final repo = inlineEditRepo();
      stubTime(
        repo,
        (_) async => throw const ApiError(status: 404, code: 'X', message: 'x'),
      );
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await leave(tester);
      expect(find.text('「首里城」的時間沒有存到。此停留點已被刪除'), findsOneWidget);
      expect(find.text('回去處理'), findsNothing);
    });

    const failed = ApiError(status: 500, code: 'X', message: 'x');

    Future<void> openNote(WidgetTester tester) async {
      if (noteText.evaluate().isEmpty) {
        await tapAndSettle(tester, find.text('首里城'));
      }
      await tester.tapAt(
        tester.getRect(noteText).topLeft + const Offset(20, 34),
      );
      await tester.pumpAndSettle();
    }

    for (final note in [false, true]) {
      final what = note ? '備註' : '時間';
      final shown = [note ? '先寫的' : '11:45', note ? '後寫的' : '12:30'];

      /// 連續兩次改完就離開，儲存都還沒回來。
      Future<List<Completer<int?>>> twice(WidgetTester tester) async {
        final repo = inlineEditRepo();
        final saves = <Completer<int?>>[];
        Future<int?> save() {
          saves.add(Completer<int?>());
          return saves.last.future;
        }

        stubTime(repo, (_) => save());
        stubNote(repo, (_) => save());
        await pumpTimeline(tester, repo, server: inlineEditDays);
        for (final (hour, minute, text) in [
          (11, 45, shown[0]),
          (12, 30, shown[1]),
        ]) {
          if (note) {
            await openNote(tester);
            await tester.enterText(noteField, text);
          } else {
            await tapAndSettle(tester, timeButton);
            await pickTime(tester, 'start', hour, minute);
          }
          await leave(tester);
          if (saves.length == 1) {
            GoRouter.of(
              tester.element(find.text('trips-page')),
            ).go('/trips/t1');
            await tester.pumpAndSettle();
          }
        }
        expect(saves, hasLength(2));
        return saves;
      }

      Finder input(String text) =>
          note ? find.widgetWithText(TextField, text) : find.text(text);

      testWidgets('$what：先改的失敗並還原後，後改的也失敗，重試成功仍看得到後改的', (tester) async {
        final saves = await twice(tester);
        saves[0].completeError(failed);
        await tester.pumpAndSettle();
        await back(tester);
        expect(input(shown[0]), findsOneWidget);
        saves[1].completeError(failed);
        await tester.pumpAndSettle();

        await tester.tap(doneButton);
        await tester.pump();
        saves[2].complete();
        await tester.pumpAndSettle();
        expect(input(shown[1]), findsOneWidget);
        expect(doneButton, findsOneWidget);
      });

      testWidgets('$what：後改的先失敗、先改的才失敗，回去時是後改的', (tester) async {
        final saves = await twice(tester);
        saves[1].completeError(failed);
        await tester.pumpAndSettle();
        saves[0].completeError(failed);
        await tester.pumpAndSettle();
        await back(tester);
        expect(input(shown[1]), findsOneWidget);
      });

      testWidgets('$what：還原先改的又離開而再失敗，不蓋掉後改的', (tester) async {
        final saves = await twice(tester);
        saves[0].completeError(failed);
        await tester.pumpAndSettle();
        await back(tester);
        saves[1].completeError(failed);
        await tester.pumpAndSettle();
        await leave(tester);
        saves[2].completeError(failed);
        await tester.pumpAndSettle();
        await back(tester);
        expect(input(shown[1]), findsOneWidget);
      });
    }

    testWidgets('備註收到 404：查不到停留點還在不在時，輸入的內容留著', (tester) async {
      final repo = inlineEditRepo();
      stubNote(
        repo,
        (_) async => throw const ApiError(
          status: 404,
          code: 'DATA_NOT_FOUND',
          message: 'x',
        ),
      );
      var online = true;
      await pumpTimeline(
        tester,
        repo,
        server: () => online ? inlineEditDays() : throw StateError('offline'),
      );
      await openNote(tester);
      await tester.enterText(noteField, '寫好的');
      online = false;
      await leave(tester);
      expect(find.textContaining('輸入的內容還在'), findsOneWidget);
      expect(find.textContaining('已被刪除'), findsNothing);
      online = true;
      await back(tester);
      ProviderScope.containerOf(
        tester.element(find.byType(TripTimelineScreen)),
      ).invalidate(tripDaysProvider('t1'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '寫好的'), findsOneWidget);
    });

    testWidgets('備註收到 404 是因為換了地點：文字還在，確認後才存到新地點', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      stubNote(repo, (_) async {
        server = inlineEditDays(
          version: 4,
          poiId: 109,
          poiName: '玉陵',
          note: null,
        );
        throw const ApiError(status: 404, code: 'DATA_NOT_FOUND', message: 'x');
      });
      await pumpTimeline(tester, repo, server: () => server);
      await openNote(tester);
      await tester.enterText(noteField, '寫好的');
      await leave(tester);
      await back(tester);
      expect(find.widgetWithText(TextField, '寫好的'), findsOneWidget);
      expect(find.text('這個停留點已換成「玉陵」。你寫給「首里城」的備註還在，沒有存到。'), findsOneWidget);

      stubNote(repo, (_) async => null);
      await tapAndSettle(tester, find.text('存到玉陵'));
      verify(
        () => repo.updateEntryPoi(
          tripId: 't1',
          entryId: 11,
          poiId: 109,
          note: '寫好的',
        ),
      ).called(1);
    });

    testWidgets('備註：按完成後繼續打字就離開，前一段存好後接著存後面的', (tester) async {
      final repo = inlineEditRepo();
      final saves = <Completer<int?>>[];
      stubNote(repo, (_) {
        saves.add(Completer<int?>());
        return saves.last.future;
      });
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await openNote(tester);
      await tester.enterText(noteField, '前段');
      await tester.tap(doneButton);
      await tester.pump();
      await tester.enterText(noteField, '前段加後段');
      GoRouter.of(tester.element(find.byType(TripTimelineScreen))).go('/trips');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      saves[0].complete();
      await tester.pumpAndSettle();
      expect(saves, hasLength(2));
      saves[1].completeError(failed);
      await tester.pumpAndSettle();
      expect(find.textContaining('輸入的內容還在'), findsOneWidget);
      await back(tester);
      expect(find.widgetWithText(TextField, '前段加後段'), findsOneWidget);
    });

    const stale = ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
    final reload = find.byKey(const ValueKey('inline-edit-reload'));

    Future<void> refresh(WidgetTester tester) async {
      ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      ).invalidate(tripDaysProvider('t1'));
      await tester.pumpAndSettle();
    }

    Future<void> go(WidgetTester tester, String path) async {
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
      await tester.pumpAndSettle();
    }

    for (final note in [false, true]) {
      final what = note ? '備註' : '時間';

      testWidgets('$what：編輯中協作者改了同一欄，離開再回來仍有說明，按完成先問', (tester) async {
        final repo = inlineEditRepo();
        var server = inlineEditDays(noteVersion: 1);
        var sent = 0;
        stubTime(repo, (_) async {
          sent++;
          return 9;
        });
        stubNote(repo, (_) async {
          sent++;
          return 9;
        });
        await pumpTimeline(tester, repo, server: () => server);
        if (note) {
          await openNote(tester);
          await tester.enterText(noteField, '我寫的');
        } else {
          await tapAndSettle(tester, timeButton);
          await pickTime(tester, 'start', 10, 15);
        }
        server = note
            ? inlineEditDays(noteVersion: 2, note: '旅伴寫的')
            : inlineEditDays(version: 4, start: '09:00');
        await refresh(tester);
        expect(find.textContaining('協作者也修改了'), findsOneWidget);

        for (var i = 0; i < 2; i++) {
          await go(tester, '/trips');
          await go(tester, '/trips/t1');
          expect(find.textContaining('協作者也修改了'), findsOneWidget);
        }
        await tapAndSettle(tester, doneButton);
        expect(find.text('保留我的版本'), findsOneWidget);
        expect(sent, 0);
        await tapAndSettle(tester, find.text('保留我的版本'));
        expect(sent, 1);
      });
    }

    testWidgets('備註：後來已改回雲端的內容，更早沒存成的輸入不再撿回來', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays(note: '旅伴一', noteVersion: 1);
      final save = Completer<int?>();
      final sent = <String>[];
      stubNote(repo, (call) {
        sent.add(call.namedArguments[#note] as String);
        return sent.length == 1 ? save.future : Future.value(9);
      });
      Future<void> edit(List<String> notes) async {
        await tester.tapAt(
          tester.getRect(noteText).topLeft + const Offset(20, 34),
        );
        await tester.pumpAndSettle();
        for (final note in notes) {
          await tester.enterText(noteField, note);
          await tester.pump();
        }
      }

      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, find.text('首里城'));
      await edit(['我先寫的']);
      await go(tester, '/trips');
      server = inlineEditDays(note: '旅伴二', noteVersion: 2);
      await go(tester, '/trips/t1');
      await refresh(tester);
      if (noteText.evaluate().isEmpty) {
        await tapAndSettle(tester, find.text('首里城'));
      }
      await edit(['想改', '旅伴二']);
      await go(tester, '/trips');
      server = inlineEditDays(note: '旅伴一', noteVersion: 3);
      save.completeError(stale);
      await tester.pumpAndSettle();
      await go(tester, '/trips/t1');
      await go(tester, '/trips');
      expect(sent, ['我先寫的']);
    });

    testWidgets('備註：最後輸入的和旅伴剛存的相同，更早沒存成的輸入不再撿回來', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays(note: '旅伴一', noteVersion: 1);
      final save = Completer<int?>();
      final sent = <String>[];
      stubNote(repo, (call) {
        sent.add(call.namedArguments[#note] as String);
        return sent.length == 1 ? save.future : Future.value(9);
      });
      Future<void> edit(String note) async {
        await tapAndSettle(tester, find.text('首里城'));
        await tester.tapAt(
          tester.getRect(noteText).topLeft + const Offset(20, 34),
        );
        await tester.pumpAndSettle();
        await tester.enterText(noteField, note);
        await tester.pump();
      }

      await pumpTimeline(tester, repo, server: () => server);
      await edit('我先寫的');
      await go(tester, '/trips');
      server = inlineEditDays(note: '旅伴二', noteVersion: 2);
      await refresh(tester);
      await go(tester, '/trips/t1');
      await edit('旅伴一');
      server = inlineEditDays(note: '旅伴一', noteVersion: 3);
      await refresh(tester);
      save.completeError(failed);
      await tester.pumpAndSettle();
      await go(tester, '/trips');
      await go(tester, '/trips/t1');
      await go(tester, '/trips');
      expect(sent, ['我先寫的']);
    });

    for (final (name, order) in [
      ('先改的先失敗', [0, 1]),
      ('後改的先失敗', [1, 0]),
    ]) {
      testWidgets('時間：開始與結束分兩次改都沒存成，兩個都留著（$name）', (tester) async {
        final repo = inlineEditRepo();
        final saves = <Completer<int?>>[];
        stubTime(repo, (_) {
          saves.add(Completer<int?>());
          return saves.last.future;
        });
        await pumpTimeline(tester, repo, server: inlineEditDays);
        await tapAndSettle(tester, timeButton);
        await pickTime(tester, 'start', 10, 15);
        await go(tester, '/trips');
        await go(tester, '/trips/t1');
        await tapAndSettle(tester, timeButton);
        await pickTime(tester, 'end', 15, 0);
        await go(tester, '/trips');
        for (final i in order) {
          saves[i].completeError(failed);
          await tester.pumpAndSettle();
        }
        await go(tester, '/trips/t1');
        expect(find.text('10:15'), findsOneWidget);
        expect(find.text('15:00'), findsOneWidget);
      });
    }

    testWidgets('儲存中協作者的新版先到，離開後才收到 409：回來仍可以儲存', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      final save = Completer<int?>();
      final sent = <int?>[];
      stubTime(repo, (call) {
        sent.add(call.namedArguments[#expectedVersion] as int?);
        return sent.length == 1 ? save.future : Future.value(5);
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await tester.tap(doneButton);
      await tester.pump();
      server = inlineEditDays(version: 4, start: '09:00');
      ProviderScope.containerOf(
        tester.element(find.byType(TripTimelineScreen)),
      ).invalidate(tripDaysProvider('t1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      GoRouter.of(tester.element(find.byType(TripTimelineScreen))).go('/trips');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      save.completeError(stale);
      await tester.pumpAndSettle();

      await go(tester, '/trips/t1');
      expect(reload, findsNothing);
      expect(find.textContaining('協作者也修改了開始時間'), findsOneWidget);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, find.text('保留我的版本'));
      expect(sent, [3, 4]);
    });

    testWidgets('備註：帶看過的版本送出，協作者改過先問，確認後帶新版本', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays(noteVersion: 1);
      final sent = <int?>[];
      stubNote(repo, (call) async {
        sent.add(call.namedArguments[#expectedVersion] as int?);
        if (sent.length > 1) return 3;
        server = inlineEditDays(noteVersion: 2, note: '旅伴寫的');
        throw stale;
      });
      await pumpTimeline(tester, repo, server: () => server);
      await openNote(tester);
      await tester.enterText(noteField, '我寫的');
      await tapAndSettle(tester, doneButton);

      expect(sent, [1]);
      expect(find.textContaining('協作者也修改了備註'), findsOneWidget);
      expect(find.widgetWithText(TextField, '我寫的'), findsOneWidget);
      await tapAndSettle(tester, doneButton);
      await tapAndSettle(tester, find.text('保留我的版本'));
      expect(sent, [1, 2]);
      expect(noteField, findsNothing);
    });

    testWidgets('備註：連存兩次，第二次帶上次存好的版本', (tester) async {
      final repo = inlineEditRepo();
      final sent = <int?>[];
      stubNote(repo, (call) async {
        sent.add(call.namedArguments[#expectedVersion] as int?);
        return 1 + sent.length;
      });
      await pumpTimeline(
        tester,
        repo,
        server: () => inlineEditDays(noteVersion: 1),
      );
      for (final text in ['第一次', '第二次']) {
        await openNote(tester);
        await tester.enterText(noteField, text);
        await tapAndSettle(tester, doneButton);
      }
      expect(sent, [1, 2]);
    });

    testWidgets('時間：先改的重試存好後，後改的不會說是協作者改的', (tester) async {
      final repo = inlineEditRepo();
      var server = inlineEditDays();
      final saves = <Completer<int?>>[];
      stubTime(repo, (_) {
        saves.add(Completer<int?>());
        return saves.last.future;
      });
      await pumpTimeline(tester, repo, server: () => server);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 11, 45);
      await go(tester, '/trips');
      await go(tester, '/trips/t1');
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 12, 30);
      server = inlineEditDays(version: 4, start: '11:45');
      saves[0].complete(4);
      await tester.pumpAndSettle();
      expect(find.text('12:30'), findsOneWidget);
      expect(find.textContaining('協作者'), findsNothing);
      await go(tester, '/trips');
      saves[1].completeError(failed);
      await tester.pumpAndSettle();
      await go(tester, '/trips/t1');
      expect(find.text('12:30'), findsOneWidget);
      expect(find.textContaining('協作者'), findsNothing);
    });

    testWidgets('有存到就不出現任何錯誤', (tester) async {
      final repo = inlineEditRepo();
      await pumpTimeline(tester, repo, server: inlineEditDays);
      await tapAndSettle(tester, timeButton);
      await pickTime(tester, 'start', 10, 15);
      await leave(tester);
      expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
    });
  });

  testWidgets('選單的編輯備註：展開卡片並直接開始輸入', (tester) async {
    final repo = inlineEditRepo();
    await pumpTimeline(tester, repo, server: inlineEditDays);
    await tapAndSettle(tester, find.byKey(const ValueKey('entry-more-11')));
    await tester.tap(find.byKey(const ValueKey('entry-edit-note-11')));
    await tester.pumpAndSettle();

    expect(noteField, findsOneWidget);
    expect(
      tester
          .state<EditableTextState>(
            find.descendant(of: noteField, matching: find.byType(EditableText)),
          )
          .widget
          .focusNode
          .hasFocus,
      isTrue,
    );

    // 編輯中再選一次：先存好，再重新開始，不會把卡片收合。
    await tester.enterText(noteField, '改走小路');
    await tapAndSettle(tester, find.byKey(const ValueKey('entry-more-11')));
    await tester.tap(find.byKey(const ValueKey('entry-edit-note-11')));
    await tester.pumpAndSettle();
    expect(noteField, findsOneWidget);
    verify(
      () => repo.updateEntryPoi(
        tripId: 't1',
        entryId: 11,
        poiId: 101,
        note: '改走小路',
      ),
    ).called(1);
  });

  testWidgets('檢視成員只能看：時間與備註不可點，沒有新增、設為正選、左滑刪除與交通編輯', (tester) async {
    await pumpTimeline(
      tester,
      inlineEditRepo(),
      server: inlineEditDays,
      role: 'viewer',
    );
    await tapAndSettle(tester, timeButton);
    expect(timeEditor, findsNothing);
    expect(noteText, findsOneWidget, reason: '點時間等同點卡片');
    await tapAndSettle(tester, noteText);
    expect(noteField, findsNothing);
    expect(find.text('線上預約'), findsOneWidget);
    expect(find.text('玉陵'), findsOneWidget);
    expect(find.text('設為正選'), findsNothing);
    expect(find.text('設定時間'), findsNothing);
    expect(find.byKey(const ValueKey('entry-edit-11')), findsNothing);
    expect(find.byKey(const ValueKey('add-entry-1')), findsNothing);
    expect(find.byKey(const ValueKey('travel-create-11-12')), findsNothing);
    expect(find.byType(SwipeToDelete), findsNothing);
    await tapAndSettle(tester, find.text('波上宮'));
    expect(find.text('加上備註'), findsNothing);
    expect(find.text('換景點'), findsNothing);
    await tapAndSettle(tester, find.byKey(const ValueKey('trip-actions-menu')));
    expect(find.text('調整順序'), findsNothing);
    expect(find.text('行程筆記'), findsOneWidget);
  });
}
