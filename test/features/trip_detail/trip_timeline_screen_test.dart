import 'dart:async';
import 'dart:ui' show Tristate, SemanticsAction;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/app/clock.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache_read_policy.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/expense/expense_providers.dart';
import 'package:tripline/features/trip_detail/selected_day_provider.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/features/trip_detail/trip_timeline_screen.dart';
import 'package:tripline/features/trip_detail/widgets/travel_pill.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/split_core.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/swipe_to_delete.dart';
import 'package:tripline/ui/tp_brand_hero.dart';
import 'package:tripline/ui/tp_horizontal_selector.dart';
import 'package:tripline/ui/tp_root_scaffold.dart';
import 'package:tripline/features/trip_detail/widgets/trip_hero.dart';
import 'package:tripline/features/trips/trip_title_button.dart';

import '../../support/menu_probe.dart';
import '../../helpers/branch_keepalive.dart';
import '../../helpers/fake_oauth.dart';
import '../../helpers/note_link_channels.dart';

const _tripId = 'okinawa-2026';

class _MockTripRepository extends Mock implements TripRepository {}

ProviderContainer _containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(
      tester.element(find.byType(TripTimelineScreen)),
      listen: false,
    );

int? _sharedDayNum(WidgetTester tester, [String tripId = _tripId]) =>
    _containerOf(tester).read(selectedDayProvider).dayNumFor(tripId);

int _selectorDayNum(WidgetTester tester) => tester
    .widget<TpHorizontalSelector<int>>(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
    )
    .value;

class _TripSwitchHarness extends StatelessWidget {
  const _TripSwitchHarness(this.tripId);

  final ValueListenable<String> tripId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: tripId,
    builder: (context, value, child) => TripTimelineScreen(tripId: value),
  );
}

class _FakeSignedInUser extends AuthNotifier {
  @override
  Future<UserInfo?> build() async =>
      const UserInfo(id: 'me', email: 'me@example.com');
}

const _fakeTrip = Trip(id: _tripId, name: '沖繩自駕 2026', title: '沖繩自駕五日');

/// 假 2 天行程：day 1 含三色 entries + travel；day 2 含 sage（transport）entry。
const _fakeDays = [
  TripDay(
    id: 1,
    dayNum: 1,
    date: '2026-04-23',
    dayOfWeek: '四',
    title: '北部海岸線',
    version: 1,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        startTime: '09:00',
        title: '美麗海水族館',
        description: '黑潮之海旁集合',
        version: 1,
        travel: Travel(type: 'car', min: 15),
        master: EntryPoiInfo(
          poiId: 101,
          name: '沖繩美麗海水族館',
          type: 'attraction',
          category: '景點',
          rating: 4.6,
        ),
      ),
      TimelineEntry(
        id: 12,
        sortOrder: 1,
        startTime: '12:30',
        title: '海人食堂',
        version: 1,
        travel: Travel(type: 'walk', min: 10),
        master: EntryPoiInfo(
          poiId: 102,
          name: '海人食堂',
          type: 'restaurant',
          category: '美食',
          rating: 4.2,
        ),
      ),
      TimelineEntry(
        id: 13,
        sortOrder: 2,
        startTime: '14:30',
        title: '美國村購物',
        version: 1,
        travel: Travel(type: 'car', min: 8),
        master: EntryPoiInfo(
          poiId: 103,
          name: '美國村',
          type: 'shopping',
          category: '購物',
        ),
      ),
      TimelineEntry(
        id: 14,
        sortOrder: 3,
        startTime: '16:00',
        title: '日落海灘',
        version: 1,
        master: EntryPoiInfo(poiId: 104, name: '日落海灘', type: 'activity'),
      ),
    ],
  ),
  TripDay(
    id: 2,
    dayNum: 2,
    date: '2026-04-24',
    dayOfWeek: '五',
    title: '南部文化',
    version: 1,
    timeline: [
      TimelineEntry(
        id: 21,
        sortOrder: 0,
        startTime: '10:00',
        title: '單軌電車移動',
        version: 1,
        travel: Travel(type: 'monorail', min: 20),
        master: EntryPoiInfo(poiId: 201, name: '沖繩都市單軌電車', type: 'transport'),
      ),
      TimelineEntry(
        id: 22,
        sortOrder: 1,
        startTime: '11:00',
        title: '首里城公園',
        version: 1,
        master: EntryPoiInfo(
          poiId: 202,
          name: '首里城',
          type: 'attraction',
          rating: 4.4,
        ),
      ),
    ],
  ),
];

const _computableTravelGapDays = [
  TripDay(
    id: 1,
    dayNum: 1,
    title: '北部海岸線',
    version: 1,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        startTime: '09:00',
        title: '美麗海水族館',
        version: 1,
        travel: Travel(type: 'car', min: 15),
        master: EntryPoiInfo(
          poiId: 101,
          name: '沖繩美麗海水族館',
          lat: 26.6942,
          lng: 127.8778,
          type: 'attraction',
        ),
      ),
      TimelineEntry(
        id: 12,
        sortOrder: 1,
        startTime: '12:30',
        title: '海人食堂',
        version: 1,
        master: EntryPoiInfo(
          poiId: 102,
          name: '海人食堂',
          lat: 26.6501,
          lng: 127.9294,
          type: 'restaurant',
        ),
      ),
    ],
  ),
];

/// 以 create callback 注入假資料（flutter_riverpod 3.x 未匯出 Override 型別，
/// 故在此 helper 內 inline 組 overrides，型別交由推斷）。
/// 列印、筆記這類 sheet 會直接讀 repository；開它們的測試要自己 stub。
_MockTripRepository _sheetRepo() {
  registerFallbackValue(CacheReadPolicy.cached);
  final repo = _MockTripRepository();
  when(() => repo.fetchTrip(any())).thenAnswer((_) async => _fakeTrip);
  when(
    () => repo.fetchDays(any(), policy: any(named: 'policy')),
  ).thenAnswer((_) async => _fakeDays);
  when(() => repo.fetchNotes(any())).thenAnswer((_) async => const TripNotes());
  return repo;
}

Future<void> _pumpTimeline(
  WidgetTester tester, {
  FutureOr<Trip> Function()? fetchTrip,
  FutureOr<List<TripDay>> Function()? fetchDays,
  Stream<List<TripDay>>? daysStream,
  _MockTripRepository? repo,
  String tripId = _tripId,
  List<TripSegment> segments = const [],
  int? initialEntryId,
  int? initialDayNum,
  bool disableAnimations = false,
  TextScaler? textScaler,
  List<TripSummary>? trips,
  SelectedTripDay? initialSelectedDay,
  ValueListenable<bool>? branchActive,
  bool signedIn = false,
  DateTime? now,
  ExpenseLedger? ledger,
  Stream<ExpenseLedger>? ledgerStream,
}) async {
  final router = GoRouter(
    initialLocation: '/trips/$tripId',
    routes: [
      GoRoute(
        path: '/trips/:tripId',
        builder: (context, state) => MaybeBranch(
          active: branchActive,
          child: TripTimelineScreen(
            tripId: state.pathParameters['tripId']!,
            initialEntryId: initialEntryId,
            initialDayNum: initialDayNum,
          ),
        ),
        routes: [
          GoRoute(
            path: 'notes',
            builder: (context, state) =>
                const Scaffold(body: Text('notes-page')),
          ),
          GoRoute(
            path: 'print',
            builder: (context, state) =>
                const Scaffold(body: Text('print-page')),
          ),
          GoRoute(
            path: 'audit',
            builder: (context, state) =>
                const Scaffold(body: Text('audit-page')),
          ),
          GoRoute(
            path: 'health',
            builder: (context, state) =>
                const Scaffold(body: Text('health-page')),
          ),
          GoRoute(
            path: 'entries/new',
            builder: (context, state) => Scaffold(
              body: Text(
                'entry-add-${state.uri.queryParameters['mode']}-${state.uri.queryParameters['day']}',
              ),
            ),
          ),
          for (final action in ['edit', 'pois', 'move', 'copy'])
            GoRoute(
              path: 'entries/:entryId/$action',
              builder: (context, state) => Scaffold(
                body: Text('entry-$action-${state.pathParameters['entryId']}'),
              ),
            ),
        ],
      ),
      GoRoute(
        path: '/map',
        builder: (context, state) => Scaffold(
          body: Column(
            children: [
              Text(
                'map-page-${state.uri.queryParameters['tripId']}-${state.uri.queryParameters['day']}',
              ),
              Text('map-entry-${state.uri.queryParameters['entry']}'),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/collab/:tripId',
        builder: (context, state) => const Scaffold(body: Text('collab-page')),
      ),
      GoRoute(
        path: '/share-trip/:tripId',
        builder: (context, state) => const Scaffold(body: Text('share-page')),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      // 關閉 riverpod 3 預設自動 retry：error 測試需要 provider 停在 AsyncError
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        // StreamProvider override 需回 Stream；以 Stream.fromFuture(Future.sync(...))
        // 包裝 helper 的 FutureOr callback，同時保留同步 throw / 永不完成的語意。
        tripDetailProvider(tripId).overrideWith(
          (ref) => Stream.fromFuture(
            Future.sync(() => (fetchTrip ?? () => _fakeTrip)()),
          ),
        ),
        tripDaysProvider(tripId).overrideWith(
          (ref) =>
              daysStream ??
              Stream.fromFuture(
                Future.sync(() => (fetchDays ?? () => _fakeDays)()),
              ),
        ),
        tripSegmentsProvider(
          tripId,
        ).overrideWith((ref) => Stream.value(segments)),
        if (trips != null)
          myTripsProvider.overrideWith((ref) => Stream.value(trips)),
        if (repo != null) tripRepositoryProvider.overrideWithValue(repo),
        if (signedIn) authStateProvider.overrideWith(_FakeSignedInUser.new),
        if (now != null) clockProvider.overrideWithValue(() => now),
        if (ledger != null || ledgerStream != null) ...[
          expenseLedgerProvider(
            tripId,
          ).overrideWith((ref) => ledgerStream ?? Stream.value(ledger!)),
          expenseCurrenciesProvider.overrideWithValue(const [
            Currency(code: 'JPY', decimals: 0, countries: ['JP']),
          ]),
        ],
        if (initialSelectedDay != null)
          selectedDayProvider.overrideWith(
            () => SeededSelectedDayController(initialSelectedDay),
          ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            textScaler: textScaler,
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _scrollPastHero(WidgetTester tester) async {
  final hero = tester.getSize(find.byType(TpBrandHero)).height;
  tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const ValueKey('trip-timeline-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .jumpTo(hero + TpSpacing.s4);
  await tester.pump();
}

List<TripDay> _longDays(String label) {
  return [
    TripDay(
      id: 1,
      dayNum: 1,
      title: '長列表 $label',
      version: 1,
      timeline: [
        for (var i = 0; i < 30; i++)
          TimelineEntry(
            id: 100 + i,
            sortOrder: i,
            startTime: '${(8 + (i ~/ 2)).toString().padLeft(2, '0')}:00',
            title: '景點 $label-$i',
            version: 1,
            master: EntryPoiInfo(
              poiId: 1000 + i,
              name: '景點 $label-$i',
              type: i.isEven ? 'attraction' : 'restaurant',
            ),
          ),
      ],
    ),
  ];
}

List<TripDay> _selectorDays() => [
  for (var day = 1; day <= 8; day++)
    TripDay(
      id: day,
      dayNum: day,
      date: '2026-08-${day.toString().padLeft(2, '0')}',
      version: 1,
    ),
];

List<TripDay> _scrollSpyDays() => [
  for (var day = 1; day <= 2; day++)
    TripDay(
      id: day,
      dayNum: day,
      date: '2026-07-${(17 + day).toString().padLeft(2, '0')}',
      version: 1,
      timeline: [
        for (var index = 0; index < 12; index++)
          TimelineEntry(
            id: day * 100 + index,
            sortOrder: index,
            startTime: '${(8 + index).toString().padLeft(2, '0')}:00',
            endTime: '${(9 + index).toString().padLeft(2, '0')}:00',
            title: 'Day $day 景點 $index',
            version: 1,
          ),
      ],
    ),
];

/// 停留點「⋯」的完整內容；假資料沒有座標，所以不能開地圖。
const _entryMenu = [
  '×在地圖開啟',
  '｜',
  '編輯停留點',
  '編輯備註',
  '換景點',
  '｜',
  '調整順序',
  '×上移一格',
  '下移一格',
  '移到其他天',
  '複製到其他天',
  '｜',
  '刪除停留點',
];

Future<void> _pickDay2AndSubmit(
  WidgetTester tester, {
  bool settle = true,
}) async {
  await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Color _entryDotColor(WidgetTester tester, int entryId) {
  final dotContainer = tester.widget<Container>(
    find.byKey(ValueKey('entry-dot-$entryId')),
  );
  return (dotContainer.decoration! as BoxDecoration).border!.top.color;
}

Future<void> _pumpMenuClose(WidgetTester tester) => tester.pumpAndSettle();

Future<void> _enableTimelineEditing(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('trip-action-reorder')));
  await _pumpMenuClose(tester);
}

Future<void> _expectTripActionOpensClosableSheet(
  WidgetTester tester,
  Key actionKey,
) async {
  await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(actionKey));
  await tester.pump();
  await _pumpMenuClose(tester);

  expect(find.byKey(const ValueKey('app-large-screen-sheet')), findsOneWidget);
  expect(find.byKey(const ValueKey('app-large-sheet-close')), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(const ValueKey('app-large-sheet-close')),
      matching: find.byKey(const ValueKey('tp-toolbar-glass-button')),
    ),
    findsOneWidget,
  );

  await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('app-large-screen-sheet')), findsNothing);
  expect(find.byKey(const ValueKey('app-large-sheet-close')), findsNothing);
}

/// 交通方式視窗是延遲建立的清單；拉高畫面讓整張表單都在。
void _growView(WidgetTester tester) {
  tester.view.physicalSize = Size(
    tester.view.physicalSize.width,
    1600 * tester.view.devicePixelRatio,
  );
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(<({int id, int sortOrder, int? dayId})>[]);
  });

  testWidgets('Root Glass Header 顯示行程選擇、功能選單與 Account 入口', (tester) async {
    await _pumpTimeline(tester);

    expect(find.byKey(const ValueKey('tp-root-glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-title-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
    expect(find.byKey(const ValueKey('tp-app-bar-close')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-timeline-trip-picker')),
        matching: find.text('沖繩自駕五日'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('trip-timeline-trip-picker')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('trip-actions-menu')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-actions-menu')),
        matching: find.byKey(const ValueKey('tp-toolbar-glass-button')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('account-avatar-button')), findsOneWidget);
    expect(find.widgetWithText(TextButton, '編輯'), findsNothing);
    expect(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('trip-section-scope')), findsNothing);
    // 與 root tab「地圖」重複的 bar button 已移除，改由 tab 承擔。
    expect(find.byKey(const ValueKey('trip-timeline-map')), findsNothing);
    expect(find.byIcon(CupertinoIcons.map), findsNothing);
    expect(
      find.byKey(const ValueKey('trip-timeline-day-overview')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('trip-secondary-map')), findsNothing);
    expect(find.byKey(const ValueKey('trip-secondary-notes')), findsNothing);
    expect(find.byIcon(CupertinoIcons.printer), findsNothing);
    expect(find.byIcon(Icons.history_outlined), findsNothing);
    final headerRect = tester.getRect(
      find.byKey(const ValueKey('tp-root-glass-header')),
    );
    final heroRect = tester.getRect(find.byType(TpBrandHero));
    expect(heroRect.top - headerRect.bottom, closeTo(TpSpacing.s2, 1));

    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-action-reorder')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-notes')), findsOneWidget);
    // 同一個動作全 App 同一個字符：分享／共編／行程健檢沿用行程卡，異動紀錄用時鐘。
    for (final entry in {
      'trip-action-share': CupertinoIcons.share,
      'trip-action-collab': CupertinoIcons.person_2,
      'trip-action-health': CupertinoIcons.waveform_path_ecg,
      'trip-action-audit': CupertinoIcons.clock,
    }.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(entry.key)),
          matching: find.byIcon(entry.value),
        ),
        findsOneWidget,
        reason: entry.key,
      );
    }
  });

  testWidgets('Day selector 與下方第一個 Day 標題之間留有呼吸空間', (tester) async {
    await _pumpTimeline(tester);

    final selector = tester.getRect(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
    );
    final dayCard = tester.getRect(find.byKey(const ValueKey('day-card-1')));
    expect(dayCard.top - selector.bottom, greaterThanOrEqualTo(TpSpacing.s4));
  });

  testWidgets('前景分支：目前 DAY 寫入共用選取日', (tester) async {
    await _pumpTimeline(tester);
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 1);

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 2);
  });

  testWidgets('背景分支處理到 days 重新 emit 也不寫入共用選取日', (tester) async {
    // riverpod 3 會在 TickerMode 關閉時 pause 訂閱，背景分支多半根本收不到 emit；
    // 但「emit 落在切到背景的同一批」時，暫停前就已標記 dirty 的畫面仍會以背景身分
    // 重建一次，並在其中處理新的 days —— 這一格才是共用狀態真正會被污染的縫。
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await _pumpTimeline(tester, daysStream: days.stream, branchActive: active);
    days.add(_fakeDays);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();
    expect(_sharedDayNum(tester), 2);

    // SWR 第二段 emit 少掉 Day 2，同一批切到背景：畫面內部會退回 Day 1，
    // 但背景分支不得把這個退回寫進共用狀態。
    days.add([_fakeDays.first]);
    active.value = false;
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 2);
  });

  testWidgets('查詢參數缺席時採用共用選取日', (tester) async {
    await _pumpTimeline(
      tester,
      initialSelectedDay: const SelectedTripDay(tripId: _tripId, dayNum: 2),
    );
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 2);
  });

  testWidgets('深連結 day 優先於共用選取日', (tester) async {
    await _pumpTimeline(
      tester,
      initialDayNum: 1,
      initialSelectedDay: const SelectedTripDay(tripId: _tripId, dayNum: 2),
    );
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 1);
    expect(_sharedDayNum(tester), 1);
  });

  testWidgets('查詢日期優先於停留點深連結', (tester) async {
    await _pumpTimeline(tester, initialDayNum: 1, initialEntryId: 22);
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 1);
  });

  testWidgets('切換行程後不殘留前一個行程的共用選取日', (tester) async {
    await _pumpTimeline(
      tester,
      initialSelectedDay: const SelectedTripDay(
        tripId: 'tokyo-2026',
        dayNum: 2,
      ),
    );
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 1);
  });

  testWidgets('切回前景時接住其他 tab 變更的共用選取日', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await _pumpTimeline(tester, branchActive: active);
    await tester.pumpAndSettle();
    expect(_selectorDayNum(tester), 1);

    final container = _containerOf(tester);
    active.value = false;
    await tester.pumpAndSettle();
    container
        .read(selectedDayProvider.notifier)
        .select(tripId: _tripId, dayNum: 2);
    await tester.pumpAndSettle();
    expect(_selectorDayNum(tester), 1);

    active.value = true;
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 2);
  });

  testWidgets('切換 Trip 會重設 Day 1，開著的移動與複製仍只作用於原行程', (tester) async {
    const otherTripId = 'tokyo-2026';
    final activeTripId = ValueNotifier(_tripId);
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    when(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    ).thenAnswer((_) async => 99);
    addTearDown(activeTripId.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tripRepositoryProvider.overrideWithValue(repo),
          tripDetailProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(_fakeTrip)),
          tripDetailProvider(otherTripId).overrideWith(
            (ref) => Stream.value(
              const Trip(id: otherTripId, name: '東京', title: '東京五日'),
            ),
          ),
          tripDaysProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(_fakeDays)),
          tripDaysProvider(
            otherTripId,
          ).overrideWith((ref) => Stream.value(_fakeDays)),
          tripSegmentsProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(const <TripSegment>[])),
          tripSegmentsProvider(
            otherTripId,
          ).overrideWith((ref) => Stream.value(const <TripSegment>[])),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: _TripSwitchHarness(activeTripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TpHorizontalSelector<int>>(
            find.byKey(const ValueKey('trip-timeline-view-day-selector')),
          )
          .value,
      2,
    );
    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-action-reorder')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tp-root-header-primary-action')),
      findsOneWidget,
    );

    activeTripId.value = otherTripId;
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(TpBrandHero),
        matching: find.text('東京五日'),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TpHorizontalSelector<int>>(
            find.byKey(const ValueKey('trip-timeline-view-day-selector')),
          )
          .value,
      1,
    );
    expect(find.byKey(const ValueKey('trip-actions-menu')), findsOneWidget);

    activeTripId.value = _tripId;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-actions-menu')), findsOneWidget);
    final finishEditing = find.byKey(
      const ValueKey('tp-root-header-primary-action'),
    );
    if (finishEditing.evaluate().isNotEmpty) {
      await tester.tap(finishEditing);
      await tester.pumpAndSettle();
    }
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, 1000),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-move-11')));
    await tester.pumpAndSettle();
    activeTripId.value = otherTripId;
    await tester.pump();
    await _pickDay2AndSubmit(tester);
    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: any(named: 'updates'),
      ),
    ).called(1);
    verifyNever(
      () => repo.reorderEntries(
        tripId: otherTripId,
        updates: any(named: 'updates'),
      ),
    );

    activeTripId.value = _tripId;
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, 1000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-copy-11')));
    await tester.pumpAndSettle();
    activeTripId.value = otherTripId;
    await tester.pump();
    await _pickDay2AndSubmit(tester);
    verify(
      () => repo.copyEntry(tripId: _tripId, entryId: 11, targetDayId: 2),
    ).called(1);
  });

  testWidgets('排序請求中切換 Trip，交通重算仍只作用於原行程', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const otherTripId = 'tokyo-2026';
    final activeTripId = ValueNotifier(_tripId);
    final pendingReorder = Completer<void>();
    addTearDown(activeTripId.dispose);
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) => pendingReorder.future);
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tripRepositoryProvider.overrideWithValue(repo),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const [
              TripSummary(tripId: _tripId, name: '沖繩'),
              TripSummary(tripId: otherTripId, name: '東京'),
            ]),
          ),
          tripDetailProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(_fakeTrip)),
          tripDetailProvider(otherTripId).overrideWith(
            (ref) => Stream.value(
              const Trip(id: otherTripId, name: '東京', title: '東京五日'),
            ),
          ),
          tripDaysProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(_fakeDays)),
          tripDaysProvider(
            otherTripId,
          ).overrideWith((ref) => Stream.value(_fakeDays)),
          tripSegmentsProvider(
            _tripId,
          ).overrideWith((ref) => Stream.value(const <TripSegment>[])),
          tripSegmentsProvider(
            otherTripId,
          ).overrideWith((ref) => Stream.value(const <TripSegment>[])),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: _TripSwitchHarness(activeTripId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _enableTimelineEditing(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('entry-drag-11'))),
    );
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('entry-drop-2-1'))),
    );
    await gesture.up();
    await tester.pump();

    activeTripId.value = otherTripId;
    await tester.pump();
    pendingReorder.complete();
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: any(named: 'updates'),
      ),
    ).called(1);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '1')).called(1);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '2')).called(1);
    verifyNever(
      () => repo.recomputeTravel(
        tripId: otherTripId,
        day: any(named: 'day'),
      ),
    );
  });

  testWidgets('更多選單的列印由下往上開啟共用可關閉 sheet', (tester) async {
    await _pumpTimeline(tester, repo: _sheetRepo());
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-print'),
    );
  });

  testWidgets('更多選單的異動紀錄由下往上開啟共用可關閉 sheet', (tester) async {
    await _pumpTimeline(tester);
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-audit'),
    );
  });

  testWidgets('更多選單的筆記用內容 sheet，行程資料用表單 sheet', (tester) async {
    await _pumpTimeline(tester, repo: _sheetRepo());
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-notes'),
    );

    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-action-edit-info')));
    await tester.pump();
    await _pumpMenuClose(tester);

    expect(
      find.byKey(const ValueKey('app-large-screen-sheet')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('tp-app-bar-cancel')), findsNothing);
    expect(find.byKey(const ValueKey('edit-done')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-large-sheet-close')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-large-screen-sheet')), findsNothing);
  });

  testWidgets('更多選單收納行程資料、列印、異動紀錄、分享、共編與 行程健檢', (tester) async {
    await _pumpTimeline(tester);

    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-action-edit-info')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-print')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-audit')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-share')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-collab')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-action-health')), findsOneWidget);
  });

  testWidgets('排序模式只保留短按拖曳並顯示精簡卡片', (tester) async {
    await _pumpTimeline(tester);

    expect(find.byKey(const ValueKey('entry-move-to-day-11')), findsNothing);
    expect(find.byKey(const ValueKey('entry-drag-11')), findsNothing);
    expect(find.byKey(const ValueKey('entry-category-11')), findsOneWidget);
    expect(find.text('4.6'), findsOneWidget);
    expect(find.text('黑潮之海旁集合'), findsNothing, reason: '描述收在展開區裡');
    expect(find.byType(TravelPill), findsWidgets);
    final normalCardHeight = tester
        .getSize(find.byKey(const ValueKey('entry-card-11')))
        .height;

    await _enableTimelineEditing(tester);

    expect(
      find.byWidgetPredicate((widget) => widget is LongPressDraggable),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate((widget) => widget is Draggable),
      findsWidgets,
    );
    expect(find.byKey(const ValueKey('entry-move-to-day-11')), findsNothing);
    final dragHandle = find.byKey(const ValueKey('entry-drag-11'));
    expect(dragHandle, findsOneWidget);
    expect(find.byKey(const ValueKey('entry-dismiss-11')), findsNothing);
    expect(find.byKey(const ValueKey('entry-category-11')), findsNothing);
    expect(find.text('4.6'), findsNothing);
    expect(find.text('黑潮之海旁集合'), findsNothing);
    expect(find.byType(TravelPill), findsNothing);
    final card = tester.getRect(find.byKey(const ValueKey('entry-card-11')));
    final drag = tester.getRect(dragHandle);
    expect(card.height, lessThan(normalCardHeight));
    expect(card.contains(drag.center), isTrue);
    expect(drag.size, const Size(44, 44));
    expect(find.byKey(const ValueKey('trip-actions-menu')), findsNothing);
    expect(
      find.byKey(const ValueKey('tp-root-header-primary-action')),
      findsOneWidget,
    );
  });

  testWidgets('trip menu enters reorder mode and Done exits directly', (
    tester,
  ) async {
    await _pumpTimeline(tester);

    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();

    final reorderAction = find.byKey(const ValueKey('trip-action-reorder'));
    expect(reorderAction, findsOneWidget);
    expect(
      find.descendant(
        of: reorderAction,
        matching: find.byIcon(CupertinoIcons.line_horizontal_3),
      ),
      findsOneWidget,
    );
    expect(find.text('調整順序'), findsOneWidget);
    expect(find.text('移動行程'), findsNothing);

    await tester.tap(reorderAction);
    await _pumpMenuClose(tester);

    expect(find.byKey(const ValueKey('trip-actions-menu')), findsNothing);
    expect(
      find.byKey(const ValueKey('tp-root-header-primary-action')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('完成'), findsOneWidget);
    expect(find.text('完成'), findsNothing, reason: '頂列「完成」改打勾圖示（#1877）');
    expect(find.text('調整順序'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-drag-11')), findsOneWidget);
    expect(find.text('新增停留點', skipOffstage: false), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('tp-root-header-primary-action')),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('entry-drag-11')), findsNothing);
    expect(find.byKey(const ValueKey('trip-actions-menu')), findsOneWidget);
  });

  testWidgets('hero 的行程名稱捲到標題列底下，標題列就接著顯示行程名稱', (tester) async {
    await _pumpTimeline(tester);
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('tp-root-glass-header'));
    final inHeader = find.descendant(
      of: header,
      matching: find.byType(TripTitleButton),
    );
    expect(inHeader, findsNothing);

    final hero = find.byType(TripHero);
    final title = find.descendant(
      of: hero,
      matching: find.byType(TpRootTitleAnchor),
    );
    final distance =
        tester.getRect(title).bottom - tester.getRect(header).bottom + 1;
    final scroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('trip-timeline-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scroll.position.jumpTo(distance);
    await tester.pumpAndSettle();

    expect(
      tester.getRect(hero).bottom,
      greaterThan(tester.getRect(header).bottom),
    );
    expect(inHeader, findsOneWidget);
  });

  testWidgets('Done stays a 44pt check button at 200 percent text', (
    tester,
  ) async {
    await _pumpTimeline(tester, textScaler: const TextScaler.linear(2));
    await _enableTimelineEditing(tester);

    final done = find.byKey(const ValueKey('tp-root-header-primary-action'));
    expect(
      find.descendant(
        of: done,
        matching: find.byIcon(CupertinoIcons.checkmark_alt),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(done).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(done).width, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('200 percent text keeps metadata and travel pill within layout', (
    tester,
  ) async {
    await _pumpTimeline(tester, textScaler: const TextScaler.linear(2));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byKey(const ValueKey('entry-card-12')));
    final time = tester.getRect(find.byKey(const ValueKey('entry-time-12')));
    final travel = tester.getRect(find.byType(TravelPill).first);

    expect(card.contains(time.center), isTrue);
    expect(travel.left, greaterThan(card.left - 60));
    expect(tester.takeException(), isNull);
  });

  testWidgets('更多選單的分享連結使用共用可關閉 sheet', (tester) async {
    await _pumpTimeline(tester);
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-share'),
    );
  });

  testWidgets('更多選單的共編設定使用共用可關閉 sheet', (tester) async {
    await _pumpTimeline(tester);
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-collab'),
    );
  });

  testWidgets('更多選單的 行程健檢使用共用可關閉 sheet', (tester) async {
    await _pumpTimeline(tester);
    await _expectTripActionOpensClosableSheet(
      tester,
      const ValueKey('trip-action-health'),
    );
  });

  testWidgets('每一天開頭都有每日色卡（序號方塊＋日期），Day 列各一顆', (tester) async {
    await _pumpTimeline(tester);

    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('Day 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-section-1')),
        matching: find.byKey(const ValueKey('day-card-1')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-card-1')),
        matching: find.text('4/23（四）'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-section-2')),
        matching: find.byKey(const ValueKey('day-card-2')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-card-2')),
        matching: find.text('4/24（五）'),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TpHorizontalSelector<int>>(
            find.byKey(const ValueKey('trip-timeline-view-day-selector')),
          )
          .value,
      2,
    );
  });

  testWidgets('entry tile 不因 master.type 恢復三色圓點', (tester) async {
    await _pumpTimeline(tester);

    expect(_entryDotColor(tester, 11), TpSystemColorsLight.tint);
    expect(_entryDotColor(tester, 12), TpSystemColorsLight.tint);

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    expect(_entryDotColor(tester, 21), TpSystemColorsLight.tint);
  });

  testWidgets('travel pill 使用出發 entry 的 travel 顯示各相鄰路段', (tester) async {
    await _pumpTimeline(
      tester,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          version: 1,
        ),
        TripSegment(
          id: 51,
          fromEntryId: 12,
          toEntryId: 13,
          mode: 'walking',
          version: 1,
        ),
        TripSegment(
          id: 52,
          fromEntryId: 13,
          toEntryId: 14,
          mode: 'driving',
          version: 1,
        ),
        TripSegment(
          id: 53,
          fromEntryId: 21,
          toEntryId: 22,
          mode: 'transit',
          submode: 'monorail',
          version: 1,
        ),
      ],
    );

    expect(find.text('15 分鐘'), findsOneWidget);
    expect(find.text('10 分鐘'), findsOneWidget);
    expect(find.text('8 分鐘'), findsOneWidget);
    expect(find.byIcon(Icons.directions_car), findsNWidgets(2));
    expect(find.byIcon(Icons.directions_walk), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    expect(find.textContaining('20 分鐘'), findsOneWidget);
  });

  testWidgets('stale travel segment 顯示重算中並隱藏舊分鐘數', (tester) async {
    final repo = _MockTripRepository();
    const staleTripId = 'trip-stale-segment';
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());

    await _pumpTimeline(
      tester,
      repo: repo,
      tripId: staleTripId,
      trips: [TripSummary(tripId: staleTripId, name: '沖繩', role: 'owner')],
      fetchDays: () => _computableTravelGapDays,
      segments: [
        TripSegment.fromJson({
          'id': 50,
          'fromEntryId': 11,
          'toEntryId': 12,
          'mode': 'driving',
          'min': 15,
          'distanceM': 11000,
          'version': 1,
          'computedAt': null,
        }),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('車程重新計算中'), findsOneWidget);
    expect(find.text('15 分鐘'), findsNothing);
    verify(() => repo.recomputeTravel(tripId: staleTripId, day: '1')).called(1);
  });

  testWidgets('stale travel segment 缺座標 → 顯示無法計算', (tester) async {
    await _pumpTimeline(
      tester,
      fetchDays: () => const [
        TripDay(
          id: 1,
          dayNum: 1,
          title: '北部海岸線',
          version: 1,
          timeline: [
            TimelineEntry(
              id: 11,
              sortOrder: 0,
              startTime: '09:00',
              title: '美麗海水族館',
              version: 1,
              travel: Travel(type: 'car', min: 15),
              master: EntryPoiInfo(
                poiId: 101,
                name: '沖繩美麗海水族館',
                lat: 26.6942,
                lng: 127.8778,
                type: 'attraction',
              ),
            ),
            TimelineEntry(
              id: 12,
              sortOrder: 1,
              startTime: '12:30',
              title: '海人食堂',
              version: 1,
              master: EntryPoiInfo(
                poiId: 102,
                name: '海人食堂',
                type: 'restaurant',
              ),
            ),
          ],
        ),
      ],
      segments: [
        TripSegment.fromJson({
          'id': 50,
          'fromEntryId': 11,
          'toEntryId': 12,
          'mode': 'driving',
          'min': 15,
          'distanceM': 11000,
          'version': 1,
          'computedAt': null,
        }),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('缺座標，無法計算車程'), findsOneWidget);
    expect(find.text('車程重新計算中'), findsNothing);
    expect(find.text('15 分鐘'), findsNothing);
  });

  testWidgets('缺座標時不會嘗試重算,重算 stub 丟例外也照樣顯示缺座標', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenThrow(Exception('recompute failed'));
    await _pumpTimeline(
      tester,
      repo: repo,
      fetchDays: () => const [
        TripDay(
          id: 1,
          dayNum: 1,
          title: '北部海岸線',
          version: 1,
          timeline: [
            TimelineEntry(
              id: 11,
              sortOrder: 0,
              startTime: '09:00',
              title: '美麗海水族館',
              version: 1,
              travel: Travel(type: 'car', min: 15),
              master: EntryPoiInfo(
                poiId: 101,
                name: '沖繩美麗海水族館',
                lat: 26.6942,
                lng: 127.8778,
                type: 'attraction',
              ),
            ),
            TimelineEntry(
              id: 12,
              sortOrder: 1,
              startTime: '12:30',
              title: '海人食堂',
              version: 1,
              master: EntryPoiInfo(
                poiId: 102,
                name: '海人食堂',
                type: 'restaurant',
              ),
            ),
          ],
        ),
      ],
      segments: [
        TripSegment.fromJson({
          'id': 50,
          'fromEntryId': 11,
          'toEntryId': 12,
          'mode': 'driving',
          'min': 15,
          'distanceM': 11000,
          'version': 1,
          'computedAt': null,
        }),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('缺座標，無法計算車程'), findsOneWidget);
    expect(find.text('車程待更新'), findsNothing);
    verifyNever(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    );
  });

  testWidgets('缺 travel segment 且兩端有座標 → 自動重算該日', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());

    await _pumpTimeline(
      tester,
      repo: repo,
      trips: [TripSummary(tripId: _tripId, name: '沖繩', role: 'owner')],
      fetchDays: () => _computableTravelGapDays,
    );
    await tester.pump();

    expect(find.text('車程重新計算中'), findsOneWidget);
    expect(find.text('15 分鐘'), findsNothing);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '1')).called(1);
  });

  for (final (name, trips) in [
    ('檢視成員', const [TripSummary(tripId: _tripId, name: '沖繩', role: 'viewer')]),
    ('還不知道自己的角色', const <TripSummary>[]),
  ]) {
    testWidgets('$name開啟行程不送出交通重算，缺的車程標示待更新', (tester) async {
      final repo = _MockTripRepository();
      when(
        () => repo.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: any(named: 'day'),
        ),
      ).thenAnswer((_) async => const RecomputeTravelStats());

      await _pumpTimeline(
        tester,
        repo: repo,
        trips: trips,
        fetchDays: () => _computableTravelGapDays,
      );
      await tester.pumpAndSettle();

      expect(find.text('車程待更新'), findsOneWidget);
      expect(find.text('車程重新計算中'), findsNothing);
      verifyNever(
        () => repo.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: any(named: 'day'),
        ),
      );
    });
  }

  testWidgets('自動重算未回來就離開行程頁 → 不得因 use-after-dispose 崩潰', (tester) async {
    // build() 會 unawaited(_recomputeDay(auto: true))。網路回來前使用者離開,
    // _DaySection 已 unmount,await 之後的 ref.invalidate 會擲 StateError ——
    // 而 StateError 不是 Exception 子類,`on Exception` 攔不到 → 未捕捉例外 → 崩潰。
    // 自成一個 tripId:`_requestedTravelGapRecomputes` 是 module-level static
    // Set 且跨測試不重置,沿用 _tripId 會被前面的自動重算測試佔掉 key 而提早返回
    // (既有的 stalled 測試也是這樣各自獨立)。
    const tripId = 'trip-recompute-unmount';
    final repo = _MockTripRepository();
    final pendingRecompute = Completer<RecomputeTravelStats>();
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) => pendingRecompute.future);

    await _pumpTimeline(
      tester,
      repo: repo,
      tripId: tripId,
      trips: [TripSummary(tripId: tripId, name: '沖繩', role: 'owner')],
      fetchDays: () => _computableTravelGapDays,
    );
    await tester.pump();
    verify(() => repo.recomputeTravel(tripId: tripId, day: '1')).called(1);

    // 使用者在回應抵達前離開 → 整個 section 連同 ref 一起 unmount。
    await tester.pumpWidget(const SizedBox.shrink());

    // 網路這時才回來。
    pendingRecompute.complete(const RecomputeTravelStats());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('自動重算 travel segment 失敗 → 顯示車程待更新', (tester) async {
    final repo = _MockTripRepository();
    const tripId = 'trip-recompute-stalled';
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenThrow(Exception('recompute failed'));

    await _pumpTimeline(
      tester,
      repo: repo,
      tripId: tripId,
      trips: [TripSummary(tripId: tripId, name: '沖繩', role: 'owner')],
      fetchDays: () => _computableTravelGapDays,
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('車程待更新'), findsOneWidget);
    expect(find.text('車程重新計算中'), findsNothing);
    verify(() => repo.recomputeTravel(tripId: tripId, day: '1')).called(1);
  });

  testWidgets('缺 travel segment 但缺座標 → 不自動重算', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());

    await _pumpTimeline(
      tester,
      repo: repo,
      fetchDays: () => const [
        TripDay(
          id: 1,
          dayNum: 1,
          title: '北部海岸線',
          version: 1,
          timeline: [
            TimelineEntry(
              id: 11,
              sortOrder: 0,
              startTime: '09:00',
              title: '美麗海水族館',
              version: 1,
              travel: Travel(type: 'car', min: 15),
              master: EntryPoiInfo(
                poiId: 101,
                name: '沖繩美麗海水族館',
                lat: 26.6942,
                lng: 127.8778,
                type: 'attraction',
              ),
            ),
            TimelineEntry(
              id: 12,
              sortOrder: 1,
              startTime: '12:30',
              title: '海人食堂',
              version: 1,
              master: EntryPoiInfo(
                poiId: 102,
                name: '海人食堂',
                type: 'restaurant',
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pump();

    expect(find.text('缺座標，無法計算車程'), findsOneWidget);
    expect(find.text('15 分鐘'), findsNothing);
    verifyNever(
      () => repo.recomputeTravel(
        tripId: _tripId,
        day: any(named: 'day'),
      ),
    );
  });

  testWidgets('行程每日不顯示天氣內容', (tester) async {
    await _pumpTimeline(tester);

    expect(find.text('天氣示意'), findsNothing);
    expect(find.text('逐時預報'), findsNothing);
  });

  testWidgets('itinerary uses one pinned Sliver selector without overview', (
    tester,
  ) async {
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();

    final timelineScroll = find.byKey(const ValueKey('trip-timeline-scroll'));
    expect(timelineScroll, findsOneWidget);
    expect(tester.widget(timelineScroll), isA<CustomScrollView>());
    expect(tester.getTopLeft(timelineScroll).dy, 0);
    expect(find.byType(PageView), findsNothing);
    expect(
      find.byKey(const ValueKey('trip-timeline-day-overview')),
      findsNothing,
    );

    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    await tester.drag(timelineScroll, const Offset(0, -500));
    await tester.pumpAndSettle();
    final pinnedTop = tester.getTopLeft(selector).dy;
    await tester.drag(timelineScroll, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(selector).dy, closeTo(pinnedTop, 0.5));
  });

  group('品牌 hero（#1881）', () {
    const heroTrip = Trip(
      id: _tripId,
      name: '沖繩自駕 2026',
      title: '沖繩自駕五日',
      countries: 'JP',
      startDate: '2026-07-01',
      endDate: '2026-07-05',
      memberCount: 4,
      destinations: [TripDestination(name: '沖繩')],
    );
    final hero = find.byType(TpBrandHero);
    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final scroll = find.byKey(const ValueKey('trip-timeline-scroll'));

    testWidgets('行程頁最上方是 hero：目的地、行程名稱、日期與旅伴、三個統計，Day 列接在下方', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();

      expect(find.descendant(of: scroll, matching: hero), findsOneWidget);
      expect(
        find.descendant(of: hero, matching: find.text('沖繩 · 日本')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('沖繩自駕五日')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('7/1（三）– 7/5（日）· 4 位旅伴')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('停留點 6'), findsOneWidget);
      expect(find.bySemanticsLabel('已記帳 —'), findsOneWidget);
      expect(find.bySemanticsLabel('出發倒數 12 天'), findsOneWidget);
      expect(
        tester.getRect(hero).top,
        greaterThanOrEqualTo(TpRootGeometry.headerBottom(tester.element(hero))),
      );
      expect(
        tester.getRect(hero).bottom,
        lessThanOrEqualTo(tester.getRect(selector).top),
      );
      semantics.dispose();
    });

    testWidgets('hero 就是頁面標題：在畫面上時標題列不重複行程名稱，捲走後才出現 inline 標題', (tester) async {
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('tp-root-glass-header'));
      final inlineTitle = find.descendant(
        of: header,
        matching: find.byKey(const ValueKey('trip-timeline-trip-picker')),
      );

      expect(inlineTitle, findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('trip-timeline-back')),
          matching: find.byType(GlassButton),
        ),
        findsOneWidget,
        reason: '返回 chevron 自成一組玻璃',
      );

      await tester.drag(scroll, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(inlineTitle, findsOneWidget);
    });

    final heroSwitch = find.descendant(
      of: hero,
      matching: find.byKey(const ValueKey('trip-hero-switch')),
    );
    const twoTrips = [
      TripSummary(tripId: _tripId, name: 'okinawa', title: '沖繩自駕五日'),
      TripSummary(tripId: 'tokyo', name: 'tokyo', title: '東京週末'),
    ];

    testWidgets('hero 行程名稱旁有切換行程鈕：不用捲走 hero 就能切換行程', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        trips: twoTrips,
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();

      expect(heroSwitch, findsOneWidget);
      final title = find.descendant(of: hero, matching: find.text('沖繩自駕五日'));
      expect(
        tester.getCenter(heroSwitch).dy,
        closeTo(tester.getCenter(title).dy, 8),
      );
      expect(
        tester.getRect(heroSwitch).left,
        greaterThanOrEqualTo(tester.getRect(title).right),
      );
      expect(tester.getSize(heroSwitch).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(heroSwitch).height, greaterThanOrEqualTo(44));
      final node = tester.getSemantics(heroSwitch);
      expect(node.label, '目前行程');
      expect(node.value, '沖繩自駕五日');
      expect(node.hint, '點兩下切換行程');
      expect(node.flagsCollection.isButton, isTrue);

      await tester.tap(heroSwitch);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-picker-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('trip-picker-item-tokyo')));
      await tester.pumpAndSettle();
      expect(
        GoRouter.of(
          tester.element(find.byType(TripTimelineScreen)),
        ).routerDelegate.currentConfiguration.uri.path,
        '/trips/tokyo',
      );
      semantics.dispose();
    });

    testWidgets('每天的停留點數只在每日色卡出現一次，時間軸上方不重複', (tester) async {
      await _pumpTimeline(tester, fetchTrip: () => heroTrip);
      await tester.pumpAndSettle();

      final dayOne = find.byKey(const ValueKey('day-section-1'));
      expect(
        find.descendant(of: dayOne, matching: find.textContaining('個停留點')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('day-card-1')),
          matching: find.textContaining('4 個停留點'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('只有一個行程時 hero 不放切換行程鈕', (tester) async {
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        trips: twoTrips.take(1).toList(),
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: hero, matching: find.text('沖繩自駕五日')),
        findsOneWidget,
      );
      expect(heroSwitch, findsNothing);
    });

    testWidgets('短行程捲不到 hero 以下時，標題列也不重複行程名稱與切換鈕', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        fetchDays: () => [
          TripDay(
            id: 1,
            dayNum: 1,
            date: '2026-07-01',
            version: 1,
            timeline: _fakeDays.first.timeline.take(1).toList(),
          ),
        ],
        trips: twoTrips,
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();
      await tester.drag(scroll, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(hero).bottom,
        greaterThan(
          tester
              .getRect(find.byKey(const ValueKey('tp-root-glass-header')))
              .bottom,
        ),
        reason: '內容短到 hero 捲不到標題列底下',
      );

      final header = find.byKey(const ValueKey('tp-root-glass-header'));
      expect(
        find.descendant(
          of: header,
          matching: find.byKey(const ValueKey('trip-timeline-trip-picker')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: header, matching: find.text('沖繩自駕五日')),
        findsNothing,
      );
      expect(heroSwitch.hitTestable(), findsOneWidget);
    });

    testWidgets('已記帳顯示這趟的支出合計', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 19, 3),
        ledger: ExpenseLedger.fromJson({
          'tripId': _tripId,
          'settings': {
            'tripId': _tripId,
            'homeCurrency': 'TWD',
            'travelCurrencies': ['JPY'],
          },
          'expenses': [
            {'id': 'a', 'currency': 'JPY', 'amount': 40000, 'payerId': 'm1'},
            {'id': 'b', 'currency': 'JPY', 'amount': 2300, 'payerId': 'm1'},
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('已記帳 ¥42,300'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('最大字級時統計格各佔整列、標籤與數值同一行，Day 1 仍在首屏', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpTimeline(tester, textScaler: const TextScaler.linear(3.2));
      await tester.pumpAndSettle();

      final heroRect = tester.getRect(hero);
      for (final (label, value) in [('停留點', '6'), ('已記帳', '—')]) {
        final cell = find.byKey(ValueKey('tp-brand-hero-stat-$label'));
        final rect = tester.getRect(cell);
        expect(rect.left, closeTo(heroRect.left + 20, 0.1));
        expect(rect.right, closeTo(heroRect.right - 20, 0.1));
        expect(
          tester
              .getRect(find.descendant(of: cell, matching: find.text(value)))
              .center
              .dy,
          closeTo(
            tester
                .getRect(find.descendant(of: cell, matching: find.text(label)))
                .center
                .dy,
            0.1,
          ),
        );
      }
      expect(
        tester.getRect(find.byKey(const ValueKey('day-section-1'))).top,
        lessThan(844),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('320pt 與最大字級時已記帳金額維持一行，往下捲看得到 Day 1', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpTimeline(
        tester,
        textScaler: const TextScaler.linear(3.2),
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 19, 3),
        ledger: ExpenseLedger.fromJson({
          'tripId': _tripId,
          'settings': {
            'tripId': _tripId,
            'homeCurrency': 'TWD',
            'travelCurrencies': ['JPY'],
          },
          'expenses': [
            {'id': 'a', 'currency': 'JPY', 'amount': 42300, 'payerId': 'm1'},
          ],
        }),
      );
      await tester.pumpAndSettle();
      final amount = tester.renderObject<RenderParagraph>(
        find.descendant(of: hero, matching: find.text('¥42,300')),
      );
      final size = amount.textScaler.scale(20);
      expect(amount.size.height, closeTo(size * 25 / 20, 1));
      expect(size, greaterThanOrEqualTo(20));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('day-section-1')),
        200,
        scrollable: find
            .descendant(of: scroll, matching: find.byType(Scrollable))
            .first,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('帳本載入中已記帳顯示 —，不先顯示 0', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 19, 3),
        ledgerStream: const Stream.empty(),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('已記帳 —'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('倒數依行程時區：台北 6/30 深夜在東京已是出發當天', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 6, 30, 15, 30),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('行程中 第 1 天'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('行程結束後顯示已結束，不是負數', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        now: DateTime.utc(2026, 7, 10),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('行程 已結束'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('行程頁 Day 列選中是淡柔褐底加柔褐前景（對齊原型與 Web）', (tester) async {
      await _pumpTimeline(tester, fetchTrip: () => heroTrip);
      await tester.pumpAndSettle();
      final control = tester.widget<GlassSegmentedControl>(
        find.descendant(
          of: selector,
          matching: find.byType(GlassSegmentedControl),
        ),
      );
      final scheme = AppTheme.light().colorScheme;
      expect(control.indicatorColor, scheme.primaryContainer);
      expect(
        tester
            .widget<Text>(
              find.descendant(of: selector, matching: find.text('Day 1')),
            )
            .style
            ?.color,
        scheme.primary,
      );
    });

    testWidgets('往下捲 hero 捲走，Day 列置頂在標題列下方', (tester) async {
      await _pumpTimeline(
        tester,
        fetchTrip: () => heroTrip,
        fetchDays: _scrollSpyDays,
        now: DateTime.utc(2026, 6, 19, 3),
      );
      await tester.pumpAndSettle();
      final headerBottom = TpRootGeometry.headerBottom(tester.element(scroll));
      await tester.drag(scroll, const Offset(0, -800));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(selector).dy,
        closeTo(headerBottom + TpSpacing.s2, 0.5),
      );
      final heroRect = hero.evaluate().isEmpty ? null : tester.getRect(hero);
      expect(heroRect == null || heroRect.bottom <= headerBottom, isTrue);
    });
  });

  testWidgets('Day selector 後方以 hard 遮蔽帶蓋到 selector 下緣，捲過的卡片不與 Day 字樣疊字', (
    tester,
  ) async {
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();

    final selectorFinder = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final selector = tester.getRect(selectorFinder);
    final bandFinder = find.byKey(
      const ValueKey('trip-timeline-day-selector-band'),
    );
    final band = tester.getRect(bandFinder);
    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(band.top, 0);
    expect(band.left, 0);
    expect(band.width, screenWidth);
    expect(band.bottom, greaterThanOrEqualTo(selector.bottom));
    expect(
      band.bottom,
      lessThanOrEqualTo(selector.bottom + TpSpacing.s4 + 0.5),
    );

    final accessory = tester.widget<TpRootPinnedAccessoryBand>(bandFinder);
    expect(band.top + accessory.accessoryBottom, closeTo(selector.bottom, 0.5));
    final blur = tester.widget<ProgressiveBlur>(
      find.descendant(of: bandFinder, matching: find.byType(ProgressiveBlur)),
    );
    expect(blur.maxSigma, TpRootBandMaterial.maxSigma);
    expect(blur.falloff, TpRootBandMaterial.falloff);
    expect(TpRootBandMaterial.maxSigma, 24);
    expect(TpRootBandMaterial.falloff, 0.6);

    final track = tester.widget<GlassSegmentedControl>(
      find.descendant(
        of: selectorFinder,
        matching: find.byType(GlassSegmentedControl),
      ),
    );
    expect(track.backgroundColor, isNotNull);
    expect(track.backgroundColor!.a, closeTo(0.9, 0.01));
  });

  testWidgets(
    'vertical scroll updates Day selection and tapping Day scrolls back',
    (tester) async {
      await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('day-section-2')),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('trip-timeline-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();

      var selector = tester.widget<TpHorizontalSelector<int>>(
        find.byKey(const ValueKey('trip-timeline-view-day-selector')),
      );
      expect(selector.value, 2);

      await tester.tap(find.byKey(const ValueKey('day-pill-1')));
      await tester.pumpAndSettle();
      selector = tester.widget<TpHorizontalSelector<int>>(
        find.byKey(const ValueKey('trip-timeline-view-day-selector')),
      );
      expect(selector.value, 1);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('day-section-1'))).dy,
        greaterThanOrEqualTo(
          tester
                  .getBottomLeft(
                    find.byKey(
                      const ValueKey('trip-timeline-view-day-selector'),
                    ),
                  )
                  .dy -
              1,
        ),
      );
    },
  );

  testWidgets('捲到 Day 2 時 Day 列選中與螢幕閱讀器的「已選取」跟著切換', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();
    bool selected(int day) =>
        tester
            .getSemantics(find.bySemanticsLabel('第 $day 天，共 2 天'))
            .flagsCollection
            .isSelected ==
        Tristate.isTrue;
    expect(selected(1), isTrue);
    expect(selected(2), isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('day-card-2')),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('trip-timeline-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    expect(selected(1), isFalse);
    expect(selected(2), isTrue);
    semantics.dispose();
  });

  testWidgets('點 Day 跳到該天，色卡頂端接在 Day 列下緣、不被遮住', (tester) async {
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();
    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byKey(const ValueKey('day-card-2')));
    final selectorBottom = tester.getRect(selector).bottom;
    expect(card.top, greaterThanOrEqualTo(selectorBottom - 0.5));
    expect(card.top, lessThanOrEqualTo(selectorBottom + TpSpacing.s4 + 0.5));
    expect(tester.widget<TpHorizontalSelector<int>>(selector).value, 2);
  });

  testWidgets('再次點選目前 Day 會從日內中段回到當日開頭', (tester) async {
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();
    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final section = find.byKey(const ValueKey('day-section-1'));
    final initialTop = tester.getTopLeft(section).dy;
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TpHorizontalSelector<int>>(selector).value, 1);
    expect(tester.getTopLeft(section).dy, lessThan(initialTop - 100));
    await tester.tap(find.byKey(const ValueKey('day-pill-1')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(section).dy,
      greaterThanOrEqualTo(tester.getRect(selector).bottom - 1),
    );
    await tester.drag(
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(section).dy, lessThan(initialTop - 100));
    final dayNode = tester.getSemantics(find.bySemanticsLabel('第 1 天，共 2 天'));
    dayNode.owner!.performAction(
      dayNode.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: '重新選取目前範圍'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(section).dy,
      greaterThanOrEqualTo(tester.getRect(selector).bottom - 1),
    );
  });

  testWidgets('Day selector 支援左右方向鍵切換目前行程日', (tester) async {
    await _pumpTimeline(tester, fetchDays: _scrollSpyDays);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('day-pill-1')));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    var selector = tester.widget<TpHorizontalSelector<int>>(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
    );
    expect(selector.value, 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    selector = tester.widget<TpHorizontalSelector<int>>(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
    );
    expect(selector.value, 1);
  });

  testWidgets('Day selector 以總天數與已選取狀態提供語意', (tester) async {
    await _pumpTimeline(tester);
    await tester.pumpAndSettle();

    final selected = tester
        .getSemantics(find.bySemanticsLabel('第 1 天，共 2 天'))
        .getSemanticsData();

    expect(selected.label, '第 1 天，共 2 天');
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('窄螢幕 Day selector 露出下一項並將指定 Day 置中', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _pumpTimeline(tester, fetchDays: _selectorDays, initialDayNum: 5);
    await tester.pumpAndSettle();

    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final selected = find.byKey(const ValueKey('day-pill-5'));
    expect(
      tester.getCenter(selected).dx,
      closeTo(tester.getCenter(selector).dx, 1),
    );

    await _pumpTimeline(tester, fetchDays: _selectorDays, initialDayNum: 1);
    await tester.pumpAndSettle();
    final firstSelector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final nextEdge = tester.getRect(find.byKey(const ValueKey('day-pill-4')));
    final selectorEdge = tester.getRect(firstSelector);
    expect(nextEdge.left, lessThan(selectorEdge.right));
    expect(nextEdge.right, greaterThan(selectorEdge.right));
  });

  testWidgets('3.2 倍輔助文字下 Day selector 與固定 header 隨內容增高', (tester) async {
    await _pumpTimeline(tester, textScaler: const TextScaler.linear(3.2));
    await tester.pumpAndSettle();

    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    final selectorRect = tester.getRect(selector);
    final selectedLabelRect = tester.getRect(
      find.descendant(of: selector, matching: find.text('Day 1')),
    );

    expect(tester.takeException(), isNull);
    expect(selectorRect.height, greaterThan(TpSpacing.tapMin));
    expect(selectedLabelRect.top, greaterThanOrEqualTo(selectorRect.top));
    expect(selectedLabelRect.bottom, lessThanOrEqualTo(selectorRect.bottom));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('day-section-1'))).dy,
      greaterThanOrEqualTo(selectorRect.bottom - 1),
    );
  });

  testWidgets('水平拖曳只瀏覽 Day，點選才變更目前行程日', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpTimeline(tester, fetchDays: _selectorDays);
    await tester.pumpAndSettle();

    final selectorFinder = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    await tester.drag(selectorFinder, const Offset(-180, 0));
    await tester.pumpAndSettle();

    var selector = tester.widget<TpHorizontalSelector<int>>(selectorFinder);
    expect(selector.value, 1);

    await tester.tap(find.byKey(const ValueKey('day-pill-4')));
    await tester.pumpAndSettle();
    selector = tester.widget<TpHorizontalSelector<int>>(selectorFinder);
    expect(selector.value, 4);
  });

  testWidgets('Reduce Motion 直接切換 Day，不建立零秒捲動動畫', (tester) async {
    await _pumpTimeline(
      tester,
      fetchDays: _scrollSpyDays,
      disableAnimations: true,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<TpHorizontalSelector<int>>(
            find.byKey(const ValueKey('trip-timeline-view-day-selector')),
          )
          .value,
      2,
    );
    // 套件置中延遲尚未到期；排空延遲，避免測試結束時留下 timer。
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce Motion 在窄螢幕直接定位遠距 Day selector', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _pumpTimeline(
      tester,
      fetchDays: _selectorDays,
      initialDayNum: 5,
      disableAnimations: true,
    );
    await tester.pumpAndSettle();

    final selector = find.byKey(
      const ValueKey('trip-timeline-view-day-selector'),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getCenter(find.byKey(const ValueKey('day-pill-5'))).dx,
      closeTo(tester.getCenter(selector).dx, 1),
    );
  });

  testWidgets('指定 initialDayNum：初始啟用該日 pill', (tester) async {
    await _pumpTimeline(tester, initialDayNum: 2);
    await tester.pumpAndSettle();

    final selected = tester
        .getSemantics(find.bySemanticsLabel('第 2 天，共 2 天'))
        .getSemanticsData();
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.label, '第 2 天，共 2 天');
  });

  testWidgets('無效 day deep link fallback 後共用選取日為實際 Day 1', (tester) async {
    await _pumpTimeline(tester, initialDayNum: 99);
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 1);
    expect(_sharedDayNum(tester), 1);
  });

  testWidgets('指定 initialEntryId：初始聚焦該停留點卡片', (tester) async {
    await _pumpTimeline(tester, initialEntryId: 22);
    await tester.pumpAndSettle();

    final focusedCard = tester.widget<Container>(
      find.byKey(const ValueKey('entry-card-22')),
    );
    final decoration = focusedCard.decoration! as BoxDecoration;
    final border = decoration.border! as Border;

    expect(border.top.color, AppTheme.light().colorScheme.tintFill);
    expect(border.top.width, 2);
  });

  testWidgets('entry deep link 聚焦後共用選取日為 entry 所在 Day', (tester) async {
    await _pumpTimeline(tester, initialEntryId: 22);
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 2);
    expect(_sharedDayNum(tester), 2);
  });

  testWidgets('days refresh preserves current scroll offset', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await _pumpTimeline(tester, daysStream: days.stream);

    days.add(_longDays('before'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('景點 before-29'),
      find.byKey(const ValueKey('trip-timeline-scroll')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    final daySection = find.byKey(const ValueKey('day-section-1'));
    final before = tester.getTopLeft(daySection).dy;
    expect(before, lessThan(0));

    days.add(_longDays('after'));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(daySection).dy, before);
  });

  testWidgets('days refresh 移除目前 Day 時同步 selector 與共用選取日', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await _pumpTimeline(tester, daysStream: days.stream);

    days.add(_fakeDays);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-pill-2')));
    await tester.pumpAndSettle();

    days.add([_fakeDays.first]);
    await tester.pumpAndSettle();

    expect(_selectorDayNum(tester), 1);
    expect(_sharedDayNum(tester), 1);
  });

  testWidgets('loading 顯示 skeleton 條列', (tester) async {
    final neverCompletes = Completer<List<TripDay>>();
    await _pumpTimeline(tester, fetchDays: () => neverCompletes.future);

    expect(find.byKey(const ValueKey('timeline-skeleton')), findsOneWidget);
    final semantics = tester
        .getSemantics(find.byKey(const ValueKey('timeline-loading-state')))
        .getSemanticsData();
    expect(semantics.label, '正在載入行程時間軸');
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
  });

  testWidgets('detail 載入中仍以目前行程摘要顯示 selector title', (tester) async {
    final neverCompletes = Completer<Trip>();
    await _pumpTimeline(
      tester,
      fetchTrip: () => neverCompletes.future,
      trips: const [
        TripSummary(tripId: _tripId, name: 'okinawa', title: '沖繩摘要名稱'),
      ],
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-timeline-trip-picker')),
        matching: find.text('沖繩摘要名稱'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('detail 沒有 title 時不以 slug 覆蓋摘要顯示名稱', (tester) async {
    await _pumpTimeline(
      tester,
      fetchTrip: () => const Trip(id: _tripId, name: 'okinawa'),
      trips: const [
        TripSummary(tripId: _tripId, name: 'okinawa', title: '沖繩摘要名稱'),
      ],
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(TpBrandHero),
        matching: find.text('沖繩摘要名稱'),
      ),
      findsOneWidget,
    );
    expect(find.text('okinawa'), findsNothing);
  });

  testWidgets('error 顯示重試按鈕，點擊後重新載入', (tester) async {
    var fetchDaysAttempts = 0;
    await _pumpTimeline(
      tester,
      fetchDays: () {
        fetchDaysAttempts++;
        if (fetchDaysAttempts == 1) {
          throw Exception('network down');
        }
        return _fakeDays;
      },
    );

    expect(find.text('重試'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('timeline-error-state')))
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.text('4/23（四）'), findsOneWidget);
    expect(fetchDaysAttempts, 2);
  });

  testWidgets('點 entry tile 展開備選景點，不直接開啟編輯', (tester) async {
    await _pumpTimeline(tester);
    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsOneWidget);
    expect(find.text('尚無備選景點'), findsOneWidget);
    expect(find.text('編輯停留點'), findsNothing);

    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsNothing);
  });

  testWidgets('多張停留點卡片各自獨立展開，不互相收合', (tester) async {
    const detailedDays = [
      TripDay(
        id: 1,
        dayNum: 1,
        version: 1,
        timeline: [
          TimelineEntry(
            id: 11,
            sortOrder: 0,
            version: 1,
            title: '美麗海水族館',
            description: '黑潮之海旁集合',
          ),
          TimelineEntry(
            id: 12,
            sortOrder: 1,
            version: 1,
            title: '海人食堂',
            description: '海葡萄丼要先預訂',
          ),
        ],
      ),
    ];
    await _pumpTimeline(tester, fetchDays: () => detailedDays);

    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.text('黑潮之海旁集合'), findsOneWidget);

    await tester.ensureVisible(find.text('海人食堂'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('海人食堂'));
    await tester.pumpAndSettle();
    expect(find.text('海葡萄丼要先預訂'), findsOneWidget);
    expect(find.text('黑潮之海旁集合'), findsOneWidget, reason: '展開第二張不該收掉第一張');

    await tester.ensureVisible(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.text('黑潮之海旁集合'), findsNothing);
    expect(find.text('海葡萄丼要先預訂'), findsOneWidget, reason: '收合第一張不影響第二張');
  });

  testWidgets('時間軸資料刷新保留已展開的停留點', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await _pumpTimeline(tester, daysStream: days.stream);

    days.add(_fakeDays);
    await tester.pumpAndSettle();
    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsOneWidget);

    days.add(List<TripDay>.from(_fakeDays));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('entry-alternates-11')), findsOneWidget);
  });

  testWidgets('展開備選後可設為正選並重算當日交通', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.setEntryMaster(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    const alternateDays = [
      TripDay(
        id: 1,
        dayNum: 1,
        version: 1,
        timeline: [
          TimelineEntry(
            id: 11,
            sortOrder: 0,
            title: '美麗海水族館',
            version: 1,
            entryPoisVersion: '4',
            master: EntryPoiInfo(poiId: 101, name: '目前景點'),
            alternates: [EntryPoiInfo(poiId: 102, name: '備選景點')],
          ),
        ],
      ),
    ];
    await _pumpTimeline(tester, repo: repo, fetchDays: () => alternateDays);

    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    final setMaster = find.byKey(const ValueKey('alternate-set-master-102'));
    await tester.ensureVisible(setMaster);
    await tester.pumpAndSettle();
    await tester.tap(setMaster);
    // 確認期間該列顯示忙碌 spinner(永遠在轉),不能 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 與 POI 畫面同一套政策:設為正選一律先確認。
    expect(find.text('設為正選？'), findsOneWidget);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '設為正選'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    verify(
      () => repo.setEntryMaster(
        tripId: _tripId,
        entryId: 11,
        poiId: 102,
        entryPoisVersion: '4',
      ),
    ).called(1);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '1')).called(1);
  });

  testWidgets('停留點「⋯」的項目、順序與分組，編輯使用短任務表單 sheet', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpTimeline(tester);
    // 停留點卡上的「⋯」：不套玻璃、44×44、獨立的「停留點操作」按鈕語意。
    final more = find.byKey(const ValueKey('entry-more-11'));
    final moreSize = tester.getSize(more);
    expect(moreSize.width, greaterThanOrEqualTo(44));
    expect(moreSize.height, greaterThanOrEqualTo(44));
    expect(
      find.descendant(of: more, matching: find.byType(GlassButton)),
      findsNothing,
      reason: '內容卡上的入口不疊玻璃',
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('停留點操作').first)
          .getSemanticsData()
          .flagsCollection
          .isButton,
      isTrue,
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsNothing);

    expect(openMenuEntries(tester), _entryMenu);
    semantics.dispose();

    await tester.tap(find.byKey(const ValueKey('entry-edit-11')));
    await tester.pumpAndSettle();
    expect(find.text('編輯停留點'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-edit-submit')), findsOneWidget);
    expect(find.byTooltip('取消'), findsOneWidget);
    expect(find.text('entry-edit-11'), findsNothing);
  });

  testWidgets('長按停留點只列常用的幾項，每一項都在「⋯」找得到', (tester) async {
    await _pumpTimeline(tester);

    await tester.longPress(find.text('美麗海水族館'));
    await tester.pumpAndSettle();

    final held = openMenuEntries(tester);
    expect(held, ['×在地圖開啟', '｜', '編輯停留點', '移到其他天', '｜', '刪除停留點']);
    expect(_entryMenu, containsAll(held));
    // 長按只叫選單，不順手把卡片展開。
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('entry-edit-11')));
    await tester.pumpAndSettle();
    expect(find.text('編輯停留點'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-edit-submit')), findsOneWidget);
  });

  testWidgets('檢視成員的停留點選單只有在地圖開啟，行程選單沒有編輯類項目', (tester) async {
    await _pumpTimeline(
      tester,
      fetchDays: () => _computableTravelGapDays,
      trips: const [TripSummary(tripId: _tripId, name: '沖繩', role: 'viewer')],
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    expect(openMenuEntries(tester), ['在地圖開啟']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.longPress(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(openMenuEntries(tester), ['在地圖開啟']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();
    expect(openMenuEntries(tester), [
      '共編',
      '健檢',
      '｜',
      '行程筆記',
      '｜',
      '列印',
      '下載 PDF',
      '匯出 JSON',
    ]);
  });

  testWidgets('行程詳情的「⋯」：項目、順序與分組，擁有者也沒有刪除', (tester) async {
    await _pumpTimeline(
      tester,
      trips: const [TripSummary(tripId: _tripId, name: '沖繩', role: 'owner')],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
    await tester.pumpAndSettle();
    expect(openMenuEntries(tester), [
      '分享',
      '共編',
      '健檢',
      '｜',
      '編輯行程',
      '調整順序',
      '行程筆記',
      '｜',
      '列印',
      '下載 PDF',
      '匯出 JSON',
      '異動紀錄',
      '｜',
      '歸檔',
    ]);
  });

  testWidgets('在地圖開啟：帶著停留點進地圖；沒有位置時變淡並說明', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpTimeline(tester);
    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('在地圖開啟，這個停留點沒有位置，無法使用'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('entry-open-map-11')));
    await tester.pumpAndSettle();
    expect(find.byType(TripTimelineScreen), findsOneWidget);
    semantics.dispose();

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpTimeline(tester, fetchDays: () => _computableTravelGapDays);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('entry-more-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-more-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-open-map-12')));
    await tester.pumpAndSettle();
    expect(find.text('map-page-$_tripId-null'), findsOneWidget);
    expect(find.text('map-entry-12'), findsOneWidget);
  });

  testWidgets('上移、下移一格：同一天換位置，第一個與最後一個對應的那項變淡', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    Future<List<String>> open(int entryId) async {
      final more = find.byKey(ValueKey('entry-more-$entryId'));
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      return openMenuEntries(tester);
    }

    await _pumpTimeline(tester, repo: repo);
    expect(await open(11), containsAll(['×上移一格', '下移一格']));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await open(14), containsAll(['上移一格', '×下移一格']));

    await tester.tap(find.byKey(const ValueKey('entry-move-up-14')));
    await tester.pumpAndSettle();
    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: [
          (id: 11, sortOrder: 0, dayId: 1),
          (id: 12, sortOrder: 1, dayId: 1),
          (id: 14, sortOrder: 2, dayId: 1),
          (id: 13, sortOrder: 3, dayId: 1),
        ],
      ),
    ).called(1);

    await open(11);
    await tester.tap(find.byKey(const ValueKey('entry-move-down-11')));
    await tester.pumpAndSettle();
    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: any(named: 'updates'),
      ),
    ).called(1);
  });

  testWidgets('長按與 ⋯ 的選單面板落在同一個位置', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpTimeline(tester);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    final byMoreButton = tester.getRect(find.text('在地圖開啟'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('在地圖開啟'), findsNothing);

    await tester.longPress(find.text('美麗海水族館'));
    await tester.pumpAndSettle();

    final byLongPress = tester.getRect(find.text('在地圖開啟'));
    expect((byLongPress.center - byMoreButton.center).distance, lessThan(0.1));
    expect(byLongPress.width, closeTo(byMoreButton.width, 0.1));
    expect(byLongPress.height, closeTo(byMoreButton.height, 0.1));
  });

  testWidgets('讀屏在選單關閉途中長按停留點可重新開啟並停止動畫', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpTimeline(tester);
    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 16));

    final card = tester.getSemantics(
      find.byKey(const ValueKey('timeline-entry-content-11')),
    );
    expect(
      card.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    var ancestor = card;
    while (ancestor.parent != null) {
      ancestor = ancestor.parent!;
    }
    expect(ancestor, same(card.owner!.rootSemanticsNode));
    card.owner!.performAction(card.id, SemanticsAction.longPress);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(find.text('編輯停留點'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('entry-edit-11')));
    await tester.pumpAndSettle();
    expect(find.text('編輯停留點'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('排序編輯模式下長按停留點卡片不叫選單', (tester) async {
    await _pumpTimeline(tester);
    await _enableTimelineEditing(tester);

    await tester.longPress(find.text('美麗海水族館'));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('entry-reorder-'),
      ),
      findsNothing,
    );
    expect(find.text('編輯停留點'), findsNothing);
    expect(find.byKey(const ValueKey('entry-drag-11')), findsOneWidget);
  });

  testWidgets('長按之後點卡片仍然展開備選景點', (tester) async {
    await _pumpTimeline(tester);

    await tester.longPress(find.text('美麗海水族館'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-alternates-11')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('美麗海水族館'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('entry-alternates-11')), findsOneWidget);
  });

  testWidgets('只有一天時移動與複製停用並說明原因', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpTimeline(tester, fetchDays: () => [_fakeDays.first]);
    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();

    for (final action in ['move', 'copy']) {
      final finder = find.byKey(ValueKey('entry-$action-11'));
      expect(
        tester
            .getSemantics(finder)
            .getSemanticsData()
            .flagsCollection
            .isEnabled,
        Tristate.isFalse,
      );
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(find.text('調整順序'), findsOneWidget);
      final label = action == 'move' ? '移到其他天' : '複製到其他天';
      expect(find.bySemanticsLabel('$label，目前行程只有一天，無法使用'), findsOneWidget);
    }
    semantics.dispose();
  });

  testWidgets('移到其他天 開移動視窗，選好按移動才送出一次 batch', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-move-11')));
    await tester.pumpAndSettle();

    expect(find.text('移動停留點'), findsOneWidget);
    await _pickDay2AndSubmit(tester);
    expect(find.text('移動停留點'), findsNothing);

    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 13, sortOrder: 1, dayId: 1),
          (id: 14, sortOrder: 2, dayId: 1),
          (id: 11, sortOrder: 0, dayId: 2),
          (id: 21, sortOrder: 1, dayId: 2),
          (id: 22, sortOrder: 2, dayId: 2),
        ],
      ),
    ).called(1);
    verifyNever(
      () => repo.moveEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    );
  });

  testWidgets('複製到其他天 開複製視窗，送出中不能關閉，失敗保留選擇', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    final firstAttempt = Completer<int>();
    var attempts = 0;
    when(
      () => repo.copyEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        targetDayId: any(named: 'targetDayId'),
      ),
    ).thenAnswer((_) {
      attempts++;
      return attempts == 1 ? firstAttempt.future : Future.value(99);
    });
    await _pumpTimeline(tester, repo: repo);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-copy-11')));
    await tester.pumpAndSettle();
    expect(find.text('複製停留點'), findsOneWidget);

    await _pickDay2AndSubmit(tester, settle: false);
    expect(find.bySemanticsLabel('正在複製停留點'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('複製停留點'), findsOneWidget);

    firstAttempt.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('複製失敗，請稍後再試'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('entry-action-submit')));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('複製停留點'), findsNothing);
  });

  testWidgets('移動視窗開啟後資料重排，依 entry ID 重找位置再送 batch', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo, daysStream: days.stream);
    days.add(_fakeDays);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-move-11')));
    await tester.pumpAndSettle();

    final first = _fakeDays.first;
    days.add([
      TripDay(
        id: first.id,
        dayNum: first.dayNum,
        date: first.date,
        dayOfWeek: first.dayOfWeek,
        title: first.title,
        version: first.version + 1,
        timeline: [
          first.timeline[1],
          first.timeline[2],
          first.timeline[0],
          first.timeline[3],
        ],
      ),
      _fakeDays.last,
    ]);
    await tester.pump();

    await _pickDay2AndSubmit(tester);

    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 13, sortOrder: 1, dayId: 1),
          (id: 14, sortOrder: 2, dayId: 1),
          (id: 11, sortOrder: 0, dayId: 2),
          (id: 21, sortOrder: 1, dayId: 2),
          (id: 22, sortOrder: 2, dayId: 2),
        ],
      ),
    ).called(1);
  });

  testWidgets('移動視窗開啟後 entry 已被跨 Day 移動，那天改標目前這天且不能送出', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    final repo = _MockTripRepository();
    await _pumpTimeline(tester, repo: repo, daysStream: days.stream);
    days.add(_fakeDays);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-move-11')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-action-day-2')));
    await tester.pump();

    final source = _fakeDays.first;
    final target = _fakeDays.last;
    days.add([
      TripDay(
        id: source.id,
        dayNum: source.dayNum,
        date: source.date,
        dayOfWeek: source.dayOfWeek,
        title: source.title,
        version: source.version + 1,
        timeline: source.timeline.skip(1).toList(),
      ),
      TripDay(
        id: target.id,
        dayNum: target.dayNum,
        date: target.date,
        dayOfWeek: target.dayOfWeek,
        title: target.title,
        version: target.version + 1,
        timeline: [source.timeline.first, ...target.timeline],
      ),
    ]);
    await tester.pump();
    await _pickDay2AndSubmit(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('entry-action-day-2')),
        matching: find.text('目前這天'),
      ),
      findsOneWidget,
    );
    verifyNever(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    );
  });

  testWidgets('從選單刪除停留點以 action sheet 確認，左滑刪除仍是 alert', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.deleteEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);

    // 選單來源：HIG pull-down-buttons 要求 action sheet，不得用 alert。
    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-delete-11')));
    await tester.pumpAndSettle();
    expect(find.byType(TpActionSheet), findsOneWidget);
    expect(find.byType(TpAlertDialog), findsNothing);
    await tester.tap(
      find.widgetWithText(CupertinoActionSheetAction, '取消').last,
    );
    await tester.pumpAndSettle();
    verifyNever(() => repo.deleteEntry(tripId: _tripId, entryId: 11));

    // 非選單來源：左滑刪除維持 alert，不順手改。
    await tester.drag(
      find.byKey(const ValueKey('entry-dismiss-11')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<Object>((
          'swipe-delete-action',
          ValueKey('entry-dismiss-11'),
        )),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.byType(TpActionSheet), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(TpAlertDialog),
        matching: find.text('刪除'),
      ),
    );
    await tester.pumpAndSettle();
    verify(() => repo.deleteEntry(tripId: _tripId, entryId: 11)).called(1);
  });

  testWidgets('景點選單刪除先確認，確認前不呼叫 API', (tester) async {
    final repo = _MockTripRepository();
    final pendingDelete = Completer<void>();
    when(
      () => repo.deleteEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((_) => pendingDelete.future);
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-delete-11')));
    await tester.pumpAndSettle();
    verifyNever(() => repo.deleteEntry(tripId: _tripId, entryId: 11));
    expect(find.textContaining('相關交通時間將重新計算'), findsOneWidget);
    expect(find.textContaining('無法復原'), findsOneWidget);

    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '刪除'));
    await tester.pump();
    expect(find.byKey(const ValueKey('delete-progress')), findsOneWidget);
    verify(() => repo.deleteEntry(tripId: _tripId, entryId: 11)).called(1);
    pendingDelete.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('刪除失敗保留資料並可重試，成功前不關閉資料狀態', (tester) async {
    final repo = _MockTripRepository();
    var attempts = 0;
    when(
      () => repo.deleteEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) throw Exception('offline');
    });
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-delete-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '刪除'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('entry-11')), findsOneWidget);
    expect(find.text('刪除失敗，原資料已保留'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    verify(() => repo.deleteEntry(tripId: _tripId, entryId: 11)).called(2);
  });

  testWidgets('DELETE 成功後即使交通重算失敗也只刪除一次', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.deleteEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenThrow(StateError('recompute disposed'));
    await _pumpTimeline(tester, repo: repo);

    await tester.tap(find.byKey(const ValueKey('entry-more-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-delete-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '刪除'));
    await tester.pumpAndSettle();

    verify(() => repo.deleteEntry(tripId: _tripId, entryId: 11)).called(1);
    expect(find.text('刪除失敗，原資料已保留'), findsNothing);
    expect(find.text('重試'), findsNothing);
  });

  testWidgets('一般模式左滑 entry → 確認 → 刪除後重算交通', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.deleteEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);
    expect(
      tester
          .widget<SwipeToDelete>(find.byType(SwipeToDelete).first)
          .actionLabel,
      '刪除停留點',
    );

    await tester.drag(
      find.byKey(const ValueKey('entry-dismiss-11')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    verifyNever(() => repo.deleteEntry(tripId: _tripId, entryId: 11));
    await tester.tap(
      find.byKey(
        const ValueKey<Object>((
          'swipe-delete-action',
          ValueKey('entry-dismiss-11'),
        )),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(
      find.descendant(
        of: find.byType(TpAlertDialog),
        matching: find.text('刪除'),
      ),
    );
    await tester.pumpAndSettle();

    verify(() => repo.deleteEntry(tripId: _tripId, entryId: 11)).called(1);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '1')).called(1);
  });

  testWidgets('點「新增停留點」開啟 Google Maps／收藏／自訂共用流程', (tester) async {
    await _pumpTimeline(tester);
    final addBtn = find.byKey(const ValueKey('add-entry-1'));
    await tester.ensureVisible(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();
    expect(find.text('entry-add-search-1'), findsOneWidget);
  });

  testWidgets('每個 entry 有拖曳 handle', (tester) async {
    await _pumpTimeline(tester);
    await _enableTimelineEditing(tester);
    expect(find.byKey(const ValueKey('entry-drag-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-drag-12')), findsOneWidget);
  });

  testWidgets('拖曳 handle 提供上移、下移與移到其他天 輔助操作，並共用 batch', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);
    await _enableTimelineEditing(tester);

    final semantics = tester.widget<Semantics>(
      find.byKey(const ValueKey('entry-drag-12')),
    );
    final actions = semantics.properties.customSemanticsActions!;
    expect(actions.keys.map((action) => action.label), ['上移', '下移', '移到其他天']);

    actions.entries.singleWhere((entry) => entry.key.label == '上移').value();
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: [
          (id: 12, sortOrder: 0, dayId: 1),
          (id: 11, sortOrder: 1, dayId: 1),
          (id: 13, sortOrder: 2, dayId: 1),
          (id: 14, sortOrder: 3, dayId: 1),
        ],
      ),
    ).called(1);
  });

  testWidgets('Full Keyboard Access 方向鍵與拖曳共用 batch 排序', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);
    await _enableTimelineEditing(tester);

    final handle = find.byKey(const ValueKey('entry-drag-12'));
    Focus.of(tester.element(handle)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderEntries(
        tripId: _tripId,
        updates: any(named: 'updates'),
      ),
    ).called(1);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('entry-12'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('entry-11'))).dy),
    );
  });

  testWidgets('拖曳 feedback 維持原行程卡寬度', (tester) async {
    tester.view.physicalSize = const Size(393, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpTimeline(tester);
    await _enableTimelineEditing(tester);

    final cardWidth = tester
        .getSize(find.byKey(const ValueKey('entry-card-11')))
        .width;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('entry-drag-11'))),
    );
    await tester.pump();

    final feedback = find.byKey(const ValueKey('entry-drag-feedback-11'));
    expect(feedback, findsOneWidget);
    expect(tester.getSize(feedback).width, closeTo(cardWidth, 0.1));

    await gesture.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('拖曳停在邊緣時持續自動捲動，結束後立即停止', (tester) async {
    tester.view.physicalSize = const Size(393, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpTimeline(tester);
    await _enableTimelineEditing(tester);

    final scroll = tester
        .widget<CustomScrollView>(
          find.byKey(const ValueKey('trip-timeline-scroll')),
        )
        .controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(0));

    final handle = find.byKey(const ValueKey('entry-drag-11'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveTo(Offset(tester.getCenter(handle).dx, 690));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -1));
    await tester.pump(const Duration(milliseconds: 60));
    final firstOffset = scroll.offset;

    await tester.pump(const Duration(milliseconds: 250));
    expect(scroll.offset, greaterThan(firstOffset));

    await gesture.cancel();
    await tester.pump();
    final stoppedOffset = scroll.offset;
    await tester.pump(const Duration(milliseconds: 250));
    expect(scroll.offset, stoppedOffset);
  });

  testWidgets('短按拖曳 handle 同日排序，畫面與 API 順序一致', (tester) async {
    final repo = _MockTripRepository();
    final pendingReorder = Completer<void>();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) => pendingReorder.future);
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);
    await _scrollPastHero(tester);
    await _enableTimelineEditing(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('entry-drag-11'))),
    );
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('entry-drop-1-3'))),
    );
    await gesture.up();
    await tester.pump();

    final item12Top = tester.getTopLeft(find.text('海人食堂')).dy;
    final item13Top = tester.getTopLeft(find.text('美國村購物')).dy;
    final item11Top = tester.getTopLeft(find.text('美麗海水族館')).dy;
    expect(item12Top, lessThan(item13Top));
    expect(item13Top, lessThan(item11Top));

    final captured =
        verify(
              () => repo.reorderEntries(
                tripId: _tripId,
                updates: captureAny(named: 'updates'),
              ),
            ).captured.single
            as List<({int id, int sortOrder, int? dayId})>;
    expect(captured.map((item) => item.id), [12, 13, 11, 14]);
    expect(captured.every((item) => item.dayId == 1), isTrue);
    final busyHandle = tester.widget<Semantics>(
      find.byKey(const ValueKey('entry-drag-12')),
    );
    expect(busyHandle.properties.enabled, isFalse);
    expect(busyHandle.properties.value, '正在更新');
    expect(
      busyHandle.properties.customSemanticsActions,
      anyOf(isNull, isEmpty),
    );

    pendingReorder.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('短按拖曳 handle 可跨 DAY，單次 API 同步兩天順序', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _MockTripRepository();
    final pendingReorder = Completer<void>();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenAnswer((_) => pendingReorder.future);
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pumpTimeline(tester, repo: repo);
    await _enableTimelineEditing(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('entry-drag-11'))),
    );
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('entry-drop-2-1'))),
    );
    await gesture.up();
    await tester.pump();

    final captured =
        verify(
              () => repo.reorderEntries(
                tripId: _tripId,
                updates: captureAny(named: 'updates'),
              ),
            ).captured.single
            as List<({int id, int sortOrder, int? dayId})>;
    expect(captured, [
      (id: 12, sortOrder: 0, dayId: 1),
      (id: 13, sortOrder: 1, dayId: 1),
      (id: 14, sortOrder: 2, dayId: 1),
      (id: 21, sortOrder: 0, dayId: 2),
      (id: 11, sortOrder: 1, dayId: 2),
      (id: 22, sortOrder: 2, dayId: 2),
    ]);
    expect(
      tester.getTopLeft(find.text('單軌電車移動')).dy,
      lessThan(tester.getTopLeft(find.text('美麗海水族館')).dy),
    );
    expect(
      tester.getTopLeft(find.text('美麗海水族館')).dy,
      lessThan(tester.getTopLeft(find.text('首里城公園')).dy),
    );

    pendingReorder.complete();
    await tester.pumpAndSettle();
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '1')).called(1);
    verify(() => repo.recomputeTravel(tripId: _tripId, day: '2')).called(1);
  });

  testWidgets('跨 DAY 排序失敗會還原來源與目標日', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntries(
        tripId: any(named: 'tripId'),
        updates: any(named: 'updates'),
      ),
    ).thenThrow(Exception('network'));
    await _pumpTimeline(tester, repo: repo);
    await _enableTimelineEditing(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('entry-drag-11'))),
    );
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('entry-drop-2-1'))),
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('排序失敗，已還原原本順序'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('entry-11'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('entry-12'))).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('entry-14'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('entry-21'))).dy),
    );
    verifyNever(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    );
  });

  testWidgets('entry 早於營業時間 → 不顯示「注意事項」卡', (tester) async {
    await _pumpTimeline(
      tester,
      fetchDays: () => const [
        TripDay(
          id: 1,
          dayNum: 1,
          title: '早起測試',
          version: 1,
          timeline: [
            TimelineEntry(
              id: 11,
              sortOrder: 0,
              startTime: '08:00',
              title: '美麗海水族館',
              version: 1,
              master: EntryPoiInfo(
                poiId: 101,
                name: '沖繩美麗海水族館',
                type: 'attraction',
                hours: '09:00-18:00',
              ),
            ),
          ],
        ),
      ],
    );

    expect(find.text('注意事項'), findsNothing);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  testWidgets('無早於營業時間問題 → 不顯示「注意事項」卡', (tester) async {
    await _pumpTimeline(tester);
    expect(find.text('注意事項'), findsNothing);
  });

  testWidgets('travel pill 可點區高度 >= 44 且語意帶編輯交通方式 hint', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpTimeline(
      tester,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          version: 1,
        ),
      ],
    );
    await tester.pumpAndSettle();

    final tap = find.byKey(const ValueKey('travel-edit-50'));
    expect(tester.getSize(tap).height, greaterThanOrEqualTo(44));
    // 視覺 pill 本身不變高。
    expect(tester.getSize(find.byType(TravelPill).first).height, lessThan(44));
    final data = tester.getSemantics(tap).getSemanticsData();
    expect(data.hint, '編輯交通方式');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('車程段顯示交通說明，小螢幕 200% 字級完整換行', (tester) async {
    tester.view.physicalSize = const Size(320, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final description = '特急' * 50 + 'Platform' * 12;
    await _pumpTimeline(
      tester,
      textScaler: const TextScaler.linear(2),
      segments: [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          min: 15,
          description: description,
          version: 1,
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(description),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('trip-timeline-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    final rect = tester.getRect(find.text(description));
    expect(rect.right, lessThanOrEqualTo(320));
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(description),
              matching: find.byType(RichText),
            ),
          )
          .didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('點 travel pill → 大眾運輸填分鐘 → updateSegment', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateSegment(
        tripId: any(named: 'tripId'),
        segmentId: any(named: 'segmentId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        clearSubmode: any(named: 'clearSubmode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(id: 50, mode: 'transit', version: 2),
    );
    await _pumpTimeline(
      tester,
      repo: repo,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          version: 1,
        ),
      ],
    );
    await _scrollPastHero(tester);
    // segments 改 StreamProvider 後，day section 內的 tripSegmentsProvider 訂閱在
    // days 渲染後才建立，需再 settle 一輪讓 stream 值傳達、travel pill 才會出現。
    await tester.pumpAndSettle();

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-edit-50')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-mode-transit')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('travel-other-name')),
      '接駁車',
    );
    await tester.enterText(find.byKey(const ValueKey('travel-min')), '25');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateSegment(
        tripId: _tripId,
        segmentId: 50,
        mode: 'transit',
        submode: '接駁車',
        clearSubmode: false,
        min: 25,
        noTravel: false,
        expectedVersion: 1,
      ),
    ).called(1);
  });

  testWidgets('火車類方式分鐘留白仍會儲存並交由後端自動估算', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateSegment(
        tripId: any(named: 'tripId'),
        segmentId: any(named: 'segmentId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        clearSubmode: any(named: 'clearSubmode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(
        id: 50,
        mode: 'transit',
        submode: 'train',
        version: 2,
      ),
    );
    await _pumpTimeline(
      tester,
      repo: repo,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          version: 1,
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _scrollPastHero(tester);

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-edit-50')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-mode-train')));
    await tester.pump();
    expect(
      tester
          .widget<TpToolbarConfirmButton>(
            find.byKey(const ValueKey('travel-submit')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateSegment(
        tripId: _tripId,
        segmentId: 50,
        mode: 'transit',
        submode: 'train',
        clearSubmode: false,
        min: null,
        noTravel: false,
        expectedVersion: 1,
      ),
    ).called(1);
  });

  testWidgets('單軌 travel segment 直接儲存 → 保留 submode 且不送 min 覆寫自動計算', (
    tester,
  ) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateSegment(
        tripId: any(named: 'tripId'),
        segmentId: any(named: 'segmentId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        clearSubmode: any(named: 'clearSubmode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(
        id: 50,
        mode: 'transit',
        submode: 'monorail',
        version: 2,
      ),
    );
    await _pumpTimeline(
      tester,
      repo: repo,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'transit',
          submode: 'monorail',
          min: 18,
          source: 'haversine',
          version: 1,
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _scrollPastHero(tester);

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-edit-50')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateSegment(
        tripId: _tripId,
        segmentId: 50,
        mode: 'transit',
        submode: 'monorail',
        clearSubmode: false,
        min: null,
        noTravel: false,
        expectedVersion: 1,
      ),
    ).called(1);
  });

  testWidgets('切換交通方式會清除舊的手動分鐘，避免鎖到新方式', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateSegment(
        tripId: any(named: 'tripId'),
        segmentId: any(named: 'segmentId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        clearSubmode: any(named: 'clearSubmode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(
        id: 50,
        mode: 'transit',
        submode: 'train',
        version: 2,
      ),
    );
    await _pumpTimeline(
      tester,
      repo: repo,
      segments: const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          min: 30,
          source: 'manual',
          version: 1,
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _scrollPastHero(tester);

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-edit-50')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('travel-min')))
          .controller!
          .text,
      '30',
    );
    await tester.tap(find.byKey(const ValueKey('travel-mode-train')));
    await tester.pump();
    expect(find.byKey(const ValueKey('travel-min')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateSegment(
        tripId: _tripId,
        segmentId: 50,
        mode: 'transit',
        submode: 'train',
        clearSubmode: false,
        min: null,
        noTravel: false,
        expectedVersion: 1,
      ),
    ).called(1);
  });

  testWidgets('沒有 segment row 時仍可點 travel pill 建立交通設定', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.createSegment(
        tripId: any(named: 'tripId'),
        fromEntryId: any(named: 'fromEntryId'),
        toEntryId: any(named: 'toEntryId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(
        id: 51,
        fromEntryId: 11,
        toEntryId: 12,
        mode: 'transit',
        submode: '接駁車',
        min: 25,
        noTravel: false,
        version: 1,
      ),
    );
    await _pumpTimeline(tester, repo: repo);
    await tester.pumpAndSettle();
    await _scrollPastHero(tester);

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-create-11-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-mode-transit')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('travel-other-name')),
      '接駁車',
    );
    await tester.enterText(find.byKey(const ValueKey('travel-min')), '25');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.createSegment(
        tripId: _tripId,
        fromEntryId: 11,
        toEntryId: 12,
        mode: 'transit',
        submode: '接駁車',
        min: 25,
        noTravel: false,
      ),
    ).called(1);
    verifyNever(
      () => repo.updateSegment(
        tripId: any(named: 'tripId'),
        segmentId: any(named: 'segmentId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        clearSubmode: any(named: 'clearSubmode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    );
  });

  testWidgets('完全缺少 segment/travel 時可直接建立「不需計算路程」', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.createSegment(
        tripId: any(named: 'tripId'),
        fromEntryId: any(named: 'fromEntryId'),
        toEntryId: any(named: 'toEntryId'),
        mode: any(named: 'mode'),
        submode: any(named: 'submode'),
        min: any(named: 'min'),
        noTravel: any(named: 'noTravel'),
      ),
    ).thenAnswer(
      (_) async => const TripSegment(
        id: 52,
        fromEntryId: 1,
        toEntryId: 2,
        mode: 'driving',
        noTravel: true,
        version: 1,
      ),
    );
    await _pumpTimeline(
      tester,
      repo: repo,
      fetchDays: () => const [
        TripDay(
          id: 1,
          dayNum: 1,
          version: 1,
          timeline: [
            TimelineEntry(id: 1, sortOrder: 0, title: 'A', version: 1),
            TimelineEntry(id: 2, sortOrder: 1, title: 'B', version: 1),
          ],
        ),
      ],
    );
    await tester.pumpAndSettle();

    _growView(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-create-1-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-mode-no-travel')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('travel-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.createSegment(
        tripId: _tripId,
        fromEntryId: 1,
        toEntryId: 2,
        mode: null,
        submode: null,
        min: null,
        noTravel: true,
      ),
    ).called(1);
  });

  group('行程詳情選單：歸檔', () {
    TripSummary summary({String owner = 'me', String? archivedAt}) =>
        TripSummary(
          tripId: _tripId,
          name: '沖繩自駕 2026',
          title: '沖繩自駕五日',
          ownerUserId: owner,
          archivedAt: archivedAt,
        );

    testWidgets('擁有者：看到「歸檔」；旅伴看不到', (tester) async {
      await _pumpTimeline(tester, trips: [summary()], signedIn: true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-action-archive')), findsOneWidget);
      expect(find.text('歸檔'), findsOneWidget);
    });

    testWidgets('擁有者且已歸檔：顯示「取消歸檔」', (tester) async {
      await _pumpTimeline(
        tester,
        trips: [summary(archivedAt: '2026-11-01 08:00:00')],
        signedIn: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.text('取消歸檔'), findsOneWidget);
      expect(find.text('歸檔'), findsNothing);
    });

    testWidgets('旅伴：選單沒有歸檔動作', (tester) async {
      await _pumpTimeline(
        tester,
        trips: [summary(owner: 'amy')],
        signedIn: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-action-archive')), findsNothing);
    });

    testWidgets('清單資料還沒載入（無法確認身分）：不顯示歸檔', (tester) async {
      await _pumpTimeline(tester, signedIn: true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-action-archive')), findsNothing);
    });

    testWidgets('歸檔後詳情維持開啟：呼叫 PUT、顯示回饋，沒有跳走', (tester) async {
      final repo = _sheetRepo();
      when(
        () => repo.archiveTrip(_tripId),
      ).thenAnswer((_) async => '2026-11-01 08:00:00');
      await _pumpTimeline(
        tester,
        repo: repo,
        trips: [summary()],
        signedIn: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-action-archive')));
      await tester.pumpAndSettle();
      expect(find.text('歸檔行程？'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '歸檔'));
      await tester.pumpAndSettle();

      verify(() => repo.archiveTrip(_tripId)).called(1);
      expect(find.text('已歸檔「沖繩自駕五日」'), findsOneWidget);
      expect(find.byType(TripTimelineScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-actions-menu')), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });

    testWidgets('403：顯示只有擁有者能變更，詳情仍在', (tester) async {
      final repo = _sheetRepo();
      when(() => repo.archiveTrip(_tripId)).thenThrow(
        const ApiError(status: 403, code: 'PERM_DENIED', message: 'x'),
      );
      await _pumpTimeline(
        tester,
        repo: repo,
        trips: [summary()],
        signedIn: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trip-action-archive')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '歸檔'));
      await tester.pumpAndSettle();

      expect(find.text('只有行程擁有者能變更歸檔狀態。'), findsOneWidget);
      expect(find.byType(TripTimelineScreen), findsOneWidget);
    });
  });

  group('備選景點備註網址與選取（#683）', () {
    const url = 'https://shuri.example/tickets';
    const linkDays = [
      TripDay(
        id: 1,
        dayNum: 1,
        version: 1,
        timeline: [
          TimelineEntry(
            id: 11,
            sortOrder: 0,
            title: '美麗海水族館',
            version: 1,
            master: EntryPoiInfo(poiId: 101, name: '目前景點'),
            alternates: [
              EntryPoiInfo(
                poiId: 102,
                name: '備選景點',
                description: '官網 $url 可預約',
                note: '雨天改室內',
              ),
            ],
          ),
        ],
      ),
    ];

    testWidgets('備選卡說明網址讀屏可啟用並外開，展開區維持展開', (tester) async {
      final semantics = tester.ensureSemantics();
      final calls = mockUrlLauncher(tester);
      await _pumpTimeline(tester, fetchDays: () => linkDays);
      await tester.tap(find.text('美麗海水族館'));
      await tester.pumpAndSettle();

      final link = find.semantics.byPredicate(
        (node) =>
            node.label == url &&
            node.flagsCollection.isLink &&
            node.getSemanticsData().hasAction(SemanticsAction.tap),
      );
      expect(link, findsOne);
      tester.semantics.tap(link);
      await tester.pumpAndSettle();

      expect(calls.single['url'], url);
      expect(find.byKey(const ValueKey('alternate-102')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('長按備選卡備註可全選複製', (tester) async {
      final copied = mockClipboard(tester);
      await _pumpTimeline(tester, fetchDays: () => linkDays);
      await tester.tap(find.text('美麗海水族館'));
      await tester.pumpAndSettle();
      final note = find.text('備註：雨天改室內');
      await tester.ensureVisible(note);
      await tester.pumpAndSettle();

      await selectAllAndCopy(tester, note);

      expect(copied(), '備註：雨天改室內');
      expect(find.byKey(const ValueKey('alternate-102')), findsOneWidget);
    });
  });
}
