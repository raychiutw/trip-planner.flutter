import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_brand_hero.dart';

const _hero = TpBrandHero(
  eyebrowIcon: CupertinoIcons.location_solid,
  eyebrow: '沖繩 · 日本',
  title: '2026 沖繩自駕五日遊',
  subtitle: '7/1（三）– 7/5（日）· 4 位旅伴',
  stats: [
    TpBrandHeroStat(label: '停留點', value: '18'),
    TpBrandHeroStat(label: '已記帳', value: '¥42,300'),
    TpBrandHeroStat(label: '出發倒數', value: '12 天', emphasized: true),
  ],
);

final _themes = <String, ThemeData>{
  '淺色': AppTheme.light(),
  '深色': AppTheme.dark(),
  '淺色＋提高對比': AppTheme.light(highContrast: true),
  '深色＋提高對比': AppTheme.dark(highContrast: true),
};

Future<GlobalKey> _pumpHero(
  WidgetTester tester,
  ThemeData theme, {
  Widget hero = _hero,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: RepaintBoundary(
        key: boundary,
        child: Scaffold(
          body: SafeArea(
            child: Padding(padding: const EdgeInsets.all(16), child: hero),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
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

  double _ratio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return la > lb ? (la + .05) / (lb + .05) : (lb + .05) / (la + .05);
  }

  /// 文字左側緊鄰的底色對文字框內前景筆畫（取對比最高的十個像素平均）。
  double textContrast(Rect rect) {
    final background = pixel((rect.left - 2).floor(), rect.center.dy.floor());
    final ratios = <double>[
      for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++)
        for (var x = rect.left.ceil(); x < rect.right.floor(); x++)
          _ratio(pixel(x, y), background),
    ]..sort((a, b) => b.compareTo(a));
    return ratios.take(10).reduce((a, b) => a + b) / 10;
  }

  double areaContrast(Offset inside, Offset outside) => _ratio(
    pixel(inside.dx.floor(), inside.dy.floor()),
    pixel(outside.dx.floor(), outside.dy.floor()),
  );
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
  for (final MapEntry(key: name, value: theme) in _themes.entries) {
    testWidgets('$name：hero 文字對實際底色 ≥4.5:1、實心狀態格 ≥3:1', (tester) async {
      final boundary = await _pumpHero(tester, theme);
      final raster = await _capture(tester, boundary);
      for (final text in [
        '沖繩 · 日本',
        '2026 沖繩自駕五日遊',
        '7/1（三）– 7/5（日）· 4 位旅伴',
        '停留點',
        '18',
        '已記帳',
        '¥42,300',
        '出發倒數',
        '12 天',
      ]) {
        final contrast = raster.textContrast(tester.getRect(find.text(text)));
        expect(contrast, greaterThanOrEqualTo(4.5), reason: '$name「$text」');
      }
      final solid = tester.getRect(
        find.byKey(const ValueKey('tp-brand-hero-stat-出發倒數')),
      );
      expect(
        raster.areaContrast(
          solid.center.translate(0, solid.height / 2 - 2),
          Offset(solid.center.dx, solid.bottom + 4),
        ),
        greaterThanOrEqualTo(3),
        reason: '$name 實心狀態格對 hero 底色',
      );
    });
  }

  testWidgets('hero 有品牌底色，不是頁面底色', (tester) async {
    final boundary = await _pumpHero(tester, AppTheme.light());
    final raster = await _capture(tester, boundary);
    final hero = tester.getRect(find.byType(TpBrandHero));
    final inside = raster.pixel(hero.left.floor() + 4, hero.center.dy.floor());
    final outside = raster.pixel(hero.left.floor() - 4, hero.center.dy.floor());
    expect(inside, isNot(outside));
  });

  testWidgets('螢幕閱讀器：標題是 header、統計格念成「標籤 值」、裝飾圖形略過', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpHero(tester, AppTheme.light());
    expect(find.bySemanticsLabel('2026 沖繩自駕五日遊'), findsOneWidget);
    final title = tester.getSemantics(find.bySemanticsLabel('2026 沖繩自駕五日遊'));
    expect(title.flagsCollection.isHeader, isTrue);
    expect(find.bySemanticsLabel('出發倒數 12 天'), findsOneWidget);
    expect(find.bySemanticsLabel('停留點 18'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ExcludeSemantics),
        matching: find.byKey(const ValueKey('tp-brand-hero-decoration')),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('沒有統計格與 eyebrow 時只顯示標題與副標', (tester) async {
    await _pumpHero(
      tester,
      AppTheme.light(),
      hero: const TpBrandHero(title: '你應收 ¥3,250', subtitle: '4 人'),
    );
    expect(find.text('你應收 ¥3,250'), findsOneWidget);
    expect(find.text('4 人'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-brand-hero-stats')), findsNothing);
  });

  testWidgets('選用的主要動作顯示在 hero 內', (tester) async {
    await _pumpHero(
      tester,
      AppTheme.light(),
      hero: TpBrandHero(
        title: '讓 AI 幫你排行程',
        action: FilledButton(onPressed: () {}, child: const Text('連接 Bot')),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(TpBrandHero),
        matching: find.widgetWithText(FilledButton, '連接 Bot'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('統計格最多一格實心', (tester) async {
    await _pumpHero(
      tester,
      AppTheme.light(),
      hero: const TpBrandHero(
        title: 't',
        stats: [
          TpBrandHeroStat(label: 'a', value: '1', emphasized: true),
          TpBrandHeroStat(label: 'b', value: '2', emphasized: true),
        ],
      ),
    );
    expect(tester.takeException(), isAssertionError);
  });
}
