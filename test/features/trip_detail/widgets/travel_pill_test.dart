import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/features/trip_detail/widgets/travel_pill.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_transit_icon.dart';

Future<void> pumpPill(
  WidgetTester tester,
  Travel travel, {
  String? statusLabel,
  TextScaler textScaler = TextScaler.noScaling,
  double? width,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: textScaler),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: TravelPill(travel: travel, statusLabel: statusLabel),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('TravelPill.iconForType', () {
    test('已知類型對應 icon', () {
      expect(TravelPill.iconForType('walk'), Icons.directions_walk);
      expect(TravelPill.iconForType('car'), Icons.directions_car);
      expect(TravelPill.iconForType('drive'), Icons.directions_car);
      expect(TravelPill.iconForType('taxi'), Icons.local_taxi);
      expect(TravelPill.iconForType('bus'), Icons.directions_bus);
      expect(TravelPill.iconForType('train'), Icons.train);
      expect(TravelPill.iconForType('tram'), Icons.tram);
      expect(TravelPill.iconForType('flight'), Icons.flight);
      expect(TravelPill.iconForType('ferry'), Icons.directions_boat);
      expect(TravelPill.iconForType('bike'), Icons.directions_bike);
    });

    test('未知類型 → Icons.route', () {
      expect(TravelPill.iconForType('teleport'), Icons.route);
    });
  });

  group('TravelPill 渲染', () {
    testWidgets('有 min → 「N 分鐘」', (tester) async {
      await pumpPill(tester, const Travel(type: 'walk', min: 12));
      expect(find.text('12 分鐘'), findsOneWidget);
      expect(find.byIcon(Icons.directions_walk), findsOneWidget);

      final pill = tester.widget<Container>(
        find.byKey(const ValueKey('travel-pill')),
      );
      expect(
        pill.padding,
        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      );
      expect(
        tester.getSize(find.byIcon(Icons.directions_walk)),
        const Size(17, 17),
      );
      expect(tester.widget<Text>(find.text('12 分鐘')).style?.fontSize, 13);
    });

    testWidgets('無 min 有 desc → 顯示 desc', (tester) async {
      await pumpPill(tester, const Travel(type: 'train', desc: '搭單軌到首里'));
      expect(find.text('搭單軌到首里'), findsOneWidget);
    });

    testWidgets('min 與 desc 皆無 → 「移動」', (tester) async {
      await pumpPill(tester, const Travel(type: 'bus'));
      expect(find.text('移動'), findsOneWidget);
    });

    // 距離顯示（對齊 web「20 分鐘 · 11 km」）
    testWidgets('min 與 distanceM 皆有 → 「N 分鐘 · K km」', (tester) async {
      await pumpPill(
        tester,
        const Travel(type: 'car', min: 20, distanceM: 11000),
      );
      expect(find.text('20 分鐘 · 11 km'), findsOneWidget);
    });

    testWidgets('僅 distanceM（1–10 km）→ 一位小數，與交通視窗相同', (tester) async {
      await pumpPill(tester, const Travel(type: 'walk', distanceM: 5500));
      expect(find.text('5.5 km'), findsOneWidget);
    });

    testWidgets('僅 distanceM(<1000m) → 「M m」', (tester) async {
      await pumpPill(tester, const Travel(type: 'walk', distanceM: 350));
      expect(find.text('350 m'), findsOneWidget);
    });

    testWidgets('min 與 distanceM 皆無、有 desc → 顯示 desc', (tester) async {
      await pumpPill(tester, const Travel(type: 'train', desc: '接駁車'));
      expect(find.text('接駁車'), findsOneWidget);
    });

    testWidgets('min 與 distanceM 與 desc 皆無 → 「移動」（fallback 不變）', (
      tester,
    ) async {
      await pumpPill(tester, const Travel(type: 'ferry'));
      expect(find.text('移動'), findsOneWidget);
    });

    testWidgets('transit submode 顯示具體交通方式', (tester) async {
      await pumpPill(
        tester,
        const Travel(type: 'transit', submode: 'hsr', min: 90),
      );
      expect(find.text('高鐵 · 90 分鐘'), findsOneWidget);
      expect(find.byIcon(Icons.train), findsNothing);
      expect(
        tester.widget<TpTransitIcon>(find.byType(TpTransitIcon)).glyph,
        TpTransitGlyph.hsr,
      );
    });

    testWidgets('單軌、地鐵、高鐵各用不同專屬圖示，火車維持 Icons.train', (tester) async {
      final glyphs = <TpTransitGlyph>{};
      for (final sub in ['monorail', 'metro', 'hsr']) {
        await pumpPill(tester, Travel(type: 'transit', submode: sub, min: 5));
        glyphs.add(
          tester.widget<TpTransitIcon>(find.byType(TpTransitIcon)).glyph,
        );
        expect(find.byIcon(Icons.train), findsNothing);
      }
      expect(glyphs, TpTransitGlyph.values.toSet());
      await pumpPill(
        tester,
        const Travel(type: 'transit', submode: 'train', min: 5),
      );
      expect(find.byIcon(Icons.train), findsOneWidget);
      expect(find.byType(TpTransitIcon), findsNothing);
    });

    testWidgets('sameplace 顯示中性「不需計算路程」marker', (tester) async {
      await pumpPill(tester, const Travel(type: 'transit', sameplace: true));
      expect(find.text('不需計算路程'), findsOneWidget);
      expect(find.byKey(const ValueKey('travel-no-travel')), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.location), findsOneWidget);
    });

    testWidgets('segment 是顯示 source of truth', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: TravelPill(
              travel: Travel(type: 'car', min: 5),
              segment: TripSegment(
                id: 1,
                mode: 'transit',
                submode: 'metro',
                min: 20,
                computedAt: 1783904400000,
                version: 1,
              ),
            ),
          ),
        ),
      );
      expect(find.text('地鐵 · 20 分鐘'), findsOneWidget);
      expect(find.text('5 分鐘'), findsNothing);
    });

    testWidgets('stale segment 隱藏舊估值並標示待更新', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: TravelPill(
              segment: TripSegment(
                id: 1,
                mode: 'driving',
                min: 20,
                distanceM: 5000,
                computedAt: null,
                isStale: true,
                version: 1,
              ),
            ),
          ),
        ),
      );

      expect(find.text('車程待更新'), findsOneWidget);
      expect(find.textContaining('20'), findsNothing);
      expect(find.textContaining('km'), findsNothing);
      expect(find.byKey(const ValueKey('travel-stale')), findsOneWidget);
    });

    testWidgets('statusLabel 顯示重算中狀態並隱藏舊分鐘距離', (tester) async {
      await pumpPill(
        tester,
        const Travel(type: 'car', min: 20, distanceM: 11000),
        statusLabel: '車程重新計算中',
      );

      expect(find.text('車程重新計算中'), findsOneWidget);
      expect(find.text('20 分鐘 · 11 km'), findsNothing);
    });

    testWidgets('交通說明與分鐘、不需計算路程、重算狀態並存', (tester) async {
      for (final (travel, status, label) in [
        (
          const Travel(type: 'train', min: 12, desc: ' 10:05 特急 '),
          null,
          '12 分鐘',
        ),
        (
          const Travel(type: 'transit', sameplace: true, desc: '10:05 特急'),
          null,
          '不需計算路程',
        ),
        (
          const Travel(type: 'car', min: 12, desc: '10:05 特急'),
          '車程重新計算中',
          '車程重新計算中',
        ),
      ]) {
        await pumpPill(tester, travel, statusLabel: status);
        expect(find.text(label), findsOneWidget);
        expect(find.text('10:05 特急'), findsOneWidget);
      }
    });

    testWidgets('空白交通說明不佔位', (tester) async {
      await pumpPill(tester, const Travel(type: 'car', min: 12));
      final height = tester.getSize(find.byType(TravelPill)).height;
      for (final desc in ['', '   ']) {
        await pumpPill(tester, Travel(type: 'car', min: 12, desc: desc));
        expect(tester.getSize(find.byType(TravelPill)).height, height);
        expect(
          find.descendant(
            of: find.byType(TravelPill),
            matching: find.byType(Text),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('segment 的交通說明優先，清空後不顯示舊說明', (tester) async {
      for (final description in ['11:20 普通車', null]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: TravelPill(
                travel: const Travel(type: 'car', min: 5, desc: '10:05 特急'),
                segment: TripSegment(
                  id: 1,
                  mode: 'transit',
                  min: 20,
                  description: description,
                  version: 1,
                ),
              ),
            ),
          ),
        );
        expect(find.text('10:05 特急'), findsNothing);
        expect(
          find.text('11:20 普通車'),
          description == null ? findsNothing : findsOneWidget,
        );
      }
    });

    testWidgets('390pt 與 200% 文字可完整換行最長交通狀態', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpPill(
        tester,
        const Travel(type: 'car'),
        statusLabel: '缺座標，無法計算車程',
        textScaler: const TextScaler.linear(2),
        width: 300,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('缺座標，無法計算車程'), findsOneWidget);
      expect(
        tester.getRect(find.text('缺座標，無法計算車程')).right,
        lessThanOrEqualTo(390),
      );
    });
  });
}
