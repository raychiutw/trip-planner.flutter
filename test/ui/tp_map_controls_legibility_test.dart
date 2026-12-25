import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/map_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/features/trip_detail/trip_map_screen.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_route.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_glass_surface.dart';
import 'package:tripline/ui/tp_horizontal_selector.dart';

void main() {
  testWidgets('淺色真行程地圖的標題文字用淺色的主文字色', (tester) async {
    await _pumpTripMapHeader(
      tester,
      theme: AppTheme.light(),
      trips: _switchableTrips,
    );
    expect(_renderedTitleColor(tester), AppTheme.light().colorScheme.onSurface);
  });
  testWidgets('單一行程停用切換時地圖上的標題仍是完整的主文字色', (tester) async {
    await _pumpTripMapHeader(
      tester,
      theme: AppTheme.light(),
      trips: [_switchableTrips.first],
    );
    expect(
      tester
          .widget<TextButton>(
            find.descendant(
              of: find.byKey(const ValueKey('trip-map-trip-picker')),
              matching: find.byType(TextButton),
            ),
          )
          .onPressed,
      isNull,
      reason: '單一行程只停用切換',
    );
    expect(_renderedTitleColor(tester), AppTheme.light().colorScheme.onSurface);
  });
  testWidgets('深色真行程地圖的標題文字用深色的主文字色', (tester) async {
    await _pumpTripMapHeader(
      tester,
      theme: AppTheme.dark(),
      trips: _switchableTrips,
    );
    expect(_renderedTitleColor(tester), AppTheme.dark().colorScheme.onSurface);
  });
  for (final reduceTransparency in [false, true]) {
    testWidgets(
      '淺色${reduceTransparency ? '降低透明度' : '提高對比'}不透明降級的標題文字仍是 onSurface',
      (tester) async {
        final theme = AppTheme.light();
        await _pumpTripMapHeader(
          tester,
          theme: theme,
          trips: _switchableTrips,
          reduceTransparency: reduceTransparency,
          highContrast: !reduceTransparency,
        );
        expect(_renderedTitleColor(tester), theme.colorScheme.onSurface);
      },
    );
  }
  testWidgets('真行程地圖把媒體可讀性傳入日期與帳號', (tester) async {
    await _loadFonts(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final boundary = GlobalKey();
    final base = AppTheme.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tripDaysProvider.overrideWith(
            (ref, tripId) => Stream.value([
              for (var day = 1; day <= 5; day++)
                TripDay(id: day, dayNum: day, version: 0),
            ]),
          ),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const [
              TripSummary(
                tripId: 'legibility',
                name: 'Okinawa',
                title: 'Okinawa trip',
              ),
            ]),
          ),
        ],
        child: _routedApp(
          theme: base.copyWith(
            textTheme: base.textTheme.apply(
              fontFamily: 'MapControlsRegression',
            ),
          ),
          home: AppAccessibilityScope(
            reduceTransparency: false,
            child: TpAccountActionScope(
              onOpen: (context) => context.go('/account'),
              child: RepaintBoundary(
                key: boundary,
                child: TripMapScreen(
                  tripId: 'legibility',
                  initialDayNum: 1,
                  // 只替換原生圖磚邊界；scope、header 與日期由真畫面組裝。
                  mapBuilder: (_) => const ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scene = (
      boundary: boundary,
      date: tester.getRect(find.text('Day 2')),
      account: tester.getRect(find.byIcon(CupertinoIcons.person_crop_circle)),
    );
    final raster = await _capture(tester, scene, 'trip-map-dark-white');
    expect(raster.contrast(scene.date), greaterThanOrEqualTo(4.5));
    expect(raster.contrast(scene.account), greaterThanOrEqualTo(3));
    await tester.tap(find.text('Day 2'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('Day 2')).style!.color,
      base.colorScheme.primary,
    );
    await tester.tap(find.byType(TpAccountAvatarButton));
    await tester.pumpAndSettle();
    expect(find.text('帳號目的地'), findsOneWidget);
  });
  testWidgets('深色模式亮色地圖上的未選日期達到文字對比 4.5', (tester) async {
    final scene = await _pumpControls(tester);
    final raster = await _capture(tester, scene, 'dark-white');
    expect(raster.contrast(scene.date), greaterThanOrEqualTo(4.5));
  });
  testWidgets('深色模式亮色地圖上的帳號符號達到圖示對比 3', (tester) async {
    final scene = await _pumpControls(tester);
    final raster = await _capture(tester, scene, 'dark-white');
    expect(raster.contrast(scene.account), greaterThanOrEqualTo(3));
  });
  testWidgets('200% 字級在明暗模式與亮暗媒體背景仍可讀且日期不裁切', (tester) async {
    for (final brightness in Brightness.values) {
      for (final background in [Colors.white, Colors.black]) {
        final scene = await _pumpControls(
          tester,
          brightness: brightness,
          background: background,
          textScaler: const TextScaler.linear(2),
        );
        final raster = await _capture(
          tester,
          scene,
          '${brightness.name}-text200-${background == Colors.white ? 'white' : 'black'}',
        );
        expect(raster.contrast(scene.date), greaterThanOrEqualTo(4.5));
        expect(raster.contrast(scene.account), greaterThanOrEqualTo(3));
        final control = tester.getRect(find.byType(TpHorizontalSelector<int>));
        expect(control.intersect(scene.date), scene.date);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('Day 2'))
              .didExceedMaxLines,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('$brightness 媒體亮暗背景的日期與帳號均可讀，選中 Day 是淡柔褐底與 tint 前景', (
      tester,
    ) async {
      final scheme =
          (brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light())
              .colorScheme;
      for (final background in [Colors.white, Colors.black]) {
        final scene = await _pumpControls(
          tester,
          brightness: brightness,
          background: background,
          referenceColor: scheme.glass,
        );
        final raster = await _capture(
          tester,
          scene,
          '${brightness.name}-${background == Colors.white ? 'white' : 'black'}',
        );
        expect(raster.contrast(scene.date), greaterThanOrEqualTo(4.5));
        expect(raster.contrast(scene.account), greaterThanOrEqualTo(3));
        final selectedRect = tester.getRect(find.text('Day 1'));
        // 與同一 raster 的玻璃色票比較，避免浮點公式和預乘像素的量化差異。
        final expectedBacking = raster.pixel(24, 24);
        final actualBacking = raster.backing(scene.date);
        for (final channel in [
          (actualBacking.r, expectedBacking.r),
          (actualBacking.g, expectedBacking.g),
          (actualBacking.b, expectedBacking.b),
        ]) {
          expect(channel.$1, closeTo(channel.$2, 1 / 255));
        }
        expect(
          tester.widget<Text>(find.text('Day 1')).style!.color,
          scheme.primary,
        );
        final selectedBacking = raster.backing(selectedRect);
        final expectedSelected = scheme.primaryContainer;
        for (final channel in [
          (selectedBacking.r, expectedSelected.r),
          (selectedBacking.g, expectedSelected.g),
          (selectedBacking.b, expectedSelected.b),
        ]) {
          expect(channel.$1, closeTo(channel.$2, 1 / 255));
        }
        expect(
          raster.contrast(selectedRect),
          greaterThanOrEqualTo(4.5),
          reason: '地圖上選中 Day 文字對淡柔褐底',
        );
      }
    });
    for (final reduceTransparency in [false, true]) {
      testWidgets(
        '$brightness ${reduceTransparency ? '降低透明度' : '提高對比'} 獨立隔離亮暗背景並保留操作',
        (tester) async {
          final samples = <(Color, Color)>[];
          for (final background in [Colors.white, Colors.black]) {
            final selections = <int>[];
            final scene = await _pumpControls(
              tester,
              brightness: brightness,
              background: background,
              reduceTransparency: reduceTransparency,
              highContrast: !reduceTransparency,
              onSelected: selections.add,
            );
            final raster = await _capture(
              tester,
              scene,
              '${brightness.name}-${reduceTransparency ? 'reduced' : 'contrast'}-${background == Colors.white ? 'white' : 'black'}',
            );
            samples.add((
              raster.backing(scene.date),
              raster.backing(scene.account),
            ));
            expect(raster.contrast(scene.date), greaterThanOrEqualTo(4.5));
            expect(raster.contrast(scene.account), greaterThanOrEqualTo(3));
            await tester.tap(find.text('Day 2'));
            await tester.pump(const Duration(milliseconds: 500));
            await tester.pumpAndSettle();
            expect(selections, [2]);
          }
          expect(samples.first, samples.last, reason: '任一無障礙降級都不再透出底下圖磚');
        },
      );
    }
    testWidgets('$brightness 非媒體的日期與帳號也用主文字色', (tester) async {
      await _pumpControls(tester, brightness: brightness, onMedia: false);
      final context = tester.element(find.text('Day 2'));
      final scheme = Theme.of(context).colorScheme;
      expect(
        tester.widget<Text>(find.text('Day 2')).style!.color,
        scheme.onSurface,
      );
      final icon = find.byIcon(CupertinoIcons.person_crop_circle);
      expect(tester.widget<Icon>(icon).color, isNull);
      expect(IconTheme.of(tester.element(icon)).color, scheme.onSurface);
    });
  }
  testWidgets('媒體控制維持 44pt、日期水平瀏覽與帳號導航', (tester) async {
    final selections = <int>[];
    await _pumpControls(
      tester,
      onSelected: selections.add,
      onAccount: (context) => context.go('/account'),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('day-2'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(
      tester.getSize(find.byType(TpAccountAvatarButton)),
      const Size(44, 44),
    );
    final start = tester.getTopLeft(find.text('Day 2'));
    await tester.drag(
      find.byType(TpHorizontalSelector<int>),
      const Offset(-240, 0),
    );
    await tester.pumpAndSettle();
    expect(selections, isEmpty, reason: '水平滑動只瀏覽');
    expect(tester.getTopLeft(find.text('Day 2')).dx, lessThan(start.dx));
    await tester.tap(find.text('Day 5'));
    await tester.pumpAndSettle();
    expect(selections, [5]);
    await tester.tap(find.byType(TpAccountAvatarButton));
    await tester.pumpAndSettle();
    expect(find.text('帳號目的地'), findsOneWidget);
  });
  for (final brightness in Brightness.values) {
    for (final background in [Colors.white, Colors.black]) {
      final scene =
          '${brightness.name}-${background == Colors.white ? 'white' : 'black'}';
      testWidgets('$scene：行程下拉與景點膠囊的文字對實際合成底色都達 4.5:1', (tester) async {
        for (final dayNum in [1, 5, 6]) {
          final boundary = await _pumpMapWithStops(
            tester,
            brightness: brightness,
            background: background,
            dayNum: dayNum,
          );
          Finder numberOf(int id) => find.descendant(
            of: find.byKey(ValueKey('poi-number-$id')),
            matching: find.byType(Text),
          );
          await _expectReadable(tester, boundary, '$scene-day$dayNum', {
            '行程下拉': find.text('Okinawa trip'),
            '目前景點主標': find.byKey(const ValueKey('entry-card-title-1')),
            '目前景點副標': find.byKey(const ValueKey('entry-card-meta-1')),
            '目前景點序號': numberOf(1),
            '其他景點主標': find.byKey(const ValueKey('entry-card-title-2')),
            '其他景點副標': find.byKey(const ValueKey('entry-card-meta-2')),
            '其他景點序號': numberOf(2),
          });
        }
      });

      testWidgets('$scene：Google 地點膠囊的名稱與動作都達 4.5:1', (tester) async {
        late TripMapCanvasConfig canvas;
        final boundary = await _pumpMapWithStops(
          tester,
          brightness: brightness,
          background: background,
          dayNum: 1,
          onCanvas: (config) => canvas = config,
        );
        canvas.onGooglePoiSelected!(
          const GoogleMapPoiSelection(
            placeId: 'place',
            name: 'Yamagata Station',
            point: TripMapPoint(38.24, 140.32),
          ),
        );
        await tester.pumpAndSettle();
        await _expectReadable(tester, boundary, '$scene-google', {
          '名稱': find.text('Yamagata Station'),
          '開啟': find.text('在 Google 地圖開啟'),
        });
      });
    }
  }
  for (final brightness in Brightness.values) {
    for (final (backgroundName, background, reduceTransparency) in [
      ('white', Colors.white, false),
      ('black', Colors.black, false),
      ('reduced', Colors.white, true),
    ]) {
      final scene = '${brightness.name}-$backgroundName';
      testWidgets('$scene：地圖上的空狀態與路線錯誤都達 4.5:1', (tester) async {
        var boundary = await _pumpMapWithStops(
          tester,
          brightness: brightness,
          background: background,
          dayNum: 1,
          reduceTransparency: reduceTransparency,
          timeline: const [],
        );
        await _expectReadable(tester, boundary, scene, {
          '空狀態': find.text('此範圍尚無地點座標'),
        });

        boundary = await _pumpMapWithStops(
          tester,
          brightness: brightness,
          background: background,
          dayNum: 1,
          reduceTransparency: reduceTransparency,
          timeline: _routedStops,
        );
        await _expectReadable(tester, boundary, scene, {
          '路線錯誤': find.text('地圖查詢暫停中，請稍後再試'),
          '重試': find.text('重試'),
        });
      });

      testWidgets('$scene：無法載入日期的提示與重試都達 4.5:1', (tester) async {
        final boundary = await _pumpMapWithStops(
          tester,
          brightness: brightness,
          background: background,
          dayNum: 1,
          reduceTransparency: reduceTransparency,
          daysError: StateError('days'),
        );
        await _expectReadable(tester, boundary, scene, {
          '無法載入日期': find.text('無法載入日期'),
          '重試': find.text('重試'),
        });
      });
    }
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      for (final (backgroundName, background, reduceTransparency) in [
        ('white', Colors.white, false),
        ('black', Colors.black, false),
        ('reduced', Colors.white, true),
      ]) {
        for (final (size, textScale) in [
          (const Size(393, 852), 1.0),
          (const Size(320, 844), 3.2),
        ]) {
          final scene =
              '${platform.name}-${brightness.name}-$backgroundName-${size.width.round()}pt';
          testWidgets('$scene：路線載入中圖示不被遮住且對比達 3:1', (tester) async {
            final semantics = tester.ensureSemantics();
            tester.platformDispatcher.textScaleFactorTestValue = textScale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final boundary = await _pumpMapWithStops(
              tester,
              brightness: brightness,
              background: background,
              dayNum: 1,
              size: size,
              reduceTransparency: reduceTransparency,
              timeline: _routedStops,
              mapRepository: _PendingMapRepository(),
            );
            final spinner = find.byType(CircularProgressIndicator);
            final notice = find.ancestor(
              of: spinner,
              matching: find.byType(TpNavigationGlassTitleSurface),
            );
            final visible = tester.getRect(
              notice.evaluate().isEmpty ? spinner : notice,
            );
            for (final (name, finder) in [
              ('Day 列', find.byKey(const ValueKey('trip-map-day-selector'))),
              ('定位鈕', find.byKey(const ValueKey('trip-map-locate-button'))),
              ('行程下拉', find.byKey(const ValueKey('trip-map-trip-picker'))),
              ('帳號鈕', find.byType(TpAccountAvatarButton)),
              ('景點膠囊', find.byKey(const ValueKey('tp-bottom-accessory'))),
            ]) {
              expect(
                visible.overlaps(tester.getRect(finder)),
                isFalse,
                reason: '載入中圖示與$name重疊',
              );
            }
            await _expectReadable(tester, boundary, scene, {
              '載入中圖示': spinner,
            }, minimum: 3);
            final node = tester.getSemantics(find.bySemanticsLabel('路線載入中'));
            expect(node.flagsCollection.isLiveRegion, isTrue);
            semantics.dispose();
          }, variant: TargetPlatformVariant.only(platform));
        }
      }
    }
  }

  testWidgets('320pt 最大字級時地圖提示完整顯示，且不壓到日期列與定位鈕', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (message, timeline) in [
      ('此範圍尚無地點座標', const <TimelineEntry>[]),
      ('地圖查詢暫停中，請稍後再試', _routedStops),
    ]) {
      await _pumpMapWithStops(
        tester,
        brightness: Brightness.light,
        background: Colors.white,
        dayNum: 1,
        size: const Size(320, 844),
        timeline: timeline,
      );
      final notice = find.ancestor(
        of: find.text(message),
        matching: find.byType(TpNavigationGlassTitleSurface),
      );
      expect(notice, findsOneWidget);
      final outer = tester.getRect(notice);
      final text = tester.getRect(find.text(message));
      expect(outer.contains(text.topLeft), isTrue);
      expect(outer.contains(text.bottomRight), isTrue);
      expect(outer.left, greaterThanOrEqualTo(0));
      expect(outer.right, lessThanOrEqualTo(320));
      for (final key in ['trip-map-day-selector', 'trip-map-locate-button']) {
        expect(
          outer.overlaps(tester.getRect(find.byKey(ValueKey(key)))),
          isFalse,
          reason: '$message 壓到 $key',
        );
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('最大字級時景點膠囊的序號完整留在徽章內', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpMapWithStops(
      tester,
      brightness: Brightness.light,
      background: Colors.white,
      dayNum: 1,
    );
    for (final id in [1, 2]) {
      final badge = find.byKey(ValueKey('poi-number-$id'));
      final number = find.descendant(
        of: badge,
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(number);
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(paragraph.getMaxIntrinsicHeight(double.infinity)),
        reason: '序號 $id 的文字高度被徽章壓縮',
      );
      final outer = tester.getRect(badge);
      final inner = tester.getRect(number);
      expect(inner.top, greaterThanOrEqualTo(outer.top));
      expect(inner.bottom, lessThanOrEqualTo(outer.bottom));
      expect(inner.left, greaterThanOrEqualTo(outer.left));
      expect(inner.right, lessThanOrEqualTo(outer.right));
    }
  });
  testWidgets('降低透明度時行程下拉與景點膠囊改不透明底且文字達 4.5:1', (tester) async {
    for (final brightness in Brightness.values) {
      final boundary = await _pumpMapWithStops(
        tester,
        brightness: brightness,
        background: Colors.white,
        dayNum: 1,
        reduceTransparency: true,
      );
      await _expectReadable(tester, boundary, '${brightness.name}-reduced', {
        '行程下拉': find.text('Okinawa trip'),
        '目前景點主標': find.byKey(const ValueKey('entry-card-title-1')),
        '其他景點副標': find.byKey(const ValueKey('entry-card-meta-2')),
      });
    }
  });
}

const _legibilityStops = <TimelineEntry>[
  TimelineEntry(
    id: 1,
    sortOrder: 0,
    version: 0,
    title: 'Yamagata',
    master: EntryPoiInfo(poiId: 1, lat: 38.24, lng: 140.32, type: 'attraction'),
    startTime: '09:00',
  ),
  TimelineEntry(
    id: 2,
    sortOrder: 1,
    version: 0,
    title: 'Zao Onsen',
    startTime: '13:00',
  ),
];

const _routedStops = <TimelineEntry>[
  TimelineEntry(
    id: 1,
    sortOrder: 0,
    version: 0,
    title: 'Yamagata',
    master: EntryPoiInfo(poiId: 1, lat: 38.24, lng: 140.32),
  ),
  TimelineEntry(
    id: 2,
    sortOrder: 1,
    version: 0,
    title: 'Zao Onsen',
    master: EntryPoiInfo(poiId: 2, lat: 38.17, lng: 140.39),
  ),
];

class _PendingMapRepository implements MapRepository {
  @override
  Future<TripRouteResult> fetchRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    cancelToken,
  }) => Completer<TripRouteResult>().future;
}

class _FailingMapRepository implements MapRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw ApiError.fromResponse(503, {
        'error': {'code': 'MAPS_LOCKED', 'message': '地圖查詢暫停中，請稍後再試'},
      });
}

Future<GlobalKey> _pumpMapWithStops(
  WidgetTester tester, {
  required Brightness brightness,
  required Color background,
  required int dayNum,
  bool reduceTransparency = false,
  ValueChanged<TripMapCanvasConfig>? onCanvas,
  Size size = const Size(560, 844),
  List<TimelineEntry> timeline = _legibilityStops,
  Object? daysError,
  MapRepository? mapRepository,
}) async {
  await _loadFonts(tester);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final boundary = GlobalKey();
  final base = brightness == Brightness.dark
      ? AppTheme.dark()
      : AppTheme.light();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        mapRepositoryProvider.overrideWithValue(
          mapRepository ?? _FailingMapRepository(),
        ),
        tripDaysProvider.overrideWith(
          (ref, tripId) => daysError != null
              ? Stream.error(daysError)
              : Stream.value([
                  TripDay(
                    id: dayNum,
                    dayNum: dayNum,
                    version: 0,
                    timeline: timeline,
                  ),
                ]),
        ),
        myTripsProvider.overrideWith((ref) => Stream.value(_switchableTrips)),
      ],
      child: _routedApp(
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'MapControlsRegression'),
        ),
        home: AppAccessibilityScope(
          reduceTransparency: reduceTransparency,
          child: TpAccountActionScope(
            onOpen: (_) {},
            child: RepaintBoundary(
              key: boundary,
              child: TripMapScreen(
                tripId: 'legibility',
                initialDayNum: dayNum,
                mapBuilder: (config) {
                  onCanvas?.call(config);
                  return ColoredBox(color: background);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (mapRepository != null) {
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return boundary;
  }
  await tester.pumpAndSettle();
  return boundary;
}

/// 底色取文字範圍內最多的像素，前景取最極端的十個像素，都是實際合成後的顏色。
Future<void> _expectReadable(
  WidgetTester tester,
  GlobalKey boundary,
  String scene,
  Map<String, Finder> texts, {
  double minimum = 4.5,
}) async {
  const scale = 3.0;
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final raster = (await tester.runAsync(() async {
    final image = await render.toImage(pixelRatio: scale);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final result = _Raster(bytes, image.width);
    image.dispose();
    return result;
  }))!;
  final ratios = <String, double>{};
  for (final MapEntry(key: name, value: finder) in texts.entries) {
    final rect = tester.getRect(finder);
    ratios[name] = raster.textContrast(
      Rect.fromLTRB(
        rect.left * scale,
        rect.top * scale,
        rect.right * scale,
        rect.bottom * scale,
      ),
    );
  }
  if (const bool.fromEnvironment('PRINT_CONTRAST')) {
    ratios.forEach(
      (name, ratio) =>
          debugPrint('CONTRAST $scene $name ${ratio.toStringAsFixed(2)}'),
    );
  }
  ratios.removeWhere((_, ratio) => ratio >= minimum);
  expect(ratios, isEmpty, reason: '$scene 有內容對比不足 $minimum:1');
}

/// 兩個行程才會啟用切換；單一行程時標題停用切換但仍顯示目前行程。
const _switchableTrips = [
  TripSummary(tripId: 'legibility', name: 'Okinawa', title: 'Okinawa trip'),
  TripSummary(tripId: 'legibility-2', name: 'Kyushu', title: 'Kyushu trip'),
];

/// 真行程地圖：媒體背景宣告、浮動 header 與標題都由真畫面組裝，只替換圖磚。
Future<void> _pumpTripMapHeader(
  WidgetTester tester, {
  required ThemeData theme,
  required List<TripSummary> trips,
  bool highContrast = false,
  bool reduceTransparency = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tripDaysProvider.overrideWith(
          (ref, tripId) => Stream.value([
            for (var day = 1; day <= 5; day++)
              TripDay(id: day, dayNum: day, version: 0),
          ]),
        ),
        myTripsProvider.overrideWith((ref) => Stream.value(trips)),
      ],
      child: _routedApp(
        theme: theme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: highContrast),
            child: AppAccessibilityScope(
              reduceTransparency: reduceTransparency,
              child: TpAccountActionScope(
                onOpen: (_) {},
                child: TripMapScreen(
                  tripId: 'legibility',
                  initialDayNum: 1,
                  mapBuilder: (_) => const ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 標題最後畫出來的文字色：讀 RenderParagraph 的有效 style，不讀按鈕 style。
Color? _renderedTitleColor(WidgetTester tester) => tester
    .renderObject<RenderParagraph>(find.text('Okinawa trip'))
    .text
    .style
    ?.color;

Widget _routedApp({required ThemeData theme, required Widget home}) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => home),
      GoRoute(
        path: '/account',
        builder: (context, state) => const Scaffold(body: Text('帳號目的地')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(theme: theme, routerConfig: router);
}

Future<({GlobalKey boundary, Rect date, Rect account})> _pumpControls(
  WidgetTester tester, {
  Brightness brightness = Brightness.dark,
  Color background = Colors.white,
  Color? referenceColor,
  bool onMedia = true,
  bool highContrast = false,
  bool reduceTransparency = false,
  TextScaler textScaler = TextScaler.noScaling,
  ValueChanged<int>? onSelected,
  ValueChanged<BuildContext>? onAccount,
}) async {
  await _loadFonts(tester);
  await tester.binding.setSurfaceSize(const Size(390, 250));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final boundary = GlobalKey();
  final base = brightness == Brightness.dark
      ? AppTheme.dark()
      : AppTheme.light();
  await tester.pumpWidget(
    _routedApp(
      theme: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: 'MapControlsRegression'),
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 250),
          highContrast: highContrast,
          textScaler: textScaler,
        ),
        child: AppAccessibilityScope(
          reduceTransparency: reduceTransparency,
          child: TpMediaBackdropScope(
            onMedia: onMedia,
            child: TpAccountActionScope(
              onOpen: onAccount ?? (_) {},
              child: RepaintBoundary(
                key: boundary,
                child: ColoredBox(
                  color: background,
                  child: Stack(
                    children: [
                      if (referenceColor != null)
                        Positioned(
                          left: 12,
                          top: 12,
                          width: 24,
                          height: 24,
                          child: ColoredBox(color: referenceColor),
                        ),
                      Positioned(
                        left: 12,
                        top: 80,
                        right: 12,
                        child: TpHorizontalSelector<int>(
                          value: 1,
                          options: [
                            for (var day = 0; day < 12; day++)
                              TpScopeOption(
                                value: day,
                                label: day == 0 ? 'All' : 'Day $day',
                                key: ValueKey('day-$day'),
                              ),
                          ],
                          onSelected: onSelected ?? (_) {},
                        ),
                      ),
                      Positioned(
                        right: 12,
                        top: 12,
                        child: const TpAccountAvatarButton(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    boundary: boundary,
    date: tester.getRect(find.text('Day 2')),
    account: tester.getRect(find.byIcon(CupertinoIcons.person_crop_circle)),
  );
}

Future<_Raster> _capture(
  WidgetTester tester,
  ({GlobalKey boundary, Rect date, Rect account}) scene,
  String name,
) async {
  final boundary =
      scene.boundary.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final result = _Raster(bytes, image.width);
    const directory = String.fromEnvironment('MAP_CONTROL_ARTIFACTS');
    if (directory.isNotEmpty) {
      debugPrint(
        '$name: 日期 ${result.contrast(scene.date).toStringAsFixed(3)}；帳號 ${result.contrast(scene.account).toStringAsFixed(3)}',
      );
      await Directory(directory).create(recursive: true);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$directory/$name.png').writeAsBytes(png.buffer.asUint8List());
    }
    image.dispose();
    return result;
  }))!;
}

class _Raster {
  _Raster(this.bytes, this.width);
  final ByteData bytes;
  final int width;

  Color pixel(int x, int y) {
    final offset = (y * width + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(offset + 3),
      bytes.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
  }

  Color backing(Rect rect) =>
      pixel(rect.center.dx.floor(), (rect.top - 5).floor());

  double textContrast(Rect rect) {
    final counts = <Color, int>{};
    for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
      for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
        counts.update(pixel(x, y), (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final background = counts.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
    return _contrast(rect, background.computeLuminance());
  }

  double contrast(Rect rect) =>
      _contrast(rect, backing(rect).computeLuminance());

  double _contrast(Rect rect, double background) {
    final ratios = <double>[];
    for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
      for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
        final foreground = pixel(x, y).computeLuminance();
        ratios.add(
          foreground > background
              ? (foreground + .05) / (background + .05)
              : (background + .05) / (foreground + .05),
        );
      }
    }
    // 至少十個筆畫內部像素，避免單一亮點或抗鋸齒邊緣冒充可讀前景。
    ratios.sort((a, b) => b.compareTo(a));
    return ratios.take(10).reduce((a, b) => a + b) / 10;
  }
}

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    // Ahem 無法代表可讀性；固定測試字型，不依賴各主機的 SDK 快取。
    final loader = FontLoader('MapControlsRegression');
    for (final weight in ['regular', 'bold']) {
      final font = File('test/fixtures/fonts/roboto-$weight.ttf');
      loader.addFont(
        Future.value(ByteData.sublistView(font.readAsBytesSync())),
      );
    }
    await loader.load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });
}
