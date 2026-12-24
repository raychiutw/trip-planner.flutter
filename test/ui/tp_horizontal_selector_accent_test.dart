import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_glass_surface.dart';
import 'package:tripline/ui/tp_horizontal_selector.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

class _Case {
  const _Case(
    this.name, {
    this.dark = false,
    this.highContrast = false,
    this.reduceTransparency = false,
    this.onMedia = false,
  });

  final String name;
  final bool dark;
  final bool highContrast;
  final bool reduceTransparency;
  final bool onMedia;

  bool get opaque => highContrast || reduceTransparency;

  ThemeData get theme => dark
      ? AppTheme.dark(highContrast: highContrast)
      : AppTheme.light(highContrast: highContrast);
}

const _cases = [
  _Case('淺色'),
  _Case('深色', dark: true),
  _Case('淺色提高對比', highContrast: true),
  _Case('深色提高對比', dark: true, highContrast: true),
  _Case('淺色降低透明度', reduceTransparency: true),
  _Case('深色降低透明度', dark: true, reduceTransparency: true),
  _Case('地圖淺色', onMedia: true),
  _Case('地圖深色', dark: true, onMedia: true),
  _Case('地圖降低透明度', reduceTransparency: true, onMedia: true),
];

Future<void> _pump(WidgetTester tester, _Case c) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: c.theme,
      home: AppAccessibilityScope(
        reduceTransparency: c.reduceTransparency,
        child: MediaQuery(
          data: MediaQueryData(highContrast: c.highContrast),
          child: TpMediaBackdropScope(
            onMedia: c.onMedia,
            child: Scaffold(
              body: TpHorizontalSelector<int>(
                value: 1,
                options: const [
                  TpScopeOption(value: 0, label: '總覽'),
                  TpScopeOption(value: 1, label: 'Day 1'),
                ],
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<Uint8List> _pixelsAt(WidgetTester tester, double textScale) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('selector'),
            child: TpHorizontalSelector<int>(
              value: 1,
              options: const [
                TpScopeOption(value: 0, label: '總覽'),
                TpScopeOption(value: 1, label: 'Day 1'),
                TpScopeOption(value: 2, label: 'Day 2'),
              ],
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('selector')),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

void main() {
  testWidgets('開著時改字級，選取底仍對準選中的 Day', (tester) async {
    await _pixelsAt(tester, 1);
    final changed = await _pixelsAt(tester, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    final fresh = await _pixelsAt(tester, 2);
    expect(listEquals(changed, fresh), isTrue);
  });

  for (final c in _cases) {
    testWidgets('選中 Day 是淡柔褐底＋柔褐前景，文字對比 ≥4.5（${c.name}）', (tester) async {
      await _pump(tester, c);
      final scheme = c.theme.colorScheme;
      final control = tester.widget<GlassSegmentedControl>(
        find.byType(GlassSegmentedControl),
      );
      final track = control.backgroundColor!;
      final indicator = control.indicatorColor!;
      final selectedText = tester
          .widget<Text>(find.text('Day 1'))
          .style!
          .color!;

      final expectedIndicator = c.opaque
          ? Color.alphaBlend(scheme.primaryContainer, track)
          : scheme.primaryContainer;
      expect(indicator, expectedIndicator);
      if (c.opaque || c.onMedia) {
        expect(indicator.a, 1, reason: '降低透明度、提高對比與地圖上選取底不透明');
      }
      expect(selectedText, scheme.primary);

      final backdrops = c.onMedia
          ? const [Colors.white, Colors.black]
          : [scheme.surface];
      for (final backdrop in backdrops) {
        final behind = Color.alphaBlend(track, backdrop);
        final fill = Color.alphaBlend(indicator, behind);
        expect(
          _contrast(selectedText, fill),
          greaterThanOrEqualTo(4.5),
          reason: '選中文字對淡柔褐底（背景 $backdrop）',
        );
      }
      final unselected = tester.widget<Text>(find.text('總覽')).style!.color!;
      expect(
        (unselected.r, unselected.g, unselected.b),
        isNot((selectedText.r, selectedText.g, selectedText.b)),
        reason: '選中不只靠底色，前景也不同',
      );
    });
  }
}
