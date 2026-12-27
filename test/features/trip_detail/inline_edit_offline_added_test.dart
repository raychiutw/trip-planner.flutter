import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';

import 'inline_edit_harness.dart';

const _tempId = -8;
const _savedId = 5;

List<TripDay> _days(int id, {required int poiId, required int version}) => [
  TripDay(
    id: 1,
    dayNum: 1,
    version: 1,
    timeline: [
      TimelineEntry(
        id: id,
        sortOrder: 0,
        version: version,
        title: '首里城',
        startTime: '09:00',
        endTime: '10:00',
        master: EntryPoiInfo(poiId: poiId, name: '首里城', version: version),
      ),
    ],
  ),
];

final _offline = _days(_tempId, poiId: _tempId, version: 0);
final _synced = _days(_savedId, poiId: 77, version: 1);

Finder _noteField(int id) => find.byKey(ValueKey('entry-note-field-$id'));

void main() {
  late MockTripRepository repo;
  late List<TripDay> server;

  setUp(() {
    repo = inlineEditRepo();
    server = _offline;
    when(() => repo.currentId(_tempId)).thenReturn(_tempId);
  });

  Future<void> sync(WidgetTester tester) async {
    when(() => repo.currentId(_tempId)).thenReturn(_savedId);
    server = _synced;
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).invalidate(tripDaysProvider('t1'));
    await tester.pumpAndSettle();
  }

  Future<void> writeNote(WidgetTester tester) async {
    await tapAndSettle(tester, find.text('首里城').first);
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('entry-note-$_tempId')),
    );
    await tester.enterText(_noteField(_tempId), '先看正殿');
    await tester.pump();
  }

  testWidgets('寫備註時離線新增剛好同步完：輸入還在，存到伺服器的編號', (tester) async {
    await pumpTimeline(tester, repo, server: () => server);
    await writeNote(tester);
    await sync(tester);

    expect(find.textContaining('已被刪除'), findsNothing);
    expect(find.widgetWithText(TextField, '先看正殿'), findsOneWidget);
    expect(find.byKey(const ValueKey('inline-edit-save-here')), findsNothing);
    await tapAndSettle(tester, doneButton);
    verify(
      () => repo.updateEntryPoi(
        tripId: 't1',
        entryId: _savedId,
        poiId: 77,
        note: '先看正殿',
        expectedVersion: 1,
      ),
    ).called(1);
  });

  testWidgets('改時間時離線新增剛好同步完：輸入還在，存到伺服器的編號', (tester) async {
    await pumpTimeline(tester, repo, server: () => server);
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('entry-time-$_tempId')),
    );
    await pickTime(tester, 'end', 11, 30);
    await sync(tester);

    expect(find.textContaining('已被刪除'), findsNothing);
    await tapAndSettle(tester, doneButton);
    verify(
      () => repo.updateEntry(
        seen: any(named: 'seen'),
        tripId: 't1',
        entryId: _savedId,
        expectedVersion: 1,
        description: any(named: 'description'),
        startTime: '09:00',
        endTime: '11:30',
      ),
    ).called(1);
  });

  testWidgets('離開時沒存到的備註，同步完再回來：交還編輯器', (tester) async {
    stubNote(repo, (_) async => throw Exception('offline'));
    await pumpTimeline(tester, repo, server: () => server);
    await writeNote(tester);
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    router.go('/trips');
    await tester.pumpAndSettle();
    await sync(tester);
    router.go('/trips/t1');
    await tester.pumpAndSettle();

    expect(find.textContaining('已被刪除'), findsNothing);
    expect(find.widgetWithText(TextField, '先看正殿'), findsOneWidget);
    expect(find.byKey(const ValueKey('inline-edit-save-here')), findsNothing);
  });
}
