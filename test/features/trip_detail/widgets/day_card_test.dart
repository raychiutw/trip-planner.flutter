import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/features/trip_detail/widgets/day_card.dart';
import 'package:tripline/theme/app_theme.dart';

const _naha = TripDay(
  id: 1,
  dayNum: 1,
  date: '2026-07-01',
  dayOfWeek: '三',
  label: '那霸市區',
  title: '舊自訂標題',
  version: 0,
  timeline: [
    TimelineEntry(
      id: 11,
      sortOrder: 0,
      version: 0,
      startTime: '09:00',
      endTime: '10:30',
      title: 'A',
      travel: Travel(type: 'car', distanceM: 1200),
    ),
    TimelineEntry(
      id: 12,
      sortOrder: 1,
      version: 0,
      startTime: '17:00',
      endTime: '19:00',
      title: 'B',
      travel: Travel(type: 'car', distanceM: 999999),
    ),
  ],
);

final _themes = <String, ThemeData>{
  '淺色': AppTheme.light(),
  '深色': AppTheme.dark(),
  '淺色＋提高對比': AppTheme.light(highContrast: true),
  '深色＋提高對比': AppTheme.dark(highContrast: true),
};

Future<GlobalKey> pumpCard(
  WidgetTester tester,
  TripDay day, {
  List<TripSegment> segments = const [],
  ThemeData? theme,
}) async {
  final boundary = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: RepaintBoundary(
        key: boundary,
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: DayCard(day: day, segments: segments),
          ),
        ),
      ),
    ),
  );
  return boundary;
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

  static double ratio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return la > lb ? (la + .05) / (lb + .05) : (lb + .05) / (la + .05);
  }

  double textContrast(Rect rect, {Offset? backgroundAt}) {
    final at = backgroundAt ?? Offset(rect.left - 2, rect.center.dy);
    final background = pixel(at.dx.floor(), at.dy.floor());
    final ratios = <double>[
      for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++)
        for (var x = rect.left.ceil(); x < rect.right.floor(); x++)
          ratio(pixel(x, y), background),
    ]..sort((a, b) => b.compareTo(a));
    return ratios.take(10).reduce((a, b) => a + b) / 10;
  }
}

Future<_Raster> _capture(WidgetTester tester, GlobalKey boundary) async {
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await render.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final raster = _Raster(bytes, image.width);
    image.dispose();
    return raster;
  }))!;
}

void main() {
  group('DayCard', () {
    testWidgets('序號方塊、日期、當天標題與摘要（停留點 · 距離 · 時長）', (tester) async {
      await pumpCard(tester, _naha);

      final badge = find.byKey(const ValueKey('day-card-badge-1'));
      expect(
        find.descendant(of: badge, matching: find.text('Day')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: badge, matching: find.text('1')),
        findsOneWidget,
      );
      expect(find.text('7/1（三）'), findsOneWidget);
      expect(find.text('那霸市區'), findsOneWidget);
      expect(find.text('2 個停留點 · 1 km · 10 小時'), findsOneWidget);
      expect(find.text('舊自訂標題'), findsNothing);
      expect(tester.widget<Text>(find.text('7/1（三）')).style?.fontSize, 13);
      expect(tester.widget<Text>(find.text('那霸市區')).style?.fontSize, 20);
      expect(
        tester.widget<Text>(find.text('2 個停留點 · 1 km · 10 小時')).style?.fontSize,
        13,
      );
    });

    testWidgets('沒有當天標題時日期就是標題，不重複顯示', (tester) async {
      await pumpCard(
        tester,
        const TripDay(
          id: 3,
          dayNum: 3,
          date: '2026-06-12',
          dayOfWeek: '週五',
          version: 0,
        ),
      );
      expect(find.text('6/12（五）'), findsOneWidget);
      expect(tester.widget<Text>(find.text('6/12（五）')).style?.fontSize, 20);
    });

    testWidgets('當天沒有停留點時不顯示摘要，也不顯示「0 個停留點」（與 Web 一致）', (tester) async {
      await pumpCard(
        tester,
        const TripDay(
          id: 3,
          dayNum: 3,
          date: '2026-06-12',
          dayOfWeek: '週五',
          version: 0,
        ),
      );
      expect(find.textContaining('停留點'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('day-card-3')),
          matching: find.byType(Text),
        ),
        findsNWidgets(3),
      );
    });

    testWidgets('沒有日期也沒有標題時，標題退回 Day N', (tester) async {
      await pumpCard(tester, const TripDay(id: 2, dayNum: 2, version: 0));
      expect(find.text('Day 2'), findsOneWidget);
      expect(find.textContaining('（'), findsNothing);
    });

    testWidgets('距離優先用相鄰停留點的 segment，總距離 0 不顯示 km', (tester) async {
      const day = TripDay(
        id: 1,
        dayNum: 1,
        version: 0,
        timeline: [
          TimelineEntry(id: 11, sortOrder: 0, version: 0, title: 'A'),
          TimelineEntry(
            id: 12,
            sortOrder: 1,
            version: 0,
            title: 'B',
            travel: Travel(type: 'car', distanceM: 999999),
          ),
          TimelineEntry(id: 13, sortOrder: 2, version: 0, title: 'C'),
        ],
      );
      await pumpCard(
        tester,
        day,
        segments: const [
          TripSegment(
            id: 1,
            fromEntryId: 11,
            toEntryId: 12,
            mode: 'driving',
            distanceM: 5000,
            version: 1,
          ),
          TripSegment(
            id: 2,
            fromEntryId: 12,
            toEntryId: 13,
            mode: 'driving',
            distanceM: 7000,
            version: 1,
          ),
        ],
      );
      expect(find.text('3 個停留點 · 12 km'), findsOneWidget);

      await pumpCard(
        tester,
        const TripDay(
          id: 1,
          dayNum: 1,
          version: 0,
          timeline: [
            TimelineEntry(id: 11, sortOrder: 0, version: 0, title: 'A'),
            TimelineEntry(id: 12, sortOrder: 1, version: 0, title: 'B'),
          ],
        ),
      );
      expect(find.text('2 個停留點'), findsOneWidget);
      expect(find.textContaining('小時'), findsNothing);
    });

    testWidgets('時長取當天最早開始到最晚結束，四捨五入到小時', (tester) async {
      await pumpCard(
        tester,
        const TripDay(
          id: 1,
          dayNum: 1,
          version: 0,
          timeline: [
            TimelineEntry(
              id: 11,
              sortOrder: 0,
              version: 0,
              time: '08:40',
              title: 'A',
            ),
            TimelineEntry(
              id: 12,
              sortOrder: 1,
              version: 0,
              startTime: '10:00',
              endTime: '11:20',
              title: 'B',
            ),
          ],
        ),
      );
      expect(find.text('2 個停留點 · 3 小時'), findsOneWidget);
    });

    testWidgets('螢幕閱讀器：標題是 header 並帶 Day 序號，序號方塊不重複念', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpCard(tester, _naha);

      final title = tester.getSemantics(find.bySemanticsLabel('Day 1：那霸市區'));
      expect(title.flagsCollection.isHeader, isTrue);
      expect(
        find.descendant(
          of: find.byType(ExcludeSemantics),
          matching: find.byKey(const ValueKey('day-card-badge-1')),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('色卡有品牌底色，不是頁面底色', (tester) async {
      final boundary = await pumpCard(tester, _naha);
      final raster = await _capture(tester, boundary);
      final card = tester.getRect(find.byKey(const ValueKey('day-card-1')));
      expect(
        raster.pixel(card.right.floor() - 6, card.center.dy.floor()),
        isNot(raster.pixel(card.right.floor() + 6, card.center.dy.floor())),
      );
    });

    for (final MapEntry(key: name, value: theme) in _themes.entries) {
      testWidgets('$name：色卡文字對實際底色 ≥4.5:1、序號方塊 ≥3:1', (tester) async {
        tester.view.physicalSize = const Size(390, 400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final boundary = await pumpCard(tester, _naha, theme: theme);
        final raster = await _capture(tester, boundary);
        for (final text in ['7/1（三）', '那霸市區', '2 個停留點 · 1 km · 10 小時']) {
          expect(
            raster.textContrast(tester.getRect(find.text(text))),
            greaterThanOrEqualTo(4.5),
            reason: '$name「$text」',
          );
        }
        final badge = tester.getRect(
          find.byKey(const ValueKey('day-card-badge-1')),
        );
        final number = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('day-card-badge-1')),
            matching: find.text('1'),
          ),
        );
        expect(
          raster.textContrast(
            number,
            backgroundAt: badge.topLeft.translate(8, 8),
          ),
          greaterThanOrEqualTo(4.5),
          reason: '$name 序號',
        );
        expect(
          _Raster.ratio(
            raster.pixel(badge.left.floor() + 8, badge.top.floor() + 8),
            raster.pixel(badge.left.floor() - 4, badge.center.dy.floor()),
          ),
          greaterThanOrEqualTo(3),
          reason: '$name 序號方塊對色卡底',
        );
      });
    }

    testWidgets('200% Dynamic Type 會換行且不溢出', (tester) async {
      tester.view.physicalSize = const Size(358, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      await pumpCard(tester, _naha);

      expect(tester.takeException(), isNull);
      expect(find.text('那霸市區'), findsOneWidget);
    });
  });
}
