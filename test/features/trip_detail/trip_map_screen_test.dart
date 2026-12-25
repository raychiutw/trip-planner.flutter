import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/map_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/map/google_maps_external_launcher.dart';
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/map/map_location.dart';
import 'package:tripline/features/shell/apple_root_tab_bar.dart';
import 'package:tripline/features/trip_detail/selected_day_provider.dart';
import 'package:tripline/features/trip_detail/trip_map_screen.dart';
import 'package:tripline/ui/tp_glass_surface.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_route.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_bottom_accessory.dart';
import 'package:tripline/ui/tp_horizontal_selector.dart';
import 'package:tripline/ui/tp_root_scaffold.dart';

import '../../helpers/branch_keepalive.dart';
import '../../helpers/contrast.dart';
import '../../helpers/fake_trip_map.dart';

ProviderContainer _containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(
      tester.element(find.byType(TripMapScreen).first),
      listen: false,
    );

int? _sharedDayNum(WidgetTester tester, [String tripId = 'trip-1']) =>
    _containerOf(tester).read(selectedDayProvider).dayNumFor(tripId);

int _mapSelectorTabIndex(WidgetTester tester) => tester
    .widget<TpHorizontalSelector<int>>(
      find.byKey(const ValueKey('trip-map-day-selector')),
    )
    .value;

class _MockTripRepository extends Mock implements TripRepository {}

class _FakeLocationService implements TripMapLocationService {
  int calls = 0;

  @override
  Future<TripMapPoint> currentLocation() async {
    calls++;
    return const TripMapPoint(26.215, 127.72);
  }
}

class _RestrictedLocationService implements TripMapLocationService {
  _RestrictedLocationService({
    this.settingsTarget = TripMapLocationSettingsTarget.application,
  });

  final TripMapLocationSettingsTarget settingsTarget;
  int calls = 0;

  @override
  Future<TripMapPoint> currentLocation() async {
    calls++;
    throw TripMapLocationException(
      '定位權限遭拒或受限制，請前往「設定」允許定位',
      settingsTarget: settingsTarget,
    );
  }
}

class _StubMapRepository implements MapRepository {
  int calls = 0;

  @override
  Future<TripRouteResult> fetchRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    cancelToken,
  }) async {
    calls++;
    return TripRouteResult(
      polyline: [
        TripRoutePoint(lat: fromLat, lng: fromLng),
        TripRoutePoint(lat: (fromLat + toLat) / 2, lng: (fromLng + toLng) / 2),
        TripRoutePoint(lat: toLat, lng: toLng),
      ],
      durationSeconds: 600,
      distanceMeters: 4200,
    );
  }
}

/// 第一次呼叫丟例外，之後回正常幾何。
class _FlakyMapRepository extends _StubMapRepository {
  @override
  Future<TripRouteResult> fetchRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    cancelToken,
  }) async {
    if (calls < 1) {
      calls++;
      throw StateError('SECRET-route-trace');
    }
    return super.fetchRoute(
      fromLat: fromLat,
      fromLng: fromLng,
      toLat: toLat,
      toLng: toLng,
    );
  }
}

class _QuotaExhaustedMapRepository extends _StubMapRepository {
  @override
  Future<TripRouteResult> fetchRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    cancelToken,
  }) async {
    calls++;
    throw ApiError.fromResponse(503, {
      'error': {
        'code': 'MAPS_QUOTA_EXHAUSTED',
        'message': '本月查詢額度已用完',
        'reason': 'monthly_limit',
        'resumeAt': '2027-01-01T08:00:00.000Z',
        'resumeDate': '2027-01-01',
      },
    });
  }
}

class _DelayedSecondRouteRepository implements MapRepository {
  final secondRoute = Completer<TripRouteResult>();
  int calls = 0;

  @override
  Future<TripRouteResult> fetchRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    cancelToken,
  }) {
    calls++;
    final result = TripRouteResult(
      polyline: [
        TripRoutePoint(lat: fromLat, lng: fromLng),
        TripRoutePoint(lat: toLat, lng: toLng),
      ],
      durationSeconds: 600,
      distanceMeters: 4200,
    );
    return calls == 1 ? Future.value(result) : secondRoute.future;
  }
}

class _RecordedMove {
  const _RecordedMove(this.point, this.zoom, this.animate);

  final TripMapPoint point;
  final double zoom;
  final bool animate;
}

class _FakeTripMapPlatformController implements TripMapPlatformController {
  final moves = <_RecordedMove>[];
  final fits = <List<TripMapPoint>>[];

  @override
  Future<void> fitPoints(
    List<TripMapPoint> points, {
    required double padding,
    required bool animate,
    double? maxZoom,
  }) async {
    fits.add(points);
  }

  @override
  Future<void> move(
    TripMapPoint point,
    double zoom, {
    required bool animate,
  }) async {
    moves.add(_RecordedMove(point, zoom, animate));
  }
}

TimelineEntry _entry({
  required int id,
  required String title,
  String? time,
  String? startTime,
  String? endTime,
  String? category,
  String? type,
  double? lat,
  double? lng,
}) {
  return TimelineEntry(
    id: id,
    sortOrder: 0,
    title: title,
    version: 1,
    time: time,
    startTime: startTime,
    endTime: endTime,
    master: (lat == null || lng == null)
        ? null
        : EntryPoiInfo(
            poiId: id * 10,
            name: title,
            lat: lat,
            lng: lng,
            category: category,
            type: type,
          ),
  );
}

final _flightDay = TripDay(
  id: 9,
  dayNum: 1,
  version: 1,
  timeline: [
    _entry(id: 91, title: '桃園機場', lat: 25.08, lng: 121.23),
    _entry(id: 92, title: '中部國際機場', lat: 34.86, lng: 136.81),
    _entry(id: 93, title: '名古屋車站', lat: 35.17, lng: 136.88),
  ],
);

final _dayOne = TripDay(
  id: 1,
  dayNum: 1,
  date: '2026-04-01',
  version: 1,
  timeline: [
    _entry(
      id: 11,
      title: '首里城',
      startTime: '09:00',
      endTime: '10:30',
      category: '景點',
      lat: 26.217,
      lng: 127.719,
    ),
    _entry(id: 12, title: '國際通', startTime: '11:30', lat: 26.214, lng: 127.688),
    // 無座標 entry：不應產生 pin 與 entry card。
    _entry(id: 13, title: '自由活動', startTime: '14:00'),
  ],
);

final _dayTwo = TripDay(
  id: 2,
  dayNum: 2,
  date: '2026-04-02',
  version: 1,
  timeline: [
    _entry(
      id: 21,
      title: '美麗海水族館',
      startTime: '10:00',
      lat: 26.694,
      lng: 127.878,
    ),
  ],
);

const _googlePoi = GoogleMapPoiSelection(
  placeId: 'ChIJ-test',
  name: '清水寺',
  point: TripMapPoint(34.9948, 135.785),
);

Widget _buildScreen(
  List<TripDay> days, {
  Stream<List<TripDay>>? daysStream,
  TripRepository? tripRepository,
  int? initialEntryId,
  int? initialDayNum,
  TripMapLocationService? locationService,
  Future<bool> Function(TripMapLocationSettingsTarget)? locationSettingsOpener,
  MapRepository? mapRepository,
  ValueChanged<TripMapCanvasConfig>? onMapConfig,
  TripMapPlatformController? nativeController,
  TextScaler textScaler = TextScaler.noScaling,
  EdgeInsets viewPadding = EdgeInsets.zero,
  List<TripSummary> trips = const [
    TripSummary(tripId: 'trip-1', name: 'okinawa', title: '沖繩家族旅行'),
  ],
  Trip? detail,
  bool withRootTab = false,
  ThemeData? theme,
  GoogleMapsExternalLauncher externalLauncher =
      const GoogleMapsExternalLauncher(),
  bool renderSelectedTripMap = false,
  SelectedDay? initialSelectedDay,
  ValueListenable<bool>? branchActive,
}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => MaybeBranch(
          active: branchActive,
          child: TripMapScreen(
            tripId: state.uri.queryParameters['trip'] ?? 'trip-1',
            initialEntryId:
                int.tryParse(state.uri.queryParameters['entry'] ?? '') ??
                initialEntryId,
            initialDayNum:
                int.tryParse(state.uri.queryParameters['day'] ?? '') ??
                initialDayNum,
            mapBuilder: (config) {
              onMapConfig?.call(config);
              if (nativeController != null) {
                config.controller.attach(nativeController);
              }
              return fakeTripMapBuilder(config);
            },
            locationService: locationService,
            locationSettingsOpener: locationSettingsOpener,
            externalLauncher: externalLauncher,
          ),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId/map',
        builder: (context, state) {
          final selectedTripId = state.pathParameters['tripId']!;
          if (!renderSelectedTripMap) {
            return Scaffold(body: Text('trip-map-route-$selectedTripId'));
          }
          return TripMapScreen(
            tripId: selectedTripId,
            mapBuilder: (config) {
              onMapConfig?.call(config);
              if (nativeController != null) {
                config.controller.attach(nativeController);
              }
              return fakeTripMapBuilder(config);
            },
            locationService: locationService,
            locationSettingsOpener: locationSettingsOpener,
            externalLauncher: externalLauncher,
          );
        },
      ),
      GoRoute(
        path: '/trips/:tripId',
        builder: (context, state) => Scaffold(
          body: Text(
            'trip-timeline-route-${state.pathParameters['tripId']}-${state.uri.queryParameters['day']}',
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    retry: (_, _) => null,
    overrides: [
      if (tripRepository != null)
        tripRepositoryProvider.overrideWithValue(tripRepository)
      else
        tripDaysProvider.overrideWith(
          (ref, tripId) => daysStream ?? Stream.value(days),
        ),
      myTripsProvider.overrideWith((ref) => Stream.value(trips)),
      tripDetailProvider.overrideWith(
        (ref, tripId) =>
            Stream.value(detail ?? Trip(id: tripId, name: 'okinawa')),
      ),
      mapRepositoryProvider.overrideWithValue(
        mapRepository ?? _StubMapRepository(),
      ),
      if (initialSelectedDay != null)
        selectedDayProvider.overrideWith(
          () => SeededSelectedDayController(initialSelectedDay),
        ),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      routerConfig: router,
      builder: (context, child) {
        Widget content = child!;
        if (withRootTab) {
          content = Scaffold(
            extendBody: true,
            body: content,
            bottomNavigationBar: AppleRootTabBar(
              selectedIndex: 1,
              onSelected: (_) {},
            ),
          );
        }
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: textScaler,
            padding: viewPadding,
            viewPadding: viewPadding,
          ),
          child: content,
        );
      },
    ),
  );
}

void main() {
  testWidgets('日期載入失敗可原地重試並重新取得地圖資料', (tester) async {
    final repository = _MockTripRepository();
    var attempts = 0;
    when(() => repository.watchDays('trip-1')).thenAnswer((_) {
      attempts++;
      return attempts == 1
          ? Stream.error(StateError('private days endpoint failed'))
          : Stream.value([_dayOne, _dayTwo]);
    });
    await tester.pumpWidget(_buildScreen(const [], tripRepository: repository));
    await tester.pumpAndSettle();

    expect(find.text('無法載入日期'), findsOneWidget);
    expect(find.textContaining('private days endpoint'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('無法載入日期'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-map-day-2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    expect(find.text('美麗海水族館'), findsOneWidget);
    expect(find.text('無法載入日期'), findsNothing);
    verify(() => repository.watchDays('trip-1')).called(2);
  });

  testWidgets('日期更新失敗保留地圖與仍有效的 Day 和 marker 選取', (tester) async {
    final repository = _MockTripRepository();
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    when(() => repository.watchDays('trip-1')).thenAnswer((_) => source.stream);
    final secondDay = TripDay(
      id: 2,
      dayNum: 2,
      date: '2026-04-02',
      version: 1,
      timeline: [
        ..._dayTwo.timeline,
        _entry(id: 22, title: '古宇利島', lat: 26.7, lng: 128.0),
      ],
    );
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        tripRepository: repository,
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    source.add([_dayOne, secondDay]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-22')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsOneWidget);
    final canvas = tester.element(
      find.byKey(const ValueKey('fake-trip-map-canvas')),
    );
    final controller = mapConfig!.controller;

    source.addError(StateError('private days endpoint failed'));
    await tester.pumpAndSettle();

    expect(find.text('無法載入日期'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-trip-map-canvas')), findsOneWidget);
    expect(
      tester.element(find.byKey(const ValueKey('fake-trip-map-canvas'))),
      same(canvas),
    );
    expect(mapConfig!.controller, same(controller));
    expect(_mapSelectorTabIndex(tester), 2);
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsOneWidget);
    expect(
      mapConfig!.markers
          .singleWhere((marker) => marker.id == 'map-pin-22')
          .zIndex,
      1000,
    );
    expect(find.textContaining('private days endpoint'), findsNothing);
  });

  testWidgets('fresh 日期與停留點重排仍保留有效 Day 和 marker', (tester) async {
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        daysStream: source.stream,
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    source.add([
      _dayOne,
      TripDay(
        id: 2,
        dayNum: 2,
        version: 1,
        timeline: [
          ..._dayTwo.timeline,
          _entry(id: 22, title: '古宇利島', lat: 26.7, lng: 128.0),
        ],
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-22')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsOneWidget);

    source.add([
      TripDay(
        id: 2,
        dayNum: 2,
        version: 2,
        timeline: [
          _entry(id: 22, title: '古宇利島更新', lat: 26.7, lng: 128.0),
          _entry(id: 21, title: '美麗海水族館', lat: 26.694, lng: 127.878),
        ],
      ),
      _dayOne,
    ]);
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester), 2);
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsOneWidget);
    expect(find.text('古宇利島更新'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-11')), findsNothing);
    expect(
      mapConfig!.markers
          .singleWhere((marker) => marker.id == 'map-pin-22')
          .zIndex,
      1000,
    );
  });

  testWidgets('fresh 移除選取日期後回到有效日期且不殘留 marker', (tester) async {
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        daysStream: source.stream,
        initialDayNum: 2,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    source.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-21')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);

    source.add([_dayOne]);
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester), 1);
    expect(find.byKey(const ValueKey('trip-map-day-2')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-21')), findsNothing);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsNothing);
    expect(find.byKey(const ValueKey('preview-entry-card-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-11')), findsOneWidget);
    expect(mapConfig!.markers.any((marker) => marker.zIndex == 1000), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('選中 Day 是淡柔褐底；目前卡以粗體區分，不用柔褐文字（#716）', (tester) async {
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialDayNum: 1,
        initialEntryId: 11,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      mapConfig!.markers.singleWhere((m) => m.id == 'map-pin-11').zIndex,
      1000,
    );

    TextStyle titleStyle(int id) => tester
        .widget<Text>(find.byKey(ValueKey('entry-card-title-$id')))
        .style!;
    expect(find.byKey(const ValueKey('active-entry-card-11')), findsOneWidget);
    final scheme = Theme.of(
      tester.element(find.byKey(const ValueKey('entry-card-title-11'))),
    ).colorScheme;
    expect(titleStyle(11).color, scheme.onSurface);
    expect(titleStyle(12).color, scheme.onSurface);
    expect(titleStyle(11).fontWeight, FontWeight.w700);
    expect(titleStyle(12).fontWeight, FontWeight.w500);

    final selector = tester.widget<GlassSegmentedControl>(
      find.descendant(
        of: find.byKey(const ValueKey('trip-map-day-selector')),
        matching: find.byType(GlassSegmentedControl),
      ),
    );
    expect(
      selector.indicatorColor,
      scheme.primaryContainer,
      reason: '地圖選中 Day 是淡柔褐底（原型 A2-map）',
    );
  });

  testWidgets('同一畫面收到明確 deep link 更新時依新 Day 和 entry 聚焦', (tester) async {
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialDayNum: 1,
        initialEntryId: 11,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();
    final screenElement = tester.element(find.byType(TripMapScreen));
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-21')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);

    GoRouter.of(screenElement).go('/?day=1&entry=12');
    await tester.pumpAndSettle();

    expect(tester.element(find.byType(TripMapScreen)), same(screenElement));
    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester), 1);
    expect(find.byKey(const ValueKey('active-entry-card-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-21')), findsNothing);
    expect(
      mapConfig!.markers
          .singleWhere((marker) => marker.id == 'map-pin-12')
          .zIndex,
      1000,
    );
  });

  testWidgets('同一地圖切換行程時不沿用舊行程的 Day 和 marker', (tester) async {
    final repository = _MockTripRepository();
    when(
      () => repository.watchDays('trip-1'),
    ).thenAnswer((_) => Stream.value([_dayOne, _dayTwo]));
    when(() => repository.watchDays('trip-2')).thenAnswer(
      (_) => Stream.value([
        TripDay(
          id: 101,
          dayNum: 1,
          version: 1,
          timeline: [_entry(id: 11, title: '東京車站', lat: 35.68, lng: 139.76)],
        ),
        TripDay(
          id: 102,
          dayNum: 2,
          version: 1,
          timeline: [_entry(id: 21, title: '淺草寺', lat: 35.71, lng: 139.8)],
        ),
      ]),
    );
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        tripRepository: repository,
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-21')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);
    final screenElement = tester.element(find.byType(TripMapScreen));
    final canvas = tester.element(
      find.byKey(const ValueKey('fake-trip-map-canvas')),
    );
    // 新行程資料先就緒，確保不是載入畫面重建地圖才清掉舊選取。
    final nextTripDays = _containerOf(
      tester,
    ).listen(tripDaysProvider('trip-2'), (_, _) {}, fireImmediately: true);
    addTearDown(nextTripDays.close);
    await tester.pumpAndSettle();
    expect(nextTripDays.read().hasValue, isTrue, reason: '新行程預載必須完成才能驗證同一地圖切換');
    GoRouter.of(screenElement).go('/?trip=trip-2');
    await tester.pumpAndSettle();

    expect(tester.element(find.byType(TripMapScreen)), same(screenElement));
    expect(
      tester.element(find.byKey(const ValueKey('fake-trip-map-canvas'))),
      same(canvas),
    );
    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester, 'trip-2'), 1);
    expect(find.text('東京車站'), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-21')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    expect(find.text('淺草寺'), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsNothing);
  });

  testWidgets('fresh 移除選取停留點後保留 Day 並顯示有效卡片', (tester) async {
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        daysStream: source.stream,
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    source.add([
      _dayOne,
      TripDay(
        id: 2,
        dayNum: 2,
        version: 1,
        timeline: [
          ..._dayTwo.timeline,
          _entry(id: 22, title: '古宇利島', lat: 26.7, lng: 128.0),
        ],
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-22')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsOneWidget);

    source.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 2);
    expect(_sharedDayNum(tester), 2);
    expect(find.text('美麗海水族館'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-entry-card-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-22')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-22')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日期重試的 stale 與 fresh 都保留有效選取和同一地圖', (tester) async {
    final repository = _MockTripRepository();
    final first = StreamController<List<TripDay>>();
    final retry = StreamController<List<TripDay>>();
    addTearDown(first.close);
    addTearDown(() {
      unawaited(retry.close());
    });
    var attempts = 0;
    when(
      () => repository.watchDays('trip-1'),
    ).thenAnswer((_) => ++attempts == 1 ? first.stream : retry.stream);
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        tripRepository: repository,
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    first.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-21')
        .onTap!();
    await tester.pumpAndSettle();
    final canvas = tester.element(
      find.byKey(const ValueKey('fake-trip-map-canvas')),
    );
    first.addError(StateError('days unavailable'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);
    await tester.tap(find.text('重試'));
    await tester.pump();
    await tester.pump();
    verify(() => repository.watchDays('trip-1')).called(2);
    expect(
      tester.element(find.byKey(const ValueKey('fake-trip-map-canvas'))),
      same(canvas),
    );

    retry.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 2);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);
    expect(find.text('無法載入日期'), findsNothing);

    retry.add([
      TripDay(
        id: 2,
        dayNum: 2,
        version: 2,
        timeline: [
          _entry(id: 21, title: '美麗海水族館更新', lat: 26.694, lng: 127.878),
        ],
      ),
      _dayOne,
    ]);
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester), 2);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);
    expect(find.text('美麗海水族館更新'), findsOneWidget);
    expect(
      tester.element(find.byKey(const ValueKey('fake-trip-map-canvas'))),
      same(canvas),
    );
    expect(
      mapConfig!.markers
          .singleWhere((marker) => marker.id == 'map-pin-21')
          .zIndex,
      1000,
    );
  });

  testWidgets('同一畫面只更新 deep link Day 時重新聚焦日期', (tester) async {
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialDayNum: 1,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-12')
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-12')), findsOneWidget);
    final screenElement = tester.element(find.byType(TripMapScreen));
    GoRouter.of(screenElement).go('/?day=2');
    await tester.pumpAndSettle();

    expect(tester.element(find.byType(TripMapScreen)), same(screenElement));
    expect(_mapSelectorTabIndex(tester), 2);
    expect(_sharedDayNum(tester), 2);
    expect(find.text('美麗海水族館'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-entry-card-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-12')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-12')), findsNothing);
  });

  testWidgets('fresh 重排預覽卡片不選取 marker 或移動鏡頭', (tester) async {
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    final nativeController = _FakeTripMapPlatformController();
    var attached = false;
    await tester.pumpWidget(
      _buildScreen(
        const [],
        daysStream: source.stream,
        onMapConfig: (config) {
          if (attached) return;
          attached = true;
          config.controller.attach(nativeController);
        },
      ),
    );
    source.add([_dayOne]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('preview-entry-card-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-11')), findsNothing);
    expect(nativeController.fits, isNotEmpty);
    nativeController.fits.clear();

    source.add([
      TripDay(
        id: 1,
        dayNum: 1,
        version: 2,
        timeline: [
          _dayOne.timeline[1],
          _dayOne.timeline[0],
          _dayOne.timeline[2],
        ],
      ),
    ]);
    await tester.pumpAndSettle();

    expect(nativeController.moves, isEmpty);
    expect(nativeController.fits, isEmpty);
    expect(find.byKey(const ValueKey('preview-entry-card-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-11')), findsNothing);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-13')), findsOneWidget);
  });

  testWidgets('POI 卡片完全透明：沒有任何底色、外框與陰影（玻璃只有外層一塊）', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final scheme = Theme.of(
      tester.element(find.byKey(const ValueKey('entry-card-11'))),
    ).colorScheme;
    final cards = tester
        .widgetList<DecoratedBox>(
          find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.key is ValueKey<String> &&
                RegExp(
                  r'^entry-card-\d+$',
                ).hasMatch((w.key! as ValueKey<String>).value),
          ),
        )
        .map((w) => w.decoration as BoxDecoration)
        .toList();

    // 至少露出下一張卡，才有「未選取」可對照。
    expect(cards.length, greaterThanOrEqualTo(2));
    for (final d in cards) {
      expect(d.border, isNull, reason: '不畫外框（含 tint 選取框）');
      expect(d.boxShadow, isNull, reason: '不畫陰影');
      expect(d.color, isNot(scheme.primary));
    }
    expect(cards.where((d) => d.color != null), isEmpty, reason: '目前卡也不填底色');
  });

  testWidgets('目前卡以實心徽章表示；其餘卡維持 16% 填色加環', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    BoxDecoration badge(int id) =>
        tester
                .widget<Container>(find.byKey(ValueKey('poi-number-$id')))
                .decoration!
            as BoxDecoration;
    final active = badge(11);
    expect(active.color!.a, 1);
    expect(active.border, isNull);
    final inactive = badge(12);
    expect(inactive.color!.a, closeTo(0.16, 0.01));
    expect((inactive.border! as Border).top.width, 1.5);
  });

  testWidgets('目前卡的編號數字對實心徽章底色達 WCAG AA 4.5:1（#469）', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final badge = find.byKey(const ValueKey('poi-number-11'));
    final fill =
        (tester.widget<Container>(badge).decoration! as BoxDecoration).color!;
    final digit = tester.widget<Text>(
      find.descendant(of: badge, matching: find.byType(Text)),
    );
    expect(
      wcagContrast(digit.style!.color!, const Color(0x00000000), under: fill),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('POI accessory 不壓在 tab 帶狀遮蔽上（否則玻璃下緣出現黑帶）', (tester) async {
    await tester.pumpWidget(
      _buildScreen([_dayOne], viewPadding: const EdgeInsets.only(bottom: 34)),
    );
    await tester.pumpAndSettle();

    final drawer = tester.getRect(
      find.byKey(const ValueKey('trip-map-poi-drawer')),
    );
    final band = tester.getRect(find.byKey(const ValueKey('tp-root-tab-band')));
    expect(drawer.bottom, lessThanOrEqualTo(band.top));
  });

  testWidgets('分隔線在玻璃上看得見：至少 1pt 寬、前景色 30% 以上', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final divider = find.byKey(const ValueKey('poi-divider-12'));
    expect(tester.getSize(divider).width, greaterThanOrEqualTo(1));
    final fill = tester.widget<ColoredBox>(
      find.descendant(of: divider, matching: find.byType(ColoredBox)),
    );
    expect(fill.color.a, greaterThanOrEqualTo(0.3));
  });

  testWidgets('淺色模式下卡片文字用淺色的主文字與次文字色', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne], theme: AppTheme.light()));
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(
      find.byKey(const ValueKey('entry-card-title-12')),
    );
    final scheme = AppTheme.light().colorScheme;
    expect(title.style!.color, scheme.onSurface);
    final meta = tester.widget<Text>(
      find.byKey(const ValueKey('entry-card-meta-11')),
    );
    expect(meta.style!.color, scheme.onSurfaceVariant);
  });

  testWidgets('卡片之間有分隔線，第一張卡前面沒有', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('poi-divider-11')), findsNothing);
    expect(find.byKey(const ValueKey('poi-divider-12')), findsOneWidget);
  });

  testWidgets('編號徽章用當日 pin 色 16% 填色加 1.5pt 圓環', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final badge =
        tester
                .widget<Container>(find.byKey(const ValueKey('poi-number-12')))
                .decoration!
            as BoxDecoration;
    final border = badge.border! as Border;
    expect(border.top.width, 1.5);
    expect(badge.color!.a, closeTo(0.16, 0.01));
    expect(badge.shape, BoxShape.circle);
  });

  testWidgets('Google POI 關閉後還原 Day、卡片索引與 marker 聚焦', (tester) async {
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen([
        _dayOne,
        _dayTwo,
      ], onMapConfig: (config) => mapConfig = config),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-card-21')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);

    expect(find.byType(PageView), findsOneWidget);
    mapConfig!.onGooglePoiSelected!(_googlePoi);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('google-poi-accessory')), findsOneWidget);
    expect(find.text('在 Google 地圖開啟'), findsOneWidget);
    expect(find.byType(PageView), findsNothing);

    await tester.tap(find.byKey(const ValueKey('google-poi-close')));
    await tester.pumpAndSettle();

    expect(find.byType(PageView), findsOneWidget);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-11')), findsNothing);
    expect(
      mapConfig!.markers
          .singleWhere((marker) => marker.id == 'map-pin-21')
          .zIndex,
      1000,
    );
  });

  testWidgets('空白地圖與 Tripline marker 還原原頁且 marker 維持 zoom 13', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    TripMapCanvasConfig? mapConfig;
    var attached = false;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        initialEntryId: 13,
        onMapConfig: (config) {
          mapConfig = config;
          if (!attached) {
            attached = true;
            config.controller.attach(nativeController);
          }
        },
      ),
    );
    await tester.pumpAndSettle();

    mapConfig!.onGooglePoiSelected!(_googlePoi);
    await tester.pump();
    mapConfig!.onTap!(const TripMapPoint(35, 135));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-13')), findsOneWidget);

    mapConfig!.onGooglePoiSelected!(_googlePoi);
    await tester.pump();
    nativeController.moves.clear();
    mapConfig!.markers
        .singleWhere((marker) => marker.id == 'map-pin-12')
        .onTap!();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('active-entry-card-12')), findsOneWidget);
    expect(nativeController.moves, isNotEmpty);
    expect(nativeController.moves.last.zoom, 13);
  });

  testWidgets('選取 Google POI 不移動鏡頭，外開失敗保留卡片並顯示錯誤', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    TripMapCanvasConfig? mapConfig;
    var attached = false;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        externalLauncher: GoogleMapsExternalLauncher(
          launch: (_, {required mode}) async => false,
        ),
        onMapConfig: (config) {
          mapConfig = config;
          if (!attached) {
            attached = true;
            config.controller.attach(nativeController);
          }
        },
      ),
    );
    await tester.pumpAndSettle();
    nativeController.moves.clear();

    mapConfig!.onGooglePoiSelected!(_googlePoi);
    await tester.pumpAndSettle();
    expect(nativeController.moves, isEmpty);

    await tester.tap(find.byKey(const ValueKey('google-poi-open')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('google-poi-accessory')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-error-banner')), findsOneWidget);
    expect(find.text('無法開啟 Google 地圖，請稍後再試'), findsOneWidget);
  });

  testWidgets('白天地圖固定使用深色 status bar 圖示', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byKey(const ValueKey('trip-map-status-style')),
    );
    expect(region.value.statusBarIconBrightness, Brightness.dark);
    expect(region.value.statusBarBrightness, Brightness.light);
  });

  testWidgets('深色地圖固定使用淺色 status bar 圖示', (tester) async {
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], theme: AppTheme.dark()),
    );
    await tester.pumpAndSettle();

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byKey(const ValueKey('trip-map-status-style')),
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);
    expect(region.value.statusBarBrightness, Brightness.dark);
  });

  testWidgets('Day 1：Header 行程切換、全部/DAY selector 與當日 POI', (tester) async {
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen([
        _dayOne,
        _dayTwo,
      ], onMapConfig: (config) => mapConfig = config),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tp-root-glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-title-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
    expect(find.byKey(const ValueKey('tp-app-bar-close')), findsNothing);

    final daySelector = find.byKey(const ValueKey('trip-map-day-selector'));
    expect(daySelector, findsOneWidget);
    expect(find.byKey(const ValueKey('trip-section-scope')), findsNothing);
    // 與 root tab「行程」重複的 bar button 已移除，改由 tab 承擔。
    expect(find.byKey(const ValueKey('trip-map-itinerary')), findsNothing);
    expect(find.byIcon(CupertinoIcons.calendar), findsNothing);
    expect(find.byKey(const ValueKey('trip-map-day-overview')), findsNothing);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('總覽'), findsNothing);
    expect(find.byType(SearchBar), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('trip-map-day-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-map-day-2')), findsOneWidget);
    final selectedDay = tester
        .getSemantics(find.bySemanticsLabel('第 1 天，共 2 天'))
        .getSemanticsData();
    expect(selectedDay.label, '第 1 天，共 2 天');
    expect(selectedDay.flagsCollection.isSelected, Tristate.isTrue);
    // 套件接手日期列的軌道、選取底與捲動；下方仍驗證畫面幾何與 Day 狀態。
    expect(
      find.descendant(
        of: daySelector,
        matching: find.byType(GlassSegmentedControl),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: daySelector, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(find.byType(PageView), findsOneWidget);
    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.scrollDirection, Axis.horizontal);
    expect(pageView.controller!.viewportFraction, 0.74);
    expect(pageView.pageSnapping, isFalse);
    final headerRect = tester.getRect(
      find.byKey(const ValueKey('tp-root-glass-header')),
    );
    final selectorRect = tester.getRect(daySelector);
    expect(selectorRect.top - headerRect.bottom, closeTo(TpSpacing.s2, 1));
    expect(
      tester.getSize(find.byKey(const ValueKey('trip-map-poi-drawer'))).height,
      TpBottomAccessory.compactHeight,
    );
    expect(mapConfig?.initialMaxZoom, isNull);
    expect(mapConfig?.initialZoom, 13);
    expect(mapConfig?.initialFitPoints, isEmpty);
    expect(mapConfig?.initialCenter?.latitude, closeTo(26.2155, 0.00001));
    expect(mapConfig?.initialCenter?.longitude, closeTo(127.7035, 0.00001));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-map-poi-drawer')),
        matching: find.byType(AnimatedContainer),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-map-poi-drawer')),
        matching: find.byType(GlassContainer),
      ),
      findsOneWidget,
    );

    // pins：只顯示 Day 1 且 master 座標非 null 的 2 筆
    expect(find.byKey(const ValueKey('map-pin-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-21')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-13')), findsNothing);

    // 底部水平 POI pages（時間 + 標題）。
    expect(find.byKey(const ValueKey('entry-card-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('poi-number-11')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('trip-map-poi-drawer')),
        matching: find.byType(Image),
      ),
      findsNothing,
    );
    expect(find.text('首里城'), findsOneWidget);
    expect(find.textContaining('09:00'), findsOneWidget);

    expect(find.byKey(const ValueKey('fake-trip-map-canvas')), findsOneWidget);
    expect(
      mapConfig?.markers
          .singleWhere((marker) => marker.id == 'map-pin-12')
          .glyph,
      '2',
    );
  });

  testWidgets('地圖 header 沒有任何 action 按鈕', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tp-root-glass-header')), findsOneWidget);
    // 「筆記」與時間軸 ⋯ 的 trip-action-notes 完全同功能，整顆 ⋯ 移除；
    // header 只留標題與行程切換鈕。
    expect(find.byKey(const ValueKey('trip-map-more-button')), findsNothing);
    expect(find.byKey(const ValueKey('trip-map-notes-button')), findsNothing);
    expect(
      tester
          .widget<TpRootGlassHeader>(find.byType(TpRootGlassHeader))
          .config
          .actions,
      isEmpty,
    );
  });

  testWidgets('縮短 POI 卡並露出相鄰卡，提示可左右滑動', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    final drawer = tester.getRect(
      find.byKey(const ValueKey('trip-map-poi-drawer')),
    );
    final neighbor = find.byKey(const ValueKey('entry-card-12'));
    expect(neighbor, findsOneWidget);
    final currentRect = tester.getRect(
      find.byKey(const ValueKey('entry-card-11')),
    );
    final neighborRect = tester.getRect(neighbor);
    expect(neighborRect.left, lessThan(drawer.right));
    expect(neighborRect.right, greaterThan(drawer.right));
    final visibleNeighborRatio =
        (drawer.right - neighborRect.left) / currentRect.width;
    expect(visibleNeighborRatio, greaterThan(0.30));
    expect(visibleNeighborRatio, lessThan(0.40));

    expect(
      find.descendant(of: neighbor, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
  });

  testWidgets('POI 卡片與玻璃膠囊保留水平 8pt、垂直 0（精簡單行）', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    final padding = tester.widget<Padding>(
      find.byKey(const ValueKey('trip-map-poi-card-padding-11')),
    );
    expect(
      padding.padding,
      const EdgeInsets.symmetric(horizontal: TpSpacing.s2),
    );
  });

  testWidgets('無座標日期維持城市 zoom，不以全行程座標縮成全日本', (tester) async {
    final coordinateLessDay = TripDay(
      id: 2,
      dayNum: 2,
      date: '2026-04-02',
      version: 1,
      timeline: [_entry(id: 21, title: '待確認景點', startTime: '10:00')],
    );
    final distantDay = TripDay(
      id: 3,
      dayNum: 3,
      date: '2026-04-03',
      version: 1,
      timeline: [
        _entry(
          id: 31,
          title: '東京車站',
          startTime: '09:00',
          lat: 35.681,
          lng: 139.767,
        ),
      ],
    );
    TripMapCanvasConfig? mapConfig;

    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, coordinateLessDay, distantDay],
        initialDayNum: 2,
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();

    expect(mapConfig?.initialZoom, 13);
    expect(mapConfig?.initialFitPoints, isEmpty);
    expect(mapConfig?.initialCenter?.latitude, 26.217);
    expect(mapConfig?.initialCenter?.longitude, 127.719);
  });

  testWidgets('切到 Day 2：只顯示該日內容且鏡頭維持 zoom 13', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    TripMapCanvasConfig? mapConfig;
    var attached = false;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        onMapConfig: (config) {
          mapConfig = config;
          if (attached) return;
          attached = true;
          config.controller.attach(nativeController);
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-card-11')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-11')), findsOneWidget);
    nativeController.moves.clear();

    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('active-entry-card-11')), findsNothing);
    expect(find.byKey(const ValueKey('active-entry-card-21')), findsNothing);
    expect(find.byKey(const ValueKey('preview-entry-card-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-11')), findsNothing);
    expect(find.text('美麗海水族館'), findsOneWidget);
    expect(find.text('首里城'), findsNothing);
    expect(mapConfig?.initialZoom, 13);
    expect(mapConfig?.initialCenter?.latitude, 26.694);
    expect(mapConfig?.initialCenter?.longitude, 127.878);
    expect(nativeController.moves, isNotEmpty);
    expect(nativeController.moves.last.zoom, 13);
    expect(nativeController.moves.last.point.latitude, 26.694);
    expect(nativeController.moves.last.point.longitude, 127.878);
  });

  testWidgets('全部顯示所有日期的 POI', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-pin-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-21')), findsOneWidget);
  });

  testWidgets('前景分支：選 DAY 寫入共用選取日', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 1);

    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 2);
  });

  testWidgets('選「全部」寫入獨立於未指定的共用狀態', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 0);
    expect(
      _containerOf(tester).read(selectedDayProvider).showsAllDaysFor('trip-1'),
      isTrue,
    );
  });

  testWidgets('背景分支處理到 days 重新 emit 也不寫入共用選取日', (tester) async {
    // riverpod 3 會在 TickerMode 關閉時 pause 訂閱，背景分支多半根本收不到 emit；
    // 但「emit 落在切到背景的同一批」時，暫停前就已標記 dirty 的畫面仍會以背景身分
    // 重建一次，並在其中處理新的 days —— 這一格才是共用狀態真正會被污染的縫。
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await tester.pumpWidget(
      _buildScreen(
        const [],
        daysStream: days.stream,
        initialDayNum: 2,
        branchActive: active,
      ),
    );
    days.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();
    expect(_sharedDayNum(tester), 2);

    // 使用者在前景改看 Day 1
    await tester.tap(find.byKey(const ValueKey('trip-map-day-1')));
    await tester.pumpAndSettle();
    expect(_sharedDayNum(tester), 1);

    // SWR 第二段 emit 給出新的 list，同一批切到背景：保留仍有效的 Day 1，
    // 背景分支也不得把這次資料更新寫進共用狀態。
    days.add([_dayOne, _dayTwo]);
    active.value = false;
    await tester.pumpAndSettle();

    expect(_sharedDayNum(tester), 1);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  });

  testWidgets('查詢參數缺席時採用共用選取日', (tester) async {
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialSelectedDay: const SelectedTripDay(tripId: 'trip-1', dayNum: 2),
      ),
    );
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 2);
  });

  testWidgets('查詢參數缺席時可從共用「全部」還原地圖', (tester) async {
    await tester.pumpWidget(
      _buildScreen([
        _dayOne,
        _dayTwo,
      ], initialSelectedDay: const SelectedAllDays(tripId: 'trip-1')),
    );
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 0);
  });

  testWidgets('查詢日期優先於停留點深連結', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialDayNum: 1,
        initialEntryId: 21,
        nativeController: nativeController,
      ),
    );
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 1);
    expect(nativeController.fits, isNotEmpty);
    expect(
      nativeController.fits.last.map((point) => point.latitude),
      everyElement(lessThan(26.3)),
    );
  });

  testWidgets('地圖行程標題採用詳情標題，與時間軸一致', (tester) async {
    await tester.pumpWidget(
      _buildScreen([
        _dayOne,
      ], detail: const Trip(id: 'trip-1', name: '沖繩', title: '完整行程標題')),
    );
    await tester.pumpAndSettle();

    expect(find.text('完整行程標題'), findsOneWidget);
  });

  testWidgets('深連結 day 優先於共用選取日', (tester) async {
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        initialDayNum: 1,
        initialSelectedDay: const SelectedTripDay(tripId: 'trip-1', dayNum: 2),
      ),
    );
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 1);
    expect(_sharedDayNum(tester), 1);
  });

  testWidgets('切換行程後不殘留前一個行程的共用選取日', (tester) async {
    await tester.pumpWidget(
      _buildScreen([
        _dayOne,
        _dayTwo,
      ], initialSelectedDay: const SelectedTripDay(tripId: 'tokyo', dayNum: 2)),
    );
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 1);
  });

  testWidgets('切回前景時接住其他 tab 變更的共用選取日', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], branchActive: active),
    );
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 1);

    final container = _containerOf(tester);
    active.value = false;
    await tester.pumpAndSettle();
    container
        .read(selectedDayProvider.notifier)
        .select(tripId: 'trip-1', dayNum: 2);
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 1);

    active.value = true;
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 2);
  });

  testWidgets('前景時選「全部」，離開再回來仍維持「全部」', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], branchActive: active),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 0);

    active.value = false;
    await tester.pumpAndSettle();
    active.value = true;
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 0);
  });

  testWidgets('地圖選「全部」後，背景時間軸改日不會覆蓋地圖選取', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], branchActive: active),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();

    active.value = false;
    await tester.pumpAndSettle();
    _containerOf(
      tester,
    ).read(selectedDayProvider.notifier).select(tripId: 'trip-1', dayNum: 2);
    await tester.pumpAndSettle();
    active.value = true;
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 0);
  });

  testWidgets('行程地圖自己宣告媒體背景 scope,不靠 shell', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    expect(
      TpMediaBackdropScope.of(tester.element(find.byType(TpBottomAccessory))),
      isTrue,
    );
  });

  testWidgets('days 重新 emit(SWR 第二段)時保留使用者剛點的 DAY,不退回也不寫回', (tester) async {
    final days = StreamController<List<TripDay>>();
    addTearDown(days.close);
    await tester.pumpWidget(
      _buildScreen(const [], daysStream: days.stream, initialDayNum: 1),
    );
    days.add([_dayOne, _dayTwo]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pumpAndSettle();
    expect(_mapSelectorTabIndex(tester), 2);
    expect(_sharedDayNum(tester), 2);

    days.add([_dayOne, _dayTwo]); // 新的 list identity,內容相同
    await tester.pumpAndSettle();

    expect(_mapSelectorTabIndex(tester), 2, reason: '不從 initialDayNum 重算');
    expect(_sharedDayNum(tester), 2, reason: '不把退回寫進共用狀態');
  });

  testWidgets('地圖與時間軸來回兩次仍一致(第二次共用值相同也要接手)', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], branchActive: active),
    );
    await tester.pumpAndSettle();
    final notifier = _containerOf(tester).read(selectedDayProvider.notifier);

    for (var round = 1; round <= 2; round++) {
      await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
      await tester.pumpAndSettle();
      expect(_mapSelectorTabIndex(tester), 2, reason: '第 $round 回合點 DAY 2');

      active.value = false;
      await tester.pumpAndSettle();
      notifier.select(tripId: 'trip-1', dayNum: 1); // 時間軸捲到 DAY 1
      active.value = true;
      await tester.pumpAndSettle();
      expect(
        _mapSelectorTabIndex(tester),
        1,
        reason: '第 $round 回合回到地圖要跟上 DAY 1',
      );
    }
  });

  testWidgets('相鄰景點使用 /route 幾何繪製 Google polyline', (tester) async {
    final repository = _StubMapRepository();
    await tester.pumpWidget(_buildScreen([_dayOne], mapRepository: repository));
    await tester.pumpAndSettle();

    expect(repository.calls, 1);
    expect(find.byKey(const ValueKey('map-route-day-route-0')), findsOneWidget);
  });

  testWidgets('部分路線載入失敗不顯示提示，其他路線照常顯示', (tester) async {
    final repository = _FlakyMapRepository();
    await tester.pumpWidget(
      _buildScreen([_flightDay], mapRepository: repository),
    );
    await tester.pumpAndSettle();

    expect(repository.calls, 2);
    expect(find.byKey(const ValueKey('trip-map-route-error')), findsNothing);
    expect(find.text('重試'), findsNothing);
    expect(find.byKey(const ValueKey('map-route-day-route-0')), findsNothing);
    expect(find.byKey(const ValueKey('map-route-day-route-1')), findsOneWidget);
  });

  testWidgets('一天跨兩國時框住所有地點，不停在平均位置', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    await tester.pumpWidget(
      _buildScreen(
        [_flightDay],
        initialDayNum: 1,
        nativeController: nativeController,
      ),
    );
    await tester.pumpAndSettle();

    expect(nativeController.moves, isEmpty);
    expect(nativeController.fits.last, const [
      TripMapPoint(25.08, 121.23),
      TripMapPoint(34.86, 136.81),
      TripMapPoint(35.17, 136.88),
    ]);
  });

  testWidgets('路線遇地圖查詢額度用完時提示額度訊息與恢復日期', (tester) async {
    final repository = _QuotaExhaustedMapRepository();
    await tester.pumpWidget(_buildScreen([_dayOne], mapRepository: repository));
    await tester.pumpAndSettle();

    expect(find.text('本月查詢額度已用完，1 月 1 日恢復'), findsOneWidget);
  });

  testWidgets('路線載入圈帶有語意標籤', (tester) async {
    final repository = _DelayedSecondRouteRepository();
    final handle = tester.ensureSemantics();
    final secondDay = TripDay(
      id: 2,
      dayNum: 2,
      version: 1,
      timeline: [
        _entry(id: 21, title: '首里城', lat: 26.217, lng: 127.719),
        _entry(id: 22, title: '國際通', lat: 26.214, lng: 127.688),
      ],
    );
    await tester.pumpWidget(
      _buildScreen([_dayOne, secondDay], mapRepository: repository),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pump();

    expect(find.bySemanticsLabel('路線載入中'), findsOneWidget);
    repository.secondRoute.complete(
      const TripRouteResult(
        polyline: [
          TripRoutePoint(lat: 26.217, lng: 127.719),
          TripRoutePoint(lat: 26.214, lng: 127.688),
        ],
        durationSeconds: 600,
        distanceMeters: 4200,
      ),
    );
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('切換 Day 時立即移除前一日 route，再等待新 route', (tester) async {
    final repository = _DelayedSecondRouteRepository();
    final secondDay = TripDay(
      id: 2,
      dayNum: 2,
      version: 1,
      timeline: [
        _entry(id: 21, title: '首里城', lat: 26.217, lng: 127.719),
        _entry(id: 22, title: '國際通', lat: 26.214, lng: 127.688),
      ],
    );
    await tester.pumpWidget(
      _buildScreen([_dayOne, secondDay], mapRepository: repository),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-route-day-route-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('trip-map-day-2')));
    await tester.pump();

    expect(repository.calls, 2);
    expect(find.byKey(const ValueKey('map-route-day-route-0')), findsNothing);

    repository.secondRoute.complete(
      TripRouteResult(
        polyline: const [
          TripRoutePoint(lat: 26.217, lng: 127.719),
          TripRoutePoint(lat: 26.214, lng: 127.688),
        ],
        durationSeconds: 600,
        distanceMeters: 4200,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-route-day-route-0')), findsOneWidget);
  });

  testWidgets('指定 initialEntryId：初始顯示該停留點所在天', (tester) async {
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], initialEntryId: 21),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-pin-21')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-11')), findsNothing);
    expect(find.byKey(const ValueKey('map-pin-12')), findsNothing);
    expect(find.text('美麗海水族館'), findsOneWidget);
    expect(find.text('首里城'), findsNothing);
  });

  testWidgets('點目前 entry card：地圖移至該 pin 且不 crash', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-card-11')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('map-pin-11')), findsOneWidget);
  });

  testWidgets('點選 POI 後鏡頭維持城市 zoom 13', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    var attached = false;

    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        onMapConfig: (config) {
          if (attached) return;
          attached = true;
          config.controller.attach(nativeController);
        },
      ),
    );
    await tester.pumpAndSettle();
    nativeController.moves.clear();

    await tester.tap(find.byKey(const ValueKey('entry-card-11')));
    await tester.pumpAndSettle();

    expect(nativeController.moves.single.zoom, 13);
  });

  testWidgets('POI 卡顯示起訖時間與獨立分類，不顯示停留進度與箭頭', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('entry-card-11'));
    expect(
      find.descendant(of: card, matching: find.textContaining('09:00 - 10:30')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('景點')),
      findsOneWidget,
    );
    expect(find.textContaining('停留 1 /'), findsNothing);
    expect(
      find.descendant(
        of: card,
        matching: find.byIcon(CupertinoIcons.arrow_right),
      ),
      findsNothing,
    );
  });

  testWidgets('POI 卡將原始分類本地化，缺少時間時顯示明確狀態', (tester) async {
    final day = TripDay(
      id: 4,
      dayNum: 1,
      version: 1,
      timeline: [
        _entry(
          id: 41,
          title: '海上活動',
          category: 'sports_activity',
          lat: 26.2,
          lng: 127.7,
        ),
        _entry(
          id: 42,
          title: '空白分類餐廳',
          category: ' ',
          type: 'restaurant',
          lat: 26.21,
          lng: 127.71,
        ),
      ],
    );

    await tester.pumpWidget(_buildScreen([day]));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('entry-card-41'));
    expect(
      find.descendant(of: card, matching: find.textContaining('時間未設定')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('運動活動')),
      findsOneWidget,
    );
    expect(find.text('sports_activity'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('entry-card-42')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.key == const ValueKey('entry-card-meta-42') &&
              w.textSpan!.toPlainText().endsWith('餐廳'),
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('POI 卡相容 legacy time，缺少結束時間時不製造假區間', (tester) async {
    final day = TripDay(
      id: 5,
      dayNum: 1,
      version: 1,
      timeline: [
        _entry(id: 51, title: '舊格式時間', time: '07:45', lat: 26.2, lng: 127.7),
        _entry(
          id: 52,
          title: '尚未排定結束',
          startTime: '08:00',
          endTime: ' ',
          lat: 26.21,
          lng: 127.71,
        ),
      ],
    );

    await tester.pumpWidget(_buildScreen([day]));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('entry-card-51')),
        matching: find.textContaining('07:45'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('entry-card-52')),
        matching: find.textContaining('08:00'),
      ),
      findsOneWidget,
    );
    expect(find.text('時間未設定'), findsNothing);
  });

  testWidgets('marker 點擊與左右滑卡會雙向同步地圖聚焦', (tester) async {
    TripMapCanvasConfig? mapConfig;
    final nativeController = _FakeTripMapPlatformController();
    var attached = false;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        onMapConfig: (config) {
          mapConfig = config;
          if (attached) return;
          attached = true;
          config.controller.attach(nativeController);
        },
      ),
    );
    await tester.pumpAndSettle();
    nativeController.moves.clear();

    await tester.tap(find.byKey(const ValueKey('map-pin-12')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-12')), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    expect(nativeController.moves, hasLength(1));
    nativeController.moves.clear();

    await tester.drag(find.byType(PageView), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-11')), findsOneWidget);
    expect(nativeController.moves, hasLength(1));
    expect(nativeController.moves.single.zoom, 13);
    expect(nativeController.moves.single.point.latitude, 26.217);
    expect(nativeController.moves.single.point.longitude, 127.719);
    final first = mapConfig!.markers.singleWhere(
      (marker) => marker.id == 'map-pin-11',
    );
    final second = mapConfig!.markers.singleWhere(
      (marker) => marker.id == 'map-pin-12',
    );
    expect(first.zIndex, greaterThan(second.zIndex));
  });

  testWidgets('Day 沒有 POI 時隱藏底部配件並顯示地圖內空狀態', (tester) async {
    TripMapCanvasConfig? mapConfig;
    final emptyDay = TripDay(id: 7, dayNum: 1, version: 1, timeline: const []);

    await tester.pumpWidget(
      _buildScreen([emptyDay], onMapConfig: (config) => mapConfig = config),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-map-poi-drawer')), findsNothing);
    expect(find.byType(PageView), findsNothing);
    expect(find.text('此範圍尚無地點座標'), findsOneWidget);
    expect(
      mapConfig!.initialPadding.bottom,
      TpRootTabGeometry.expandedHeightFor(0) + TpSpacing.s6,
    );
  });

  testWidgets('無座標 POI 仍可透過水平滑動到達', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('active-entry-card-13')), findsOneWidget);
    expect(find.text('自由活動'), findsOneWidget);
    expect(find.textContaining('尚無位置'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-13')), findsNothing);
  });

  testWidgets('map padding 避讓固定 POI accessory 與 root tab', (tester) async {
    const bottomInset = 34.0;
    TripMapCanvasConfig? mapConfig;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        viewPadding: const EdgeInsets.only(bottom: bottomInset),
        onMapConfig: (config) => mapConfig = config,
      ),
    );
    await tester.pumpAndSettle();

    final expectedRootClearance = TpRootTabGeometry.expandedHeightFor(
      bottomInset,
    );
    expect(
      mapConfig!.initialPadding.bottom,
      greaterThanOrEqualTo(
        TpBottomAccessory.compactHeight +
            expectedRootClearance +
            TpRootTabGeometry.bandExtraHeight,
      ),
    );
    final drawerRect = tester.getRect(
      find.byKey(const ValueKey('trip-map-poi-drawer')),
    );
    expect(
      tester.view.physicalSize.height / tester.view.devicePixelRatio -
          drawerRect.bottom,
      expectedRootClearance + TpRootTabGeometry.bandExtraHeight,
    );
  });

  testWidgets('真實浮動 root tab 下 POI accessory 避開帶狀遮蔽（16pt 間距）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        viewPadding: const EdgeInsets.only(bottom: 34),
        withRootTab: true,
      ),
    );
    await tester.pumpAndSettle();

    final poi = tester.getRect(
      find.byKey(const ValueKey('trip-map-poi-drawer')),
    );
    final rootTab = tester.getRect(
      find.byKey(const ValueKey('apple-root-tab-bar')),
    );
    final accessoryContext = tester.element(find.byType(TpBottomAccessory));
    expect(MediaQuery.paddingOf(accessoryContext).bottom, rootTab.height);
    expect(
      poi.bottom,
      lessThanOrEqualTo(rootTab.top - TpRootTabGeometry.bandExtraHeight),
    );
  });

  testWidgets('地圖樣式與定位合成同一顆直式膠囊，每格 44×44', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final capsule = find.byKey(const ValueKey('tp-toolbar-action-group'));
    expect(capsule, findsOneWidget);
    final type = find.byKey(const ValueKey('trip-map-type-button'));
    final locate = find.byKey(const ValueKey('trip-map-locate-button'));
    for (final button in [type, locate]) {
      expect(find.descendant(of: capsule, matching: button), findsOneWidget);
      expect(tester.getSize(button), const Size.square(TpSpacing.tapMin));
    }
    final outer = tester.getRect(capsule);
    expect(outer.size, const Size(TpSpacing.tapMin, TpSpacing.tapMin * 2));
    expect(tester.getRect(type).topLeft, outer.topLeft);
    expect(tester.getRect(locate).bottomRight, outer.bottomRight);
    expect(
      tester.widget<GlassButtonGroup>(capsule).borderRadius,
      TpSpacing.tapMin / 2,
    );
  });

  testWidgets('直排放不下時，同一顆膠囊改橫排', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final capsule = find.byKey(const ValueKey('tp-toolbar-action-group'));
    final type = tester.getRect(
      find.byKey(const ValueKey('trip-map-type-button')),
    );
    final locate = tester.getRect(
      find.byKey(const ValueKey('trip-map-locate-button')),
    );
    expect(tester.getSize(capsule).height, TpSpacing.tapMin);
    expect(type.top, locate.top);
    expect(type.right, lessThanOrEqualTo(locate.left));
  });

  testWidgets('320×568 與 135% 文字使用 accessibility rail 且 selector 不撞定位鈕', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildScreen([_dayOne], textScaler: const TextScaler.linear(1.35)),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('trip-map-poi-drawer'))).height,
      closeTo(110, 0.01),
    );
    final selector = tester.getRect(
      find.byKey(const ValueKey('trip-map-day-selector')),
    );
    final locate = tester.getRect(
      find.byKey(const ValueKey('trip-map-locate-button')),
    );
    expect(selector.bottom, lessThanOrEqualTo(locate.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('320×568 與 200% 文字不溢出 POI rail', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildScreen([_dayOne], textScaler: const TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('preview-entry-card-11')), findsOneWidget);
    for (final key in ['entry-card-title-11', 'entry-card-meta-11']) {
      final text = tester.widget<Text>(find.byKey(ValueKey(key)));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNull);
    }
  });

  testWidgets('最大 Accessibility Size 不溢出 POI rail', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildScreen([_dayOne], textScaler: const TextScaler.linear(3)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('preview-entry-card-11')), findsOneWidget);
  });

  testWidgets('長行程不顯示頁碼計數也不會水平溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final manyStops = TripDay(
      id: 9,
      dayNum: 1,
      date: '2026-04-01',
      version: 1,
      timeline: [
        for (var i = 0; i < 40; i++)
          _entry(
            id: 100 + i,
            title: '停留點 ${i + 1}',
            startTime: '09:00',
            lat: 26.2 + i / 1000,
            lng: 127.7 + i / 1000,
          ),
      ],
    );

    await tester.pumpWidget(_buildScreen([manyStops]));
    await tester.pumpAndSettle();

    expect(find.text('1 / 40'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('POI 卡片列下方沒有頁碼點那一排', (tester) async {
    await tester.pumpWidget(_buildScreen([_dayOne]));
    await tester.pumpAndSettle();

    final accessory = tester.getRect(
      find.byKey(const ValueKey('tp-bottom-accessory')),
    );
    final card = tester.getRect(find.byKey(const ValueKey('entry-card-11')));
    // 卡片與 accessory 底緣只剩 pager 的垂直 padding，不再為頁碼點多留一排。
    expect(accessory.bottom - card.bottom, lessThanOrEqualTo(TpSpacing.s1));
    expect(find.text('1 / 1'), findsNothing);
  });

  testWidgets('地圖樣式選單可切換路線圖、衛星與混合，並標示目前選擇', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_buildScreen([_dayOne, _dayTwo]));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('map-style-roadmap')), findsOneWidget);
    expect(find.bySemanticsLabel('地圖樣式，目前為路線圖'), findsOneWidget);

    var current = 'roadmap';
    for (final (style, label) in [
      ('satellite', '衛星'),
      ('hybrid', '混合'),
      ('roadmap', '路線圖'),
    ]) {
      await tester.tap(find.byKey(const ValueKey('trip-map-type-button')));
      await tester.pumpAndSettle();
      for (final option in ['roadmap', 'satellite', 'hybrid']) {
        expect(
          tester
              .getSemantics(find.byKey(ValueKey('trip-map-type-$option')))
              .flagsCollection
              .isSelected,
          option == current ? Tristate.isTrue : Tristate.isFalse,
          reason: '目前是 $current，檢查 $option',
        );
      }
      await tester.tap(find.byKey(ValueKey('trip-map-type-$style')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('map-style-$style')), findsOneWidget);
      final trigger = tester
          .getSemantics(find.byIcon(CupertinoIcons.layers_alt))
          .getSemanticsData();
      expect(
        [trigger.label, trigger.value, trigger.tooltip].join(),
        '地圖樣式，目前為$label',
        reason: '讀屏只唸一次目前樣式',
      );
      expect(trigger.flagsCollection.isButton, isTrue);
      expect(find.byKey(const ValueKey('trip-map-type-hybrid')), findsNothing);
      current = style;
    }
    semantics.dispose();
  });

  testWidgets('切換地圖樣式後標記、路線、所在位置、選取的停留點與鏡頭都不變', (tester) async {
    late TripMapCanvasConfig config;
    final platform = _FakeTripMapPlatformController();
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        locationService: _FakeLocationService(),
        nativeController: platform,
        onMapConfig: (value) => config = value,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-map-locate-button')));
    await tester.pumpAndSettle();
    config.markers.singleWhere((marker) => marker.id == 'map-pin-12').onTap!();
    await tester.pumpAndSettle();

    List<Object?> snapshot() => [
      for (final marker in config.markers) ...[
        marker.id,
        marker.point,
        marker.style,
        marker.title,
        marker.zIndex,
      ],
      for (final route in config.routes) ...[
        route.id,
        ...route.points,
        route.color,
        route.strokeWidth,
        route.opacity,
        route.dashed,
      ],
      config.initialPadding,
      platform.moves.length,
    ];
    final before = snapshot();
    expect(before, contains('map-pin-12'));
    expect(before, contains('trip-map-user-location'));
    expect(before, contains('day-route-0'));

    for (final style in ['satellite', 'hybrid', 'roadmap']) {
      await tester.tap(find.byKey(const ValueKey('trip-map-type-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('trip-map-type-$style')));
      await tester.pumpAndSettle();
      expect(config.tilePreset.style.name, style);
      expect(snapshot(), before, reason: '切到 $style');
      expect(
        find.byKey(const ValueKey('active-entry-card-12')),
        findsOneWidget,
      );
      expect(_mapSelectorTabIndex(tester), 1);
    }
  });

  for (final (size, textScale) in [
    (const Size(393, 852), 1.0),
    (const Size(393, 852), 3.2),
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(375, 667), 3.2),
    (const Size(1024, 1366), 1.0),
  ]) {
    testWidgets('${size.width.round()}×${size.height.round()}、字級 $textScale：'
        '地圖控制鈕不互疊，也不擋住版權標示、提示與底部卡片', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final day in [
        _dayOne,
        TripDay(id: 9, dayNum: 1, version: 1, timeline: const []),
      ]) {
        late TripMapCanvasConfig config;
        await tester.pumpWidget(
          KeyedSubtree(
            key: UniqueKey(),
            child: _buildScreen(
              [day],
              textScaler: TextScaler.linear(textScale),
              viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
              mapRepository: _QuotaExhaustedMapRepository(),
              onMapConfig: (value) => config = value,
            ),
          ),
        );
        await tester.pumpAndSettle();
        Rect rect(String key) => tester.getRect(find.byKey(ValueKey(key)));
        final controls = {
          '地圖樣式': rect('trip-map-type-button'),
          '定位': rect('trip-map-locate-button'),
        };
        final others = {
          'Day 列': rect('trip-map-day-selector'),
          if (day == _dayOne) ...{
            '底部卡片': rect('trip-map-poi-drawer'),
            '路線錯誤': tester.getRect(
              find.ancestor(
                of: find.byKey(const ValueKey('trip-map-route-retry')),
                matching: find.byType(TpNavigationGlassTitleSurface),
              ),
            ),
          } else
            '空狀態': tester.getRect(
              find.ancestor(
                of: find.text('此範圍尚無地點座標'),
                matching: find.byType(TpNavigationGlassTitleSurface),
              ),
            ),
          '版權標示': Rect.fromLTRB(
            0,
            size.height - config.initialPadding.bottom,
            size.width,
            size.height,
          ),
        };
        expect(controls['地圖樣式']!.overlaps(controls['定位']!), isFalse);
        for (final MapEntry(key: name, value: control) in controls.entries) {
          expect(control.width, greaterThanOrEqualTo(TpSpacing.tapMin));
          expect(control.height, greaterThanOrEqualTo(TpSpacing.tapMin));
          expect(
            config.initialPadding.top,
            greaterThanOrEqualTo(control.bottom),
            reason: '指北針會壓到$name',
          );
          for (final MapEntry(key: other, value: target) in others.entries) {
            expect(
              control.overlaps(target),
              isFalse,
              reason: '$name $control 壓到$other $target',
            );
          }
        }
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('定位按鈕：取得目前位置後顯示 user marker', (tester) async {
    final locationService = _FakeLocationService();
    await tester.pumpWidget(
      _buildScreen([_dayOne, _dayTwo], locationService: locationService),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-map-locate-button')));
    await tester.pumpAndSettle();

    expect(locationService.calls, 1);
    expect(
      find.byKey(const ValueKey('trip-map-user-location')),
      findsOneWidget,
    );
  });

  testWidgets('定位受限制時只在點擊後顯示可理解的設定入口', (tester) async {
    final locationService = _RestrictedLocationService();
    final settingsTargets = <TripMapLocationSettingsTarget>[];
    var settingsCalls = 0;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        locationService: locationService,
        locationSettingsOpener: (target) async {
          settingsTargets.add(target);
          settingsCalls++;
          if (settingsCalls == 1) return false;
          throw StateError('platform failure');
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(locationService.calls, 0);
    expect(find.text('開啟設定'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('trip-map-locate-button')));
    await tester.pumpAndSettle();

    expect(locationService.calls, 1);
    expect(find.text('定位權限遭拒或受限制，請前往「設定」允許定位'), findsOneWidget);
    expect(find.text('開啟設定'), findsOneWidget);

    await tester.tap(find.text('開啟設定'));
    await tester.pumpAndSettle();

    expect(settingsTargets, [TripMapLocationSettingsTarget.application]);
    expect(find.text('無法自動開啟設定，請手動前往系統「設定」允許定位'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(settingsCalls, 2);
    expect(tester.takeException(), isNull);
    expect(find.text('無法自動開啟設定，請手動前往系統「設定」允許定位'), findsOneWidget);
  });

  testWidgets('定位服務未開啟時導向定位服務設定', (tester) async {
    final targets = <TripMapLocationSettingsTarget>[];
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne],
        locationService: _RestrictedLocationService(
          settingsTarget: TripMapLocationSettingsTarget.locationService,
        ),
        locationSettingsOpener: (target) async {
          targets.add(target);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-map-locate-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('開啟設定'));
    await tester.pumpAndSettle();

    expect(targets, [TripMapLocationSettingsTarget.locationService]);
    expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
  });

  testWidgets('行程切換選單：可從地圖切到另一個行程', (tester) async {
    final nativeController = _FakeTripMapPlatformController();
    TripMapController? attachedController;
    await tester.pumpWidget(
      _buildScreen(
        [_dayOne, _dayTwo],
        renderSelectedTripMap: true,
        onMapConfig: (config) {
          if (identical(attachedController, config.controller)) return;
          attachedController = config.controller;
          config.controller.attach(nativeController);
        },
        trips: const [
          TripSummary(tripId: 'trip-1', name: 'okinawa', title: '沖繩家族旅行'),
          TripSummary(tripId: 'trip-2', name: 'tokyo', title: '東京週末'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-map-trip-picker')));
    await tester.pumpAndSettle();
    final sheet = tester.widget<GlassModalSheetScaffold>(
      find.byType(GlassModalSheetScaffold),
    );
    expect(find.text('切換行程'), findsOneWidget);
    expect(find.byTooltip('取消'), findsOneWidget);
    expect(find.text('完成'), findsNothing);
    expect(find.byType(TabBar), findsNothing);
    expect(sheet.initialState, GlassSheetState.full);
    expect(
      find.byKey(const ValueKey('trip-picker-item-trip-2')).hitTestable(),
      findsOneWidget,
    );
    expect(sheet.showDragIndicator, isFalse);

    nativeController.fits.clear();
    await tester.tap(find.byKey(const ValueKey('trip-picker-item-trip-2')));
    await tester.pumpAndSettle();

    expect(find.text('東京週末'), findsOneWidget);
    expect(nativeController.fits, isNotEmpty);
  });

  testWidgets('全部 entry 無座標：仍渲染地圖與 POI page', (tester) async {
    final dayWithoutCoordinates = TripDay(
      id: 3,
      dayNum: 1,
      version: 1,
      timeline: [_entry(id: 31, title: '自由活動', startTime: '10:00')],
    );
    await tester.pumpWidget(_buildScreen([dayWithoutCoordinates]));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fake-trip-map-canvas')), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-entry-card-31')), findsOneWidget);
    expect(find.text('自由活動'), findsOneWidget);
    expect(find.textContaining('尚無位置'), findsOneWidget);
  });
}
