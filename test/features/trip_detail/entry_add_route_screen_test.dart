import 'dart:async';
import 'dart:ui' show Tristate;
import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/ui/tp_progress_bar.dart';
import 'package:tripline/ui/tp_chip.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/adaptive.dart' show AppTaskSheetPage;
import 'package:tripline/api/favorites_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/trip_detail/entry_add_route_screen.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/place_details.dart';
import 'package:tripline/models/place_prediction.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../support/picker_map.dart';

class _MockTripRepository extends Mock implements TripRepository {}

class _MockPoiRepository extends Mock implements PoiRepository {}

class _MockFavoritesRepository extends Mock implements FavoritesRepository {}

const _days = [
  TripDay(id: 1, dayNum: 1, title: '抵達', version: 0),
  TripDay(id: 2, dayNum: 2, title: '市區', version: 0),
];

const _favorites = [
  PoiFavorite(
    id: 9,
    userId: 'user-1',
    poiId: 91,
    favoritedAt: '2026-07-01T00:00:00.000Z',
    poiName: '首里城',
    poiAddress: '沖繩縣那霸市首里金城町',
    poiType: 'tourist_attraction',
    poiLat: 26.217,
    poiLng: 127.719,
  ),
];

const _mixedFavorites = [
  PoiFavorite(
    id: 10,
    userId: 'user-1',
    poiId: 101,
    favoritedAt: '2026-07-01T00:00:00.000Z',
    poiName: '牧志市場',
    poiAddress: '沖繩縣那霸市松尾',
    poiType: 'restaurant',
  ),
  PoiFavorite(
    id: 11,
    userId: 'user-1',
    poiId: 102,
    favoritedAt: '2026-07-02T00:00:00.000Z',
    poiName: '那霸飯店',
    poiAddress: '沖繩縣那霸市',
    poiType: 'hotel',
  ),
];

/// 記下畫面給地圖的設定與每次移動；[drag] 模擬手指拖動後停下。
Widget _buildScreen(
  _MockTripRepository repo, {
  PickerMap? map,
  _MockPoiRepository? poiRepo,
  _MockFavoritesRepository? favoritesRepo,
  int initialDayNum = 2,
  EntryAddMode initialMode = EntryAddMode.custom,
  String? initialRegion,
  bool useRepositoryDays = false,
  List<TripDay> days = _days,
  void Function()? onDaysBuild,
  TextScaler? textScaler,
}) {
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
          fallbackLocation: '/trips/trip-1',
          child: EntryAddRouteScreen(
            tripId: 'trip-1',
            initialDayNum: initialDayNum,
            initialMode: initialMode,
            initialRegion: initialRegion,
            mapBuilder: (map ?? PickerMap()).build,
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
      if (poiRepo != null) poiRepositoryProvider.overrideWithValue(poiRepo),
      if (favoritesRepo != null)
        favoritesRepositoryProvider.overrideWithValue(favoritesRepo),
      if (!useRepositoryDays)
        tripDaysProvider('trip-1').overrideWith((ref) {
          onDaysBuild?.call();
          return Stream.value(days);
        }),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: router,
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: child!,
            ),
    ),
  );
}

void _stubResolvePlace(
  _MockPoiRepository poiRepo, {
  PlaceDetails Function(String placeId)? detailsFor,
}) {
  when(() => poiRepo.resolvePlace(any())).thenAnswer((invocation) async {
    final placeId = invocation.positionalArguments.first as String;
    return detailsFor?.call(placeId) ?? PlaceDetails(placeId: placeId);
  });
}

void _stubAdd(_MockTripRepository repo) => when(
  () => repo.addEntryToDay(
    tripId: any(named: 'tripId'),
    dayNum: any(named: 'dayNum'),
    title: any(named: 'title'),
    note: any(named: 'note'),
    poiType: any(named: 'poiType'),
    lat: any(named: 'lat'),
    lng: any(named: 'lng'),
    startTime: any(named: 'startTime'),
    endTime: any(named: 'endTime'),
    source: any(named: 'source'),
  ),
).thenAnswer((_) async {});

void _stubAddress(
  _MockPoiRepository poiRepo, {
  List<PlacePrediction> predictions = const [
    PlacePrediction(
      placeId: 'shuri',
      primaryText: '首里城公園',
      secondaryText: '那霸市首里金城町 1-2',
    ),
  ],
}) => when(
  () => poiRepo.autocompletePlaces(
    q: any(named: 'q'),
    sessionToken: any(named: 'sessionToken'),
    regionCode: any(named: 'regionCode'),
  ),
).thenAnswer((_) async => predictions);

Finder get _submit => find.byKey(const ValueKey('entry-add-submit'));

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final field = find.byKey(ValueKey(key));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _lookUp(WidgetTester tester, String address) async {
  await _enter(tester, 'custom-stop-address', address);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

void main() {
  // 手機寬、夠高：整張表單同時在畫面上，不必在每個測試裡捲動。
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(390, 1800);
    view.devicePixelRatio = 1;
    addTearDown(view.reset);
  });

  setUpAll(
    () => registerFallbackValue(const PoiSearchResult(placeId: 'x', name: 'x')),
  );

  testWidgets('AX 字級篩選 chip 列高度跟著字級放大,不裁切', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => const []);

    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        initialMode: EntryAddMode.search,
        textScaler: const TextScaler.linear(3),
      ),
    );
    await tester.pumpAndSettle();

    final list = find.byKey(const ValueKey('entry-add-category-list'));
    expect(tester.getSize(list).height, greaterThanOrEqualTo(44 * 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Day 初載失敗顯示友善錯誤，原地重試後取得日期', (tester) async {
    final repo = _MockTripRepository();
    var reads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) {
      reads++;
      return reads == 1
          ? Stream<List<TripDay>>.error(Exception('internal-day-error'))
          : Stream.value(const [
              TripDay(id: 3, dayNum: 3, date: '2026-10-03', version: 0),
            ]);
    });

    await tester.pumpWidget(
      _buildScreen(
        repo,
        initialMode: EntryAddMode.search,
        useRepositoryDays: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(reads, 1);
    expect(find.text('日期載入失敗，請檢查網路後再試'), findsOneWidget);
    expect(find.textContaining('internal-day-error'), findsNothing);
    expect(find.text('重試'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(reads, 2);
    expect(find.text('Day 3 · 2026-10-03'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('entry-add-search-field')),
      findsOneWidget,
    );
    expect(find.text('重試'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空日期快取後載入失敗可原地重試，不誤報行程尚無日期', (tester) async {
    final repo = _MockTripRepository();
    final initial = StreamController<List<TripDay>>();
    addTearDown(initial.close);
    var reads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) {
      reads++;
      return reads == 1 ? initial.stream : Stream.value(_days);
    });

    await tester.pumpWidget(_buildScreen(repo, useRepositoryDays: true));
    initial.add(const <TripDay>[]);
    await tester.pumpAndSettle();
    expect(find.text('此行程尚無日期，請先回行程頁建立日期。'), findsOneWidget);

    initial.addError(Exception('private-day-load-error'));
    await tester.pumpAndSettle();
    expect(find.text('日期載入失敗，請檢查網路後再試'), findsOneWidget);
    expect(find.text('此行程尚無日期，請先回行程頁建立日期。'), findsNothing);
    expect(find.textContaining('private-day-load-error'), findsNothing);
    expect(find.text('重試'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Day 2'), findsOneWidget);
    expect(find.text('日期載入失敗，請檢查網路後再試'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自訂停留點草稿切換搜尋與收藏後仍保留', (tester) async {
    final favoritesRepo = _MockFavoritesRepository();
    when(
      () => favoritesRepo.fetchFavorites(),
    ).thenAnswer((_) async => _favorites);
    await tester.pumpWidget(
      _buildScreen(_MockTripRepository(), favoritesRepo: favoritesRepo),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '未送出的自訂停留點',
    );
    await tester.pump();
    expect(find.text('未送出的自訂停留點'), findsOneWidget);

    await tester.ensureVisible(find.text('搜尋'));
    await tester.tap(find.text('搜尋'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('entry-add-search-field')),
      findsOneWidget,
    );
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('首里城'), findsOneWidget);

    await tester.tap(find.text('自訂'));
    await tester.pumpAndSettle();
    expect(find.text('未送出的自訂停留點'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Day 更新失敗與重試保留三模式草稿及選取日期', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    final favoritesRepo = _MockFavoritesRepository();
    final source = StreamController<List<TripDay>>();
    addTearDown(source.close);
    var reads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) {
      reads++;
      return reads == 1 ? source.stream : Stream.value(_days);
    });
    when(
      () => favoritesRepo.fetchFavorites(),
    ).thenAnswer((_) async => _favorites);
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [PoiSearchResult(placeId: 'p1', name: '沖繩公園')],
    );
    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.search,
        useRepositoryDays: true,
      ),
    );
    source.add(_days);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '沖繩',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.pump();
    expect(find.text('已選 1 個'), findsOneWidget);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-favorite-9')));
    await tester.pump();
    expect(find.text('已選 1 個'), findsOneWidget);
    await tester.tap(find.text('自訂'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '保留自訂草稿',
    );
    await tester.pump();
    source.addError(Exception('day-refresh-internal-error'));
    await tester.pumpAndSettle();
    expect(find.text('日期載入失敗，請檢查網路後再試'), findsOneWidget);
    expect(find.text('保留自訂草稿'), findsOneWidget);

    await tester.ensureVisible(find.text('重試'));
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('保留自訂草稿'), findsOneWidget);
    expect(find.text('Day 2'), findsOneWidget);
    await tester.ensureVisible(find.text('收藏'));
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('已選 1 個'), findsOneWidget);
    await tester.tap(find.text('搜尋'));
    await tester.pumpAndSettle();
    expect(find.text('已選 1 個'), findsOneWidget);
    expect(find.text('沖繩'), findsWidgets);
    expect(find.text('沖繩公園'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Day 延遲重試保留草稿與等待狀態，連點只讀取一次', (tester) async {
    final repo = _MockTripRepository();
    final initial = StreamController<List<TripDay>>();
    final retry = StreamController<List<TripDay>>();
    addTearDown(() => unawaited(initial.close()));
    addTearDown(() => unawaited(retry.close()));
    var reads = 0;
    when(() => repo.watchDays('trip-1')).thenAnswer((_) {
      reads++;
      return reads == 1 ? initial.stream : retry.stream;
    });
    await tester.pumpWidget(_buildScreen(repo, useRepositoryDays: true));
    initial.add(_days);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '等待日期更新的草稿',
    );
    initial.addError(Exception('day-refresh-failed'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('重試'));
    await tester.tap(find.text('重試'));
    await tester.tap(find.text('重試'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(reads, 2);
    expect(find.byType(TpProgressBar), findsOneWidget);
    expect(find.text('等待日期更新的草稿'), findsOneWidget);
    expect(find.text('Day 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-add-loading')), findsNothing);

    retry.add(const [
      TripDay(id: 2, dayNum: 2, date: '2026-10-02', version: 0),
    ]);
    unawaited(retry.close());
    await tester.pumpAndSettle();

    expect(reads, 2);
    expect(find.byType(TpProgressBar), findsNothing);
    expect(find.text('等待日期更新的草稿'), findsOneWidget);
    expect(find.text('Day 2 · 2026-10-02'), findsOneWidget);
    expect(find.text('日期載入失敗，請檢查網路後再試'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('加入收藏仍在處理時連點只新增一次', (tester) async {
    final repo = _MockTripRepository();
    final favoritesRepo = _MockFavoritesRepository();
    final pending = Completer<void>();
    final submittedTitles = <String>[];
    when(
      () => favoritesRepo.fetchFavorites(),
    ).thenAnswer((_) async => _favorites);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((invocation) {
      submittedTitles.add(invocation.namedArguments[#title]! as String);
      return pending.future;
    });
    await tester.pumpWidget(
      _buildScreen(
        repo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.favorites,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-favorite-9')));
    await tester.pump();

    final confirm = find.byKey(const ValueKey('entry-add-submit'));
    await tester.tap(confirm);
    await tester.tap(confirm);
    await tester.pump();
    expect(submittedTitles, ['首里城']);
    expect(find.text('trip trip-1'), findsNothing);

    pending.complete();
    await tester.pumpAndSettle();
    expect(submittedTitles, ['首里城']);
    expect(find.text('trip trip-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (firstTab, nextTab) in [('自訂', '收藏'), ('收藏', '自訂')]) {
    testWidgets('從$firstTab分頁加入仍在處理時切換$nextTab，每個只送出一次', (tester) async {
      final map = PickerMap();
      final repo = _MockTripRepository();
      final favoritesRepo = _MockFavoritesRepository();
      final pending = Completer<void>();
      final submittedSources = <String>[];
      when(
        () => favoritesRepo.fetchFavorites(),
      ).thenAnswer((_) async => _favorites);
      when(
        () => repo.addEntryToDay(
          tripId: any(named: 'tripId'),
          dayNum: any(named: 'dayNum'),
          title: any(named: 'title'),
          description: any(named: 'description'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          source: any(named: 'source'),
        ),
      ).thenAnswer((invocation) {
        submittedSources.add(invocation.namedArguments[#source]! as String);
        return pending.future;
      });
      await tester.pumpWidget(
        _buildScreen(
          repo,
          map: map,
          favoritesRepo: favoritesRepo,
          initialMode: EntryAddMode.favorites,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('entry-add-favorite-9')));
      await tester.tap(find.text('自訂'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('custom-stop-name')),
        '自訂等待完成',
      );
      await map.drag(tester, 26.21, 127.68);
      await tester.pump();
      if (firstTab == '收藏') {
        await tester.ensureVisible(find.text('收藏'));
        await tester.tap(find.text('收藏'));
        await tester.pump();
      }
      await tester.tap(_submit);
      await tester.pump();
      expect(submittedSources, ['favorite']);

      await tester.ensureVisible(find.text(nextTab));
      await tester.tap(find.text(nextTab));
      await tester.pump();
      await tester.tap(_submit);
      await tester.pump();
      expect(submittedSources, ['favorite']);

      pending.complete();
      await tester.pumpAndSettle();
      expect(submittedSources, ['favorite', 'custom']);
      expect(find.text('trip trip-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('320pt / 200% 字級仍完整顯示取消', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(_buildScreen(_MockTripRepository()));
    await tester.pumpAndSettle();

    expect(find.byTooltip('取消'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('送出自訂停留點會使用 query day 並回行程頁', (tester) async {
    final map = PickerMap();
    final repo = _MockTripRepository();
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(_buildScreen(repo, map: map));
    await tester.pumpAndSettle();

    expect(find.text('新增停留點'), findsWidgets);
    expect(find.byTooltip('取消'), findsOneWidget);
    expect(find.byTooltip('加入'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    expect(find.text('Day 2'), findsOneWidget);
    expect(find.text('搜尋'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('搜尋景點'), findsNothing);
    expect(find.text('收藏景點'), findsNothing);
    expect(find.byKey(const ValueKey('entry-add-category-list')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '自由活動',
    );
    await map.drag(tester, 26.21, 127.68);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '自由活動',
        description: any(named: 'description'),
        poiType: 'attraction',
        lat: 26.21,
        lng: 127.68,
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: 'custom',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('可切換要新增到哪一天', (tester) async {
    final map = PickerMap();
    final repo = _MockTripRepository();
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(_buildScreen(repo, map: map, initialDayNum: 1));
    await tester.pumpAndSettle();

    expect(find.byType(TpChip), findsNothing);
    await tester.tap(find.byKey(const ValueKey('entry-add-day-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-day-2')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '晚餐',
    );
    await map.drag(tester, 26.22, 127.69);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '晚餐',
        description: any(named: 'description'),
        poiType: 'attraction',
        lat: 26.22,
        lng: 127.69,
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: 'custom',
      ),
    ).called(1);
  });

  testWidgets('搜尋遇地圖查詢暫停中時顯示暫停訊息', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenThrow(
      ApiError.fromResponse(503, {
        'error': {'code': 'MAPS_LOCKED', 'message': '地圖查詢暫停中，請稍後再試'},
      }),
    );

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('地圖查詢暫停中，請稍後再試'), findsOneWidget);
    expect(find.text('搜尋失敗，請稍後再試'), findsNothing);
  });

  testWidgets('搜尋 POI 後可加入指定 day', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '美麗海水族館',
          address: '沖繩縣國頭郡本部町',
          lat: 26.694,
          lng: 127.878,
          category: 'aquarium',
        ),
      ],
    );
    _stubResolvePlace(
      poiRepo,
      detailsFor: (placeId) => PlaceDetails(
        placeId: placeId,
        hours:
            '星期一: 08:30-18:30 星期二: 08:30-18:30 星期三: 08:30-18:30 星期四: 08:30-18:30 星期五: 08:30-18:30 星期六: 08:30-18:30 星期日: 08:30-18:30',
        priceLevel: 'PRICE_LEVEL_MODERATE',
      ),
    );
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    final categoryList = tester.widget<ListView>(
      find.byKey(const ValueKey('entry-add-category-list')),
    );
    expect(categoryList.scrollDirection, Axis.horizontal);

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    expect(find.byKey(const ValueKey('entry-add-search-submit')), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-add-poi-p1')), findsOneWidget);
    expect(
      tester
          .widgetList<ScrollView>(
            find.byWidgetPredicate((widget) => widget is ScrollView),
          )
          .any(
            (list) =>
                list.keyboardDismissBehavior ==
                ScrollViewKeyboardDismissBehavior.onDrag,
          ),
      isTrue,
    );
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('entry-add-poi-p1')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.pump();
    expect(find.text('trip trip-1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => poiRepo.searchPois(q: '水族館', limit: 20, region: null),
    ).called(1);
    verify(() => poiRepo.resolvePlace('p1')).called(1);
    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '美麗海水族館',
        note: '營業 08:30-18:30\n消費 ￥￥\n沖繩縣國頭郡本部町',
        poiType: any(named: 'poiType'),
        lat: 26.694,
        lng: 127.878,
        source: 'google',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('搜尋 POI 加入時 resolve 失敗會保留地址備註', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '美麗海水族館',
          address: '沖繩縣國頭郡本部町',
          lat: 26.694,
          lng: 127.878,
          category: 'aquarium',
        ),
      ],
    );
    when(
      () => poiRepo.resolvePlace('p1'),
    ).thenThrow(Exception('resolve failed'));
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(() => poiRepo.resolvePlace('p1')).called(1);
    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '美麗海水族館',
        note: '沖繩縣國頭郡本部町',
        poiType: any(named: 'poiType'),
        lat: 26.694,
        lng: 127.878,
        source: 'google',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('搜尋模式可多選後一次加入指定 day', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '美麗海水族館',
          address: '沖繩縣國頭郡本部町',
          lat: 26.694,
          lng: 127.878,
          category: 'aquarium',
        ),
        PoiSearchResult(
          placeId: 'p2',
          name: '牧志市場',
          address: '沖繩縣那霸市松尾',
          lat: 26.215,
          lng: 127.687,
          category: 'restaurant',
        ),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '沖繩',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p2')));
    await tester.pump();

    expect(find.text('已選 2 個'), findsOneWidget);

    final confirm = find.byKey(const ValueKey('entry-add-submit'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '美麗海水族館',
        note: '沖繩縣國頭郡本部町',
        poiType: any(named: 'poiType'),
        lat: 26.694,
        lng: 127.878,
        source: 'google',
      ),
    ).called(1);
    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '牧志市場',
        note: '沖繩縣那霸市松尾',
        poiType: any(named: 'poiType'),
        lat: 26.215,
        lng: 127.687,
        source: 'google',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('多選部分失敗只保留未送出項目，重試不重複新增已成功項目', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    final submittedTitles = <String>[];
    var marketShouldFail = true;
    var daysBuilds = 0;
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '美麗海水族館',
          address: '沖繩縣國頭郡本部町',
          lat: 26.694,
          lng: 127.878,
          category: 'aquarium',
        ),
        PoiSearchResult(
          placeId: 'p2',
          name: '牧志市場',
          address: '沖繩縣那霸市松尾',
          lat: 26.215,
          lng: 127.687,
          category: 'restaurant',
        ),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((invocation) async {
      final title = invocation.namedArguments[#title]! as String;
      submittedTitles.add(title);
      if (title == '牧志市場' && marketShouldFail) {
        marketShouldFail = false;
        throw Exception('offline');
      }
    });
    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        initialMode: EntryAddMode.search,
        onDaysBuild: () => daysBuilds++,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '沖繩',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p2')));
    await tester.pump();

    final confirm = find.byKey(const ValueKey('entry-add-submit'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(submittedTitles, ['美麗海水族館', '牧志市場']);
    expect(find.text('已選 1 個'), findsOneWidget);
    expect(find.text('已加入 1 個，「牧志市場」沒有加入。'), findsOneWidget);
    // 部分寫入也要讓時間軸重抓，否則看不到已寫入的項目。
    expect(daysBuilds, 2);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const ValueKey('entry-add-search-field')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      '沖繩',
    );

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(submittedTitles, ['美麗海水族館', '牧志市場', '牧志市場']);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('多選加入顯示「第 n/m 筆」進度', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    final second = Completer<void>();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(placeId: 'p1', name: '美麗海水族館', category: 'aquarium'),
        PoiSearchResult(placeId: 'p2', name: '牧志市場', category: 'restaurant'),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((invocation) {
      final title = invocation.namedArguments[#title]! as String;
      return title == '牧志市場' ? second.future : Future<void>.value();
    });
    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '沖繩',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p2')));
    await tester.pump();

    final confirm = find.byKey(const ValueKey('entry-add-submit'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('entry-add-progress')), findsOneWidget);
    expect(find.text('正在加入第 2／2 筆…'), findsOneWidget);

    second.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('打字與換地區都不自動查詢，按「搜尋」才查；查過的不重查，已選的留著', (tester) async {
    final poiRepo = _MockPoiRepository();
    PoiSearchResult poi(String id, String name) => PoiSearchResult(
      placeId: id,
      name: name,
      address: '',
      lat: 26,
      lng: 127,
      category: 'cafe',
    );
    final tokyo = Completer<List<PoiSearchResult>>();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (call) => call.namedArguments[#region] == '東京'
          ? tokyo.future
          : Future.value([poi('a', '沖繩咖啡'), poi('b', '沖繩茶館')]),
    );
    await tester.pumpWidget(
      _buildScreen(
        _MockTripRepository(),
        poiRepo: poiRepo,
        initialMode: EntryAddMode.search,
        initialRegion: '沖繩',
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '咖啡',
    );
    await tester.pump(const Duration(seconds: 1));
    void expectSearches(int count) => expect(
      verify(
        () => poiRepo.searchPois(
          q: captureAny(named: 'q'),
          limit: any(named: 'limit'),
          region: any(named: 'region'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).callCount,
      count,
    );
    verifyNever(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    );
    expect(find.text('在「沖繩」搜尋「咖啡」'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expectSearches(1);
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-a')));
    await tester.pumpAndSettle();
    expect(find.text('沖繩茶館'), findsOneWidget);

    await tester.tap(find.byTooltip('切換搜尋地區'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('東京'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('沖繩茶館'), findsNothing, reason: '不把舊地區的結果當成新地區的');
    expect(find.text('沖繩咖啡'), findsOneWidget, reason: '已選的地點不會不見');
    expect(find.text('其他已選的地點'), findsOneWidget);

    await tester.tap(find.text('在「東京」搜尋「咖啡」'));
    await tester.pump();
    expect(find.text('在「東京」搜尋「咖啡」'), findsNothing);
    expectSearches(1);
    tokyo.complete([poi('c', '東京咖啡')]);
    await tester.pumpAndSettle();
    expect(find.text('東京咖啡'), findsOneWidget);
    expect(find.text('沖繩茶館'), findsNothing);

    await tester.tap(find.byTooltip('切換搜尋地區'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('沖繩'));
    await tester.pumpAndSettle();
    expect(find.text('沖繩茶館'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '咖啡廳',
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('沖繩茶館'), findsNothing);
    expect(find.text('在「沖繩」搜尋「咖啡廳」'), findsOneWidget);
    verifyNoMoreInteractions(poiRepo);
  });

  testWidgets('新增停留點地區選單標示目前選取並更新查詢', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => const []);

    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        initialMode: EntryAddMode.search,
        initialRegion: '沖繩',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('沖繩'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    await tester.tap(find.byTooltip('切換搜尋地區'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.text('沖繩').last)
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    // 值選項只以勾選標示目前地區，其他值不配圖示。
    Finder menuItem(Finder text) =>
        find.ancestor(of: text, matching: find.byType(GlassMenuItem));
    expect(
      find.descendant(
        of: menuItem(find.text('沖繩').last),
        matching: find.byType(Icon),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: menuItem(find.text('沖繩').last),
        matching: find.byIcon(CupertinoIcons.check_mark),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: menuItem(find.text('東京')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    await tester.tap(find.text('東京'));
    await tester.pumpAndSettle();
    semantics.dispose();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    verify(
      () => poiRepo.searchPois(q: '水族館', limit: 20, region: '東京'),
    ).called(1);
  });

  testWidgets('搜尋 POI 時會沿用初始地區', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => const []);

    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        initialMode: EntryAddMode.search,
        initialRegion: '沖繩',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('沖繩'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    verify(
      () => poiRepo.searchPois(q: '水族館', limit: 20, region: '沖繩'),
    ).called(1);
  });

  testWidgets('搜尋模式可用類別篩選結果', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'food-1',
          name: '牧志市場',
          address: '沖繩縣那霸市松尾',
          category: 'restaurant',
        ),
        PoiSearchResult(
          placeId: 'hotel-1',
          name: '那霸飯店',
          address: '沖繩縣那霸市',
          category: 'hotel',
        ),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '沖繩',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('牧志市場'), findsOneWidget);
    expect(find.text('那霸飯店'), findsOneWidget);

    await tester.tap(find.widgetWithText(TpChip, '美食'));
    await tester.pumpAndSettle();

    expect(find.text('牧志市場'), findsOneWidget);
    expect(find.text('那霸飯店'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('entry-add-poi-food-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '牧志市場',
        description: any(named: 'description'),
        note: '沖繩縣那霸市松尾',
        poiType: 'restaurant',
        lat: 0.0,
        lng: 0.0,
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: 'google',
      ),
    ).called(1);
  });

  testWidgets('搜尋模式選取後可覆寫單筆 POI 分類', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '牧志市場',
          address: '沖繩縣那霸市松尾',
          category: 'restaurant',
        ),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '市場',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-p1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-add-poi-type-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('住宿').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '牧志市場',
        description: any(named: 'description'),
        note: '沖繩縣那霸市松尾',
        poiType: 'hotel',
        lat: 0.0,
        lng: 0.0,
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: 'google',
      ),
    ).called(1);
  });

  testWidgets('搜尋模式取消選取會清除 POI 分類覆寫', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => const [
        PoiSearchResult(
          placeId: 'p1',
          name: '牧志市場',
          address: '沖繩縣那霸市松尾',
          category: 'restaurant',
        ),
      ],
    );
    _stubResolvePlace(poiRepo);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(repo, poiRepo: poiRepo, initialMode: EntryAddMode.search),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      '市場',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('entry-add-poi-p1'));
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-add-poi-type-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('住宿').last);
    await tester.pumpAndSettle();

    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '牧志市場',
        description: any(named: 'description'),
        note: '沖繩縣那霸市松尾',
        poiType: 'restaurant',
        lat: 0.0,
        lng: 0.0,
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: 'google',
      ),
    ).called(1);
  });

  testWidgets('收藏模式可把已收藏景點加入指定 day', (tester) async {
    final repo = _MockTripRepository();
    final favoritesRepo = _MockFavoritesRepository();
    when(favoritesRepo.fetchFavorites).thenAnswer((_) async => _favorites);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(
        repo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.favorites,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('收藏景點'), findsNothing);
    expect(find.text('首里城'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('entry-add-favorite-9')));
    await tester.pump();
    expect(find.text('trip trip-1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(favoritesRepo.fetchFavorites).called(1);
    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '首里城',
        note: '沖繩縣那霸市首里金城町',
        poiType: 'attraction',
        lat: 26.217,
        lng: 127.719,
        source: 'favorite',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('收藏模式可多選後一次加入指定 day', (tester) async {
    final repo = _MockTripRepository();
    final favoritesRepo = _MockFavoritesRepository();
    when(favoritesRepo.fetchFavorites).thenAnswer((_) async => _mixedFavorites);
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _buildScreen(
        repo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.favorites,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('entry-add-favorite-10')));
    await tester.tap(find.byKey(const ValueKey('entry-add-favorite-11')));
    await tester.pump();

    expect(find.text('已選 2 個'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('entry-add-submit')));
    await tester.pumpAndSettle();

    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '牧志市場',
        note: '沖繩縣那霸市松尾',
        poiType: 'restaurant',
        source: 'favorite',
      ),
    ).called(1);
    verify(
      () => repo.addEntryToDay(
        tripId: 'trip-1',
        dayNum: 2,
        title: '那霸飯店',
        note: '沖繩縣那霸市',
        poiType: 'hotel',
        source: 'favorite',
      ),
    ).called(1);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  testWidgets('收藏模式可用類別篩選清單', (tester) async {
    final repo = _MockTripRepository();
    final favoritesRepo = _MockFavoritesRepository();
    when(favoritesRepo.fetchFavorites).thenAnswer((_) async => _mixedFavorites);

    await tester.pumpWidget(
      _buildScreen(
        repo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.favorites,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('牧志市場'), findsOneWidget);
    expect(find.text('那霸飯店'), findsOneWidget);

    await tester.tap(find.widgetWithText(TpChip, '住宿'));
    await tester.pumpAndSettle();

    expect(find.text('牧志市場'), findsNothing);
    expect(find.text('那霸飯店'), findsOneWidget);
  });

  group('自訂停留點', () {
    testWidgets('查地址、選候選，不碰地圖也能加入', (tester) async {
      final repo = _MockTripRepository();
      final poiRepo = _MockPoiRepository();
      final map = PickerMap();
      _stubAdd(repo);
      _stubAddress(poiRepo);
      when(
        () => poiRepo.resolvePlace(
          any(),
          sessionToken: any(named: 'sessionToken'),
        ),
      ).thenAnswer(
        (_) async =>
            const PlaceDetails(placeId: 'shuri', lat: 26.217, lng: 127.719),
      );
      await tester.pumpWidget(_buildScreen(repo, poiRepo: poiRepo, map: map));
      await tester.pumpAndSettle();

      expect(find.textContaining('緯度'), findsNothing);
      await _enter(tester, 'custom-stop-name', '集合點');
      await _enter(tester, 'custom-stop-address', '首里');
      await tester.pump(const Duration(seconds: 1));
      verifyNever(
        () => poiRepo.autocompletePlaces(
          q: any(named: 'q'),
          sessionToken: any(named: 'sessionToken'),
          regionCode: any(named: 'regionCode'),
        ),
      );

      await _lookUp(tester, '首里');
      expect(find.bySemanticsLabel('找到 1 個候選'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('custom-stop-place-shuri')));
      await tester.pumpAndSettle();
      expect(map.moves.last, const TripMapPoint(26.217, 127.719));
      expect(find.textContaining('已選定：首里城公園'), findsOneWidget);
      expect(find.textContaining('北緯 26.21700，東經 127.71900'), findsOneWidget);

      await tester.tap(_submit);
      await tester.pumpAndSettle();
      verify(
        () => repo.addEntryToDay(
          tripId: 'trip-1',
          dayNum: 2,
          title: '集合點',
          note: null,
          poiType: 'attraction',
          lat: 26.217,
          lng: 127.719,
          startTime: null,
          endTime: null,
          source: 'custom',
        ),
      ).called(1);
      expect(find.text('trip trip-1'), findsOneWidget);
    });

    testWidgets('地圖一開始的中心不算選定，拖動後才能加入並顯示目前位置', (tester) async {
      final repo = _MockTripRepository();
      final map = PickerMap();
      _stubAdd(repo);
      await tester.pumpWidget(
        _buildScreen(
          repo,
          map: map,
          days: const [
            TripDay(
              id: 2,
              dayNum: 2,
              version: 0,
              timeline: [
                TimelineEntry(
                  id: 1,
                  sortOrder: 0,
                  title: '那霸機場',
                  version: 0,
                  master: EntryPoiInfo(poiId: 1, lat: 26.2, lng: 127.65),
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(map.config!.initialCenter, const TripMapPoint(26.2, 127.65));
      map.idleAt(26.2003, 127.6503);
      await _enter(tester, 'custom-stop-name', '看海的地方');

      expect(find.textContaining('還沒選位置'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      verifyNever(() => repo.recomputeTravel(tripId: 'trip-1', day: '2'));

      await map.drag(tester, 26.21, -127.68);
      expect(find.text('已選定：北緯 26.21000，西經 127.68000'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      verify(() => repo.recomputeTravel(tripId: 'trip-1', day: '2')).called(1);
      expect(find.text('trip trip-1'), findsOneWidget);
    });

    testWidgets('方向按鈕不拖地圖也能選位置，並說明移動多遠', (tester) async {
      final semantics = tester.ensureSemantics();
      final map = PickerMap();
      await tester.pumpWidget(_buildScreen(_MockTripRepository(), map: map));
      await tester.pumpAndSettle();
      map.idleAt(35.6812, 139.7671);
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('往北')),
        isSemantics(label: '往北', hint: '圖釘移動 20 公尺', isButton: true),
      );
      await tester.tap(find.text('往北'));
      await tester.pumpAndSettle();
      expect(find.text('已選定：北緯 35.68138，東經 139.76710'), findsOneWidget);
      expect(map.moves.last.latitude, closeTo(35.68138, 0.00001));
      await tester.tap(find.text('往東'));
      await tester.pumpAndSettle();
      expect(find.text('已選定：北緯 35.68138，東經 139.76732'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('找不到地址時說明原因，仍可用地圖定位', (tester) async {
      final repo = _MockTripRepository();
      final poiRepo = _MockPoiRepository();
      final map = PickerMap();
      _stubAdd(repo);
      _stubAddress(poiRepo, predictions: const []);
      await tester.pumpWidget(_buildScreen(repo, poiRepo: poiRepo, map: map));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-name', '集合點');

      await _lookUp(tester, '不存在的路');
      expect(find.text('找不到「不存在的路」。換個寫法再查，或直接拖動地圖定位。'), findsOneWidget);

      when(
        () => poiRepo.autocompletePlaces(
          q: any(named: 'q'),
          sessionToken: any(named: 'sessionToken'),
          regionCode: any(named: 'regionCode'),
        ),
      ).thenThrow(
        ApiError.fromResponse(503, {
          'error': {'code': 'MAPS_LOCKED', 'message': '地圖查詢暫停中，請稍後再試'},
        }),
      );
      await _lookUp(tester, '首里');
      expect(find.text('地圖查詢暫停中，請稍後再試。仍可直接拖動地圖定位。'), findsOneWidget);

      await map.drag(tester, 26.21, 127.68);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(find.text('trip trip-1'), findsOneWidget);
    });

    testWidgets('候選沒有位置時留在清單，可改選其他候選', (tester) async {
      final poiRepo = _MockPoiRepository();
      final tokens = <String?>[];
      _stubAddress(
        poiRepo,
        predictions: const [
          PlacePrediction(placeId: 'a', primaryText: '甲', secondaryText: ''),
          PlacePrediction(placeId: 'b', primaryText: '乙', secondaryText: ''),
        ],
      );
      when(
        () => poiRepo.resolvePlace(
          any(),
          sessionToken: any(named: 'sessionToken'),
        ),
      ).thenAnswer((invocation) async {
        tokens.add(invocation.namedArguments[#sessionToken] as String?);
        return invocation.positionalArguments.first == 'a'
            ? const PlaceDetails(placeId: 'a')
            : const PlaceDetails(placeId: 'b', lat: 26.217, lng: 127.719);
      });
      final map = PickerMap();
      await tester.pumpWidget(
        _buildScreen(_MockTripRepository(), poiRepo: poiRepo, map: map),
      );
      await tester.pumpAndSettle();
      await _lookUp(tester, '首里');
      final searchToken = verify(
        () => poiRepo.autocompletePlaces(
          q: '首里',
          sessionToken: captureAny(named: 'sessionToken'),
          regionCode: any(named: 'regionCode'),
        ),
      ).captured.single;

      await tester.tap(find.text('甲'));
      await tester.pumpAndSettle();
      expect(find.textContaining('這個地址沒有可用的位置'), findsOneWidget);
      expect(find.textContaining('還沒選位置'), findsOneWidget);
      await tester.tap(find.text('乙'));
      await tester.pumpAndSettle();
      expect(find.textContaining('這個地址沒有可用的位置'), findsNothing);
      expect(find.textContaining('已選定：乙\n'), findsOneWidget);
      expect(tokens.first, searchToken);

      await map.drag(tester, 26.2175, 127.719);
      expect(find.textContaining('已選定：乙附近'), findsOneWidget);
      await map.drag(tester, 26.3, 127.719);
      expect(find.text('已選定：北緯 26.30000，東經 127.71900'), findsOneWidget);
    });

    testWidgets('改了地址，還沒回來的查詢作廢', (tester) async {
      final poiRepo = _MockPoiRepository();
      final pending = Completer<List<PlacePrediction>>();
      when(
        () => poiRepo.autocompletePlaces(
          q: any(named: 'q'),
          sessionToken: any(named: 'sessionToken'),
          regionCode: any(named: 'regionCode'),
        ),
      ).thenAnswer((_) => pending.future);
      await tester.pumpWidget(
        _buildScreen(_MockTripRepository(), poiRepo: poiRepo),
      );
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-address', '首里');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.bySemanticsLabel('查詢地址中'), findsOneWidget);
      await _enter(tester, 'custom-stop-address', '那霸');
      pending.complete(const [
        PlacePrediction(placeId: 'x', primaryText: '舊候選', secondaryText: ''),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('舊候選'), findsNothing);
      expect(find.bySemanticsLabel('查詢地址中'), findsNothing);
    });

    testWidgets('加入失敗保留內容，可重試；分類、時間與備註一起送出', (tester) async {
      final repo = _MockTripRepository();
      final map = PickerMap();
      final sent = <Map<Symbol, dynamic>>[];
      when(
        () => repo.addEntryToDay(
          tripId: any(named: 'tripId'),
          dayNum: any(named: 'dayNum'),
          title: any(named: 'title'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          source: any(named: 'source'),
        ),
      ).thenAnswer((invocation) async {
        sent.add(invocation.namedArguments);
        if (sent.length == 1) throw Exception('offline');
      });
      await tester.pumpWidget(_buildScreen(repo, map: map));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-name', '晚餐');
      await tester.tap(find.byKey(const ValueKey('custom-stop-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('活動').last);
      await tester.pumpAndSettle();
      await map.drag(tester, 26.21, 127.68);
      Future<void> pickTime(String key, DateTime time) async {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        tester
            .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
            .onDateTimeChanged(time);
        await tester.pumpAndSettle();
      }

      await pickTime('custom-stop-start', DateTime(2000, 1, 1, 18));
      await pickTime('custom-stop-end', DateTime(2000, 1, 1, 17));
      expect(find.text('結束時間需晚於開始時間'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      tester
          .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
          .onDateTimeChanged(DateTime(2000, 1, 1, 19, 30));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-note', '記得訂位');

      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('加入失敗'), findsOneWidget);
      expect(find.text('記得訂位'), findsOneWidget);
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(2));
      expect(sent.last[#poiType], 'activity');
      expect(sent.last[#startTime], '18:00');
      expect(sent.last[#endTime], '19:30');
      expect(sent.last[#note], '記得訂位');
      expect(find.text('trip trip-1'), findsOneWidget);
    });

    testWidgets('沒有內容時按 ✕ 直接關閉，有內容先問', (tester) async {
      await tester.pumpWidget(_buildScreen(_MockTripRepository()));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-address', '首里');
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('捨棄變更'), findsOneWidget);
      await tester.tapAt(const Offset(200, 1700));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-address', '');
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('trip trip-1'), findsOneWidget);
    });
  });

  testWidgets('換關鍵字後仍保留已選，搜尋與收藏選的一次加入', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    final favoritesRepo = _MockFavoritesRepository();
    final titles = <String>[];
    _stubResolvePlace(poiRepo);
    when(
      () => favoritesRepo.fetchFavorites(),
    ).thenAnswer((_) async => _mixedFavorites);
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((invocation) async {
      final q = invocation.namedArguments[#q]! as String;
      return [PoiSearchResult(placeId: q, name: '$q的景點')];
    });
    when(
      () => repo.addEntryToDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
        title: any(named: 'title'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        source: any(named: 'source'),
      ),
    ).thenAnswer((invocation) async {
      titles.add(invocation.namedArguments[#title]! as String);
    });
    await tester.pumpWidget(
      _buildScreen(
        repo,
        poiRepo: poiRepo,
        favoritesRepo: favoritesRepo,
        initialMode: EntryAddMode.search,
      ),
    );
    await tester.pumpAndSettle();
    for (final q in ['首里', '那霸']) {
      await _enter(tester, 'entry-add-search-field', q);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('entry-add-poi-$q')));
      await tester.pump();
    }
    expect(find.text('其他已選的地點'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-add-poi-首里')), findsOneWidget);

    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await _enter(tester, 'entry-add-favorite-search', '松尾');
    expect(find.text('那霸飯店'), findsNothing);
    await tester.tap(find.text('牧志市場'));
    await tester.pump();
    expect(find.text('新增 3 個停留點'), findsOneWidget);

    await tester.tap(_submit);
    await tester.pumpAndSettle();
    expect(titles, ['首里的景點', '那霸的景點', '牧志市場']);
    expect(find.text('trip trip-1'), findsOneWidget);
  });

  group('搜尋、收藏與自訂一次加入', () {
    late _MockTripRepository repo;
    late _MockPoiRepository poiRepo;
    late _MockFavoritesRepository favoritesRepo;
    late PickerMap map;
    late List<String> titles;
    late Set<String> failing;

    setUp(() {
      repo = _MockTripRepository();
      poiRepo = _MockPoiRepository();
      favoritesRepo = _MockFavoritesRepository();
      map = PickerMap();
      titles = [];
      failing = {};
      _stubResolvePlace(poiRepo);
      when(
        () => favoritesRepo.fetchFavorites(),
      ).thenAnswer((_) async => _mixedFavorites);
      when(
        () => poiRepo.searchPois(
          q: any(named: 'q'),
          limit: any(named: 'limit'),
          region: any(named: 'region'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => const [PoiSearchResult(placeId: 'p1', name: '美麗海水族館')],
      );
      when(
        () => repo.addEntryToDay(
          tripId: any(named: 'tripId'),
          dayNum: any(named: 'dayNum'),
          title: any(named: 'title'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          source: any(named: 'source'),
        ),
      ).thenAnswer((invocation) async {
        final title = invocation.namedArguments[#title]! as String;
        if (failing.remove(title)) throw Exception('offline');
        titles.add(title);
      });
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        _buildScreen(
          repo,
          poiRepo: poiRepo,
          favoritesRepo: favoritesRepo,
          map: map,
          initialMode: EntryAddMode.search,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pickPlaces(WidgetTester tester) async {
      await _enter(tester, 'entry-add-search-field', '水族館');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.text('美麗海水族館'));
      await tester.pump();
      await tester.tap(find.text('收藏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('牧志市場'));
      await tester.pump();
    }

    Future<void> fillCustom(WidgetTester tester) async {
      await tester.tap(find.text('自訂'));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-name', '集合點');
      await map.drag(tester, 26.21, 127.68);
    }

    void expectRecomputed(int times) {
      final call = verify(
        () => repo.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: captureAny(named: 'day'),
        ),
      );
      call.called(times);
      expect(call.captured.toSet(), {'2'});
    }

    for (final tab in ['搜尋', '收藏', '自訂']) {
      testWidgets('在$tab分頁按 ✓ 全部加入，交通只重算一次', (tester) async {
        await open(tester);
        await pickPlaces(tester);
        await fillCustom(tester);
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(find.text('新增 3 個停留點'), findsOneWidget);
        if (tab != '自訂') {
          expect(find.text('自訂停留點「集合點」也會一起加入。'), findsOneWidget);
        }

        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(titles, ['美麗海水族館', '牧志市場', '集合點']);
        expectRecomputed(1);
        expect(find.text('trip trip-1'), findsOneWidget);
      });
    }

    testWidgets('自訂只填一半時每個分頁都不能加入，並說明還缺什麼', (tester) async {
      await open(tester);
      await pickPlaces(tester);
      await tester.tap(find.text('自訂'));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-name', '集合點');
      for (final tab in ['自訂', '搜尋', '收藏']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(
          find.text('自訂停留點還沒填完：缺位置。補完或清除後才能加入。'),
          findsOneWidget,
          reason: tab,
        );
        expect(find.text('新增 2 個停留點'), findsOneWidget);
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(titles, isEmpty, reason: tab);
      }

      await tester.tap(find.text('繼續填寫'));
      await tester.pumpAndSettle();
      await _enter(tester, 'custom-stop-name', '');
      await _enter(tester, 'custom-stop-note', '集合');
      expect(find.textContaining('缺地點名稱、位置。'), findsOneWidget);
      await map.drag(tester, 26.21, 127.68);
      expect(find.textContaining('缺地點名稱。'), findsOneWidget);

      await tester.tap(find.text('搜尋'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除自訂內容'));
      await tester.pumpAndSettle();
      expect(find.textContaining('自訂停留點還沒填完'), findsNothing);
      await tester.tap(find.text('自訂'));
      await tester.pumpAndSettle();
      expect(find.text('集合'), findsNothing);
      expect(find.textContaining('還沒選位置'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(titles, ['美麗海水族館', '牧志市場']);
      expectRecomputed(1);
    });

    testWidgets('自訂時間不對時說明原因', (tester) async {
      await open(tester);
      await pickPlaces(tester);
      await fillCustom(tester);
      for (final (key, hour) in [
        ('custom-stop-start', 18),
        ('custom-stop-end', 17),
      ]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        tester
            .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
            .onDateTimeChanged(DateTime(2000, 1, 1, hour));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('搜尋'));
      await tester.pumpAndSettle();
      expect(find.text('自訂停留點還沒填完：結束時間需晚於開始時間。補完或清除後才能加入。'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(titles, isEmpty);
    });

    testWidgets('自訂沒加入時留著，重試只送自訂', (tester) async {
      failing = {'集合點'};
      await open(tester);
      await pickPlaces(tester);
      await fillCustom(tester);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(find.text('已加入 2 個，「集合點」沒有加入。'), findsOneWidget);
      expect(find.text('新增 1 個停留點'), findsOneWidget);
      expect(find.text('集合點'), findsOneWidget);
      expectRecomputed(1);

      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(titles, ['美麗海水族館', '牧志市場', '集合點']);
      expectRecomputed(1);
    });

    testWidgets('全部失敗時選的和填的都留著，不重算交通', (tester) async {
      failing = {'美麗海水族館'};
      await open(tester);
      await pickPlaces(tester);
      await fillCustom(tester);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(find.text('加入失敗，請稍後再試。你選的地點和填的內容都還在。'), findsOneWidget);
      expect(find.text('新增 3 個停留點'), findsOneWidget);
      verifyNever(
        () => repo.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: any(named: 'day'),
        ),
      );
    });
  });
}
