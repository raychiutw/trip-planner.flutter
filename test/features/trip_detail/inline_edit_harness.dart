/// 就地編輯測試共用的行程、假 API 與操作。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/app/root_tabs.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/features/trip_detail/trip_timeline_screen.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../helpers/fake_oauth.dart';
import '../../helpers/root_tab_probe_router.dart';

class MockTripRepository extends Mock implements TripRepository {}

List<TripDay> inlineEditDays({
  int version = 3,
  String? start = '11:30',
  String? end = '13:00',
  String? note = '先看正殿，票在 https://shuri.example/t 買',
  int poiId = 101,
  String? poiName = '首里城',
  int? noteVersion,
  String? description = '走石板路',
  String? hours,
  String? reservation = '線上預約',
}) => [
  TripDay(
    id: 1,
    dayNum: 1,
    version: 1,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        version: version,
        title: '首里城',
        description: description,
        startTime: start,
        endTime: end,
        travel: const Travel(type: 'car', min: 15),
        master: EntryPoiInfo(
          poiId: poiId,
          name: poiName,
          type: 'attraction',
          note: note,
          hours: hours,
          reservation: reservation,
          version: noteVersion,
        ),
        alternates: const [EntryPoiInfo(poiId: 102, name: '玉陵')],
      ),
      const TimelineEntry(
        id: 12,
        sortOrder: 1,
        version: 1,
        title: '波上宮',
        master: EntryPoiInfo(poiId: 103, name: '波上宮'),
      ),
    ],
  ),
];

MockTripRepository inlineEditRepo() {
  final repo = MockTripRepository();
  when(
    () => repo.recomputeTravel(
      tripId: any(named: 'tripId'),
      day: any(named: 'day'),
    ),
  ).thenAnswer((_) async => const RecomputeTravelStats());
  stubTime(repo, (_) async => null);
  stubNote(repo, (_) async => null);
  return repo;
}

void stubTime(MockTripRepository repo, Answer<Future<int?>> answer) => when(
  () => repo.updateEntry(
    seen: any(named: 'seen'),
    tripId: any(named: 'tripId'),
    entryId: any(named: 'entryId'),
    expectedVersion: any(named: 'expectedVersion'),
    description: any(named: 'description'),
    startTime: any(named: 'startTime'),
    endTime: any(named: 'endTime'),
  ),
).thenAnswer(answer);

void stubNote(MockTripRepository repo, Answer<Future<int?>> answer) => when(
  () => repo.updateEntryPoi(
    tripId: any(named: 'tripId'),
    entryId: any(named: 'entryId'),
    poiId: any(named: 'poiId'),
    note: any(named: 'note'),
    expectedVersion: any(named: 'expectedVersion'),
  ),
).thenAnswer(answer);

/// 每次重新讀取都回 [server] 目前的內容；[inShell] 時放在有主分頁的外殼裡。
Future<void> pumpTimeline(
  WidgetTester tester,
  MockTripRepository repo, {
  required List<TripDay> Function() server,
  String role = 'owner',
  String Function()? currentRole,
  Future<List<TripDay>> Function(List<TripDay> Function() server)? read,
  Size size = const Size(390, 1400),
  bool inShell = false,
  AuthNotifier Function()? auth,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final trips = GoRoute(
    path: '/trips',
    builder: (context, state) => const Scaffold(body: Text('trips-page')),
    routes: [
      GoRoute(
        path: ':id',
        builder: (context, state) =>
            TripTimelineScreen(tripId: state.pathParameters['id']!),
      ),
    ],
  );
  final router = inShell
      ? rootTabProbeRouter(
          initialLocation: '/trips/t1',
          branches: {
            RootTab.trips: StatefulShellBranch(routes: [trips]),
          },
        )
      : GoRouter(initialLocation: '/trips/t1', routes: [trips]);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        if (auth != null) authStateProvider.overrideWith(auth),
        tripRepositoryProvider.overrideWithValue(repo),
        for (final id in const ['t1', 't2']) ...[
          tripDetailProvider(
            id,
          ).overrideWith((ref) => Stream.value(Trip(id: id, name: '沖繩'))),
          tripDaysProvider(id).overrideWith(
            (ref) => Stream.fromFuture(read?.call(server) ?? Future(server)),
          ),
          tripSegmentsProvider(
            id,
          ).overrideWith((ref) => Stream.value(const <TripSegment>[])),
        ],
        myTripsProvider.overrideWith(
          (ref) => Stream.value([
            for (final id in const ['t1', 't2'])
              TripSummary(
                tripId: id,
                name: '沖繩',
                role: currentRole?.call() ?? role,
              ),
          ]),
        ),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

final timeButton = find.byKey(const ValueKey('entry-time-11'));
final timeEditor = find.byKey(const ValueKey('entry-time-editor-11'));
final doneButton = find.byKey(const ValueKey('inline-edit-done'));
final noteText = find.byKey(const ValueKey('entry-note-11'));
final noteField = find.byKey(const ValueKey('entry-note-field-11'));

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> pickTime(WidgetTester tester, String field, int h, int m) async {
  final wheel = find.byType(CupertinoDatePicker);
  if (wheel.evaluate().isNotEmpty) {
    await tapAndSettle(tester, find.byKey(const ValueKey('entry-time-start')));
  }
  await tapAndSettle(tester, find.byKey(ValueKey('entry-time-$field')));
  tester
      .widget<CupertinoDatePicker>(wheel)
      .onDateTimeChanged(DateTime(2000, 1, 1, h, m));
  await tester.pumpAndSettle();
}
