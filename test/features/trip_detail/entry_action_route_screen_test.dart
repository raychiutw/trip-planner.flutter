import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoDatePicker;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/app/adaptive.dart' show AppTaskSheetPage;
import 'package:tripline/features/trip_detail/entry_action_route_screen.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_form.dart';

class _MockTripRepository extends Mock implements TripRepository {}

const _days = [
  TripDay(
    id: 1,
    dayNum: 1,
    title: '抵達',
    date: '2026-07-01',
    version: 0,
    timeline: [
      TimelineEntry(id: 11, sortOrder: 0, title: '首里城', version: 1),
      TimelineEntry(id: 12, sortOrder: 1, title: '午餐', version: 1),
    ],
  ),
  TripDay(
    id: 2,
    dayNum: 2,
    title: '市區',
    date: '2026-07-02',
    version: 0,
    timeline: [TimelineEntry(id: 21, sortOrder: 0, title: '市場', version: 1)],
  ),
  TripDay(id: 3, dayNum: 3, date: '2026-07-03', version: 0, timeline: []),
];

Widget _buildScreen(
  _MockTripRepository repo,
  EntryRouteAction action, {
  bool useRepositoryDays = false,
  List<TripDay> days = _days,
  List<TripSegment> segments = const [],
  int entryId = 11,
}) {
  if (!useRepositoryDays) {
    when(() => repo.watchDays('trip-1')).thenAnswer((_) => Stream.value(days));
  }
  when(
    () => repo.recomputeTravel(
      tripId: any(named: 'tripId'),
      day: any(named: 'day'),
    ),
  ).thenAnswer((_) async => const RecomputeTravelStats());
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => AppTaskSheetPage<void>(
          key: state.pageKey,
          fallbackLocation: '/trips/trip-1',
          child: EntryActionRouteScreen(
            tripId: 'trip-1',
            entryId: entryId,
            action: action,
          ),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId',
        builder: (context, state) =>
            Scaffold(body: Text('trip ${state.pathParameters['tripId']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      tripRepositoryProvider.overrideWithValue(repo),
      tripSegmentsProvider(
        'trip-1',
      ).overrideWith((ref) => Stream.value(segments)),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  );
}

TpFormChoiceRow _choice(WidgetTester tester, String name) =>
    tester.widget(find.byKey(ValueKey('entry-action-$name')));

Future<void> _tap(WidgetTester tester, String name) async {
  final finder = find.byKey(ValueKey('entry-action-$name'));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _MockTripRepository repo,
  EntryRouteAction action, {
  List<TripDay> days = _days,
  List<TripSegment> segments = const [],
  int entryId = 11,
}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _buildScreen(
      repo,
      action,
      days: days,
      segments: segments,
      entryId: entryId,
    ),
  );
  await tester.pumpAndSettle();
}

const _timedDays = [
  TripDay(
    id: 1,
    dayNum: 1,
    date: '2026-07-01',
    version: 0,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        title: '首里城',
        startTime: '11:30',
        endTime: '13:00',
        version: 1,
      ),
      TimelineEntry(id: 12, sortOrder: 1, title: '午餐', version: 1),
    ],
  ),
  TripDay(
    id: 2,
    dayNum: 2,
    date: '2026-07-02',
    version: 0,
    timeline: [
      TimelineEntry(
        id: 21,
        sortOrder: 0,
        title: '市場',
        startTime: '09:00',
        endTime: '10:00',
        version: 1,
      ),
      TimelineEntry(
        id: 22,
        sortOrder: 1,
        title: '海灘',
        startTime: '15:00',
        endTime: '16:00',
        version: 1,
      ),
    ],
  ),
];

void _stubMove(_MockTripRepository repo) => when(
  () => repo.reorderEntries(
    tripId: any(named: 'tripId'),
    updates: any(named: 'updates'),
    time: any(named: 'time'),
  ),
).thenAnswer((_) async {});

void _stubCopy(_MockTripRepository repo) => when(
  () => repo.copyEntry(
    tripId: any(named: 'tripId'),
    entryId: any(named: 'entryId'),
    targetDayId: any(named: 'targetDayId'),
    time: any(named: 'time'),
  ),
).thenAnswer((_) async => 99);

void main() {
  setUpAll(
    () => registerFallbackValue(<({int id, int sortOrder, int? dayId})>[]),
  );

  testWidgets('拿著離線新增時的編號，同步完仍找得到那個停留點', (tester) async {
    final repo = _MockTripRepository();
    when(() => repo.currentId(-8)).thenReturn(11);
    await _open(tester, repo, EntryRouteAction.move, entryId: -8);

    expect(find.text('這個停留點已被刪除'), findsNothing);
    expect(find.textContaining('首里城'), findsWidgets);
  });

  testWidgets('複製初載失敗可原地重試並選擇目的 Day', (tester) async {
    final repo = _MockTripRepository();
    var loads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) {
      loads++;
      return loads == 1
          ? Stream<List<TripDay>>.error(Exception('private network detail'))
          : Stream.value(_days);
    });
    when(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    ).thenAnswer((_) async => 99);
    await tester.pumpWidget(
      _buildScreen(repo, EntryRouteAction.copy, useRepositoryDays: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('無法載入日期，請稍後再試'), findsOneWidget);
    expect(find.textContaining('private network detail'), findsNothing);
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('移動日期背景失敗與重試期間保留有效選擇', (tester) async {
    final repo = _MockTripRepository();
    final first = StreamController<List<TripDay>>.broadcast();
    final retry = StreamController<List<TripDay>>.broadcast();
    addTearDown(() {
      unawaited(first.close());
    });
    addTearDown(() {
      unawaited(retry.close());
    });
    var loads = 0;
    when(
      () => repo.watchDays('trip-1'),
    ).thenAnswer((_) => ++loads == 1 ? first.stream : retry.stream);
    await tester.pumpWidget(
      _buildScreen(repo, EntryRouteAction.move, useRepositoryDays: true),
    );
    first.add(_days);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    first.addError(Exception('network'));
    await tester.pumpAndSettle();
    expect(_choice(tester, 'day-2').selected, isTrue);
    await tester.tap(find.text('重試'));
    await tester.pump();
    expect(_choice(tester, 'day-2').selected, isTrue);
    retry.add(_days);
    unawaited(retry.close());
    await tester.pumpAndSettle();
    expect(_choice(tester, 'day-2').selected, isTrue);
    expect(find.text('無法載入日期，請稍後再試'), findsNothing);
  });

  testWidgets('只有一天時不能移動，說明原因', (tester) async {
    final repo = _MockTripRepository();
    await _open(tester, repo, EntryRouteAction.move, days: [_days.first]);
    expect(find.text('目前行程只有一天，不能移動到其他天。'), findsOneWidget);
    await _tap(tester, 'day-1');
    expect(_choice(tester, 'day-1').selected, isFalse);
    await _tap(tester, 'submit');
    verifyNever(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
        time: any(named: 'time'),
      ),
    );
  });

  testWidgets('目的 Day 已消失時不可複製且重新出現不恢復失效選擇', (tester) async {
    final repo = _MockTripRepository();
    final days = StreamController<List<TripDay>>.broadcast();
    addTearDown(() {
      unawaited(days.close());
    });
    when(() => repo.watchDays('trip-1')).thenAnswer((_) => days.stream);
    when(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    ).thenAnswer((_) async => 99);
    await tester.pumpWidget(
      _buildScreen(repo, EntryRouteAction.copy, useRepositoryDays: true),
    );
    days.add(_days);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    days.add([_days.first]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();
    verifyNever(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    );
    days.add(_days);
    await tester.pumpAndSettle();
    expect(_choice(tester, 'day-2').selected, isFalse);
  });

  testWidgets('移動依最新停留點位置送出兩 Day 且失敗重試保留兩 Day', (tester) async {
    final repo = _MockTripRepository();
    final days = StreamController<List<TripDay>>.broadcast();
    addTearDown(() {
      unawaited(days.close());
    });
    when(() => repo.watchDays('trip-1')).thenAnswer((_) => days.stream);
    var attempts = 0;
    when(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {
      if (++attempts == 1) throw Exception('offline');
    });
    await tester.pumpWidget(
      _buildScreen(repo, EntryRouteAction.move, useRepositoryDays: true),
    );
    days.add(_days);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    days.add([
      TripDay(
        id: 1,
        dayNum: 1,
        version: 1,
        timeline: [_days.first.timeline[1], _days.first.timeline[0]],
      ),
      _days[1],
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('移動失敗，請稍後再試')),
      isSemantics(isLiveRegion: true),
    );
    expect(_choice(tester, 'day-2').selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();
    verify(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 21, sortOrder: 0, dayId: 2),
          (id: 11, sortOrder: 1, dayId: 2),
        ],
      ),
    ).called(2);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('空日期快取後載入失敗仍可重試', (tester) async {
    final repo = _MockTripRepository();
    var loads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) async* {
      if (++loads == 1) {
        yield [];
        throw Exception('offline');
      }
      yield _days;
    });
    await tester.pumpWidget(
      _buildScreen(repo, EntryRouteAction.copy, useRepositoryDays: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('無法載入日期，請稍後再試'), findsOneWidget);
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-action-day-2')), findsOneWidget);
  });

  testWidgets('日期清單寫出日期、停留點數、里程與目前這天，移動不能選目前這天', (tester) async {
    final repo = _MockTripRepository();
    await _open(
      tester,
      repo,
      EntryRouteAction.move,
      segments: const [
        TripSegment(
          id: 1,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          distanceM: 17200,
          version: 0,
        ),
      ],
    );
    expect(find.text('移動停留點'), findsOneWidget);
    expect(find.byTooltip('取消'), findsOneWidget);
    expect(find.text('首里城要移動到'), findsOneWidget);
    ({String? lead, String label, String? subtitle, String? value}) row(
      int day,
    ) {
      final choice = _choice(tester, 'day-$day');
      return (
        lead: choice.lead,
        label: choice.label,
        subtitle: choice.subtitle,
        value: choice.value,
      );
    }

    expect(row(1), (
      lead: 'Day 1',
      label: '7/1（三）',
      subtitle: '2 個停留點 · 17 km',
      value: '目前這天',
    ));
    expect(row(2), (
      lead: 'Day 2',
      label: '7/2（四）',
      subtitle: '1 個停留點',
      value: null,
    ));
    expect(row(3).subtitle, '還沒有停留點');

    expect(_choice(tester, 'day-1').onSelected, isNull);
    await _tap(tester, 'day-1');
    expect(_choice(tester, 'day-1').selected, isFalse);
  });

  testWidgets('切到複製可以選目前這天，切回移動就清掉', (tester) async {
    final repo = _MockTripRepository();
    await _open(tester, repo, EntryRouteAction.move);
    await tester.tap(find.text('複製'));
    await tester.pumpAndSettle();
    expect(find.text('複製停留點'), findsOneWidget);
    expect(find.text('首里城要複製到'), findsOneWidget);
    await _tap(tester, 'day-1');
    expect(_choice(tester, 'day-1').selected, isTrue);

    await tester.tap(find.text('移動'));
    await tester.pumpAndSettle();
    expect(find.text('移動停留點'), findsOneWidget);
    expect(_choice(tester, 'day-1').selected, isFalse);
  });

  testWidgets('時段選項與 Web 相同，預設同原時段', (tester) async {
    await _open(tester, _MockTripRepository(), EntryRouteAction.move);
    final slots = tester
        .widgetList<TpFormChoiceRow>(find.byType(TpFormChoiceRow))
        .skip(_days.length)
        .toList();
    expect(slots.map((slot) => slot.label), [
      '同原時段',
      '09:00–11:30 早上第一站',
      '12:00–13:30 午餐',
      '14:00–16:30 午後',
      '18:00–20:00 晚餐',
      '自訂時間',
    ]);
    expect(slots.map((slot) => slot.selected), [
      true,
      ...List.filled(5, false),
    ]);
  });

  testWidgets('移動到同原時段：依開始時間排進目標日，一次送出並重算兩天', (tester) async {
    final repo = _MockTripRepository();
    _stubMove(repo);
    await _open(tester, repo, EntryRouteAction.move, days: _timedDays);
    await _tap(tester, 'day-2');
    await _tap(tester, 'submit');
    verify(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 21, sortOrder: 0, dayId: 2),
          (id: 11, sortOrder: 1, dayId: 2),
          (id: 22, sortOrder: 2, dayId: 2),
        ],
      ),
    ).called(1);
    verifyInOrder([
      () => repo.recomputeTravel(tripId: 'trip-1', day: '1'),
      () => repo.recomputeTravel(tripId: 'trip-1', day: '2'),
    ]);
    expect(find.text('已移動到 Day 2'), findsOneWidget);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('移動到固定時段：時間與順序同一次送出', (tester) async {
    final repo = _MockTripRepository();
    _stubMove(repo);
    await _open(tester, repo, EntryRouteAction.move, days: _timedDays);
    await _tap(tester, 'day-2');
    await _tap(tester, 'slot-dinner');
    await _tap(tester, 'submit');
    verify(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 21, sortOrder: 0, dayId: 2),
          (id: 22, sortOrder: 1, dayId: 2),
          (id: 11, sortOrder: 2, dayId: 2),
        ],
        time: (entryId: 11, start: '18:00', end: '20:00'),
      ),
    ).called(1);
  });

  testWidgets('自訂時間帶入原時間，結束早於開始不能送出', (tester) async {
    final repo = _MockTripRepository();
    _stubMove(repo);
    await _open(tester, repo, EntryRouteAction.move, days: _timedDays);
    await _tap(tester, 'day-2');
    expect(find.byKey(const ValueKey('entry-action-start')), findsNothing);
    await _tap(tester, 'slot-custom');
    expect(find.text('11:30'), findsOneWidget);
    expect(find.text('13:00'), findsOneWidget);

    Future<void> pick(String field, int hour, int minute) async {
      await _tap(tester, field);
      tester
          .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
          .onDateTimeChanged(DateTime(2000, 1, 1, hour, minute));
      await tester.pumpAndSettle();
      await _tap(tester, field);
    }

    await pick('start', 14, 0);
    expect(find.text('結束時間要晚於開始時間。'), findsOneWidget);
    await _tap(tester, 'submit');
    verifyNever(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
        time: any(named: 'time'),
      ),
    );

    await pick('end', 14, 45);
    expect(find.text('結束時間要晚於開始時間。'), findsNothing);
    await _tap(tester, 'submit');
    verify(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: any(named: 'updates'),
        time: (entryId: 11, start: '14:00', end: '14:45'),
      ),
    ).called(1);
  });

  testWidgets('沒有時間的停留點選自訂時間，填完兩端才能送出', (tester) async {
    final repo = _MockTripRepository();
    await _open(tester, repo, EntryRouteAction.copy);
    await _tap(tester, 'day-2');
    await _tap(tester, 'slot-custom');
    expect(find.text('未設定'), findsNWidgets(2));
    expect(find.text('結束時間要晚於開始時間。'), findsNothing);
    await _tap(tester, 'submit');
    verifyNever(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
        time: any(named: 'time'),
      ),
    );
  });

  testWidgets('複製到固定時段：帶新時間、依時間排好並重算目標日', (tester) async {
    final repo = _MockTripRepository();
    _stubCopy(repo);
    _stubMove(repo);
    await _open(tester, repo, EntryRouteAction.copy, days: _timedDays);
    await _tap(tester, 'day-2');
    await _tap(tester, 'slot-lunch');
    await _tap(tester, 'submit');
    verifyInOrder([
      () => repo.copyEntry(
        tripId: 'trip-1',
        entryId: 11,
        targetDayId: 2,
        time: '12:00 - 13:30',
      ),
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: [
          (id: 21, sortOrder: 0, dayId: 2),
          (id: 99, sortOrder: 1, dayId: 2),
          (id: 22, sortOrder: 2, dayId: 2),
        ],
      ),
      () => repo.recomputeTravel(tripId: 'trip-1', day: '2'),
    ]);
    expect(find.text('已複製到 Day 2'), findsOneWidget);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('複製成功但排序失敗：不重複複製，說明順序沒更新', (tester) async {
    final repo = _MockTripRepository();
    _stubCopy(repo);
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
        time: any(named: 'time'),
      ),
    ).thenThrow(Exception('offline'));
    await _open(tester, repo, EntryRouteAction.copy, days: _timedDays);
    await _tap(tester, 'day-2');
    await _tap(tester, 'submit');
    expect(find.text('已複製到 Day 2，順序沒有更新，請自行調整'), findsOneWidget);
    expect(find.text('trip trip-1'), findsOneWidget);
    verify(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    ).called(1);
  });

  testWidgets('改過選擇按 ✕ 先問，沒改過直接關閉', (tester) async {
    await _open(tester, _MockTripRepository(), EntryRouteAction.move);
    await _tap(tester, 'slot-lunch');
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('捨棄變更'), findsOneWidget);
    await tester.tapAt(const Offset(200, 1300));
    await tester.pumpAndSettle();
    expect(_choice(tester, 'slot-lunch').selected, isTrue);

    await _tap(tester, 'slot-original');
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('停留點被刪除時說明，不能送出', (tester) async {
    await _open(
      tester,
      _MockTripRepository(),
      EntryRouteAction.move,
      days: [_days[1], _days[2]],
    );
    expect(find.text('這個停留點已被刪除'), findsOneWidget);
    expect(find.byType(TpFormChoiceRow), findsNothing);
  });

  testWidgets('copy：選目標 day 後呼叫 copyEntry 並回行程頁', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    ).thenAnswer((_) async => 99);

    await tester.pumpWidget(_buildScreen(repo, EntryRouteAction.copy));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.copyEntry(tripId: 'trip-1', entryId: 11, targetDayId: 2),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('move：選目標 day 後以單次 batch 同步來源與目的 Day', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(_buildScreen(repo, EntryRouteAction.move));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderEntries(
        tripId: 'trip-1',
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 21, sortOrder: 0, dayId: 2),
          (id: 11, sortOrder: 1, dayId: 2),
        ],
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('copy await 期間頁面卸載，不操作已 dispose 的 ref', (tester) async {
    final repo = _MockTripRepository();
    final pending = Completer<int>();
    when(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(_buildScreen(repo, EntryRouteAction.copy));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));

    pending.complete(99);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy pending 與 failure 以 live region 宣告', (tester) async {
    final repo = _MockTripRepository();
    final pending = Completer<int>();
    when(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(_buildScreen(repo, EntryRouteAction.copy));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pump();

    expect(find.bySemanticsLabel('正在複製停留點'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_choice(tester, 'day-2').onSelected, isNull);

    pending.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.text('複製失敗，請稍後再試')),
      isSemantics(isLiveRegion: true),
    );
    expect(_choice(tester, 'day-2').selected, isTrue);
  });

  testWidgets('move pending 與 failure 以 live region 宣告', (tester) async {
    final repo = _MockTripRepository();
    final pending = Completer<void>();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(_buildScreen(repo, EntryRouteAction.move));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pump();

    expect(find.bySemanticsLabel('正在移動停留點'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.text('移動失敗，請稍後再試')),
      isSemantics(isLiveRegion: true),
    );
  });
}
