import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_glass_surface.dart';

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

Future<void> _pump(WidgetTester tester, _Case c, {bool inline = false}) async {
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
              body: Align(
                alignment: Alignment.bottomCenter,
                child: TpNavigationGlassTabBar(
                  inline: inline,
                  selectedIndex: 1,
                  onSelected: (_) {},
                  tabs: const [
                    GlassTab(icon: Icon(CupertinoIcons.map), label: '行程'),
                    GlassTab(icon: Icon(CupertinoIcons.map), label: '地圖'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final inline in [false, true]) {
    for (final c in _cases) {
      testWidgets(
        'root tab 選中是淡柔褐底＋柔褐前景，文字對比 ≥4.5（${c.name}${inline ? '，上方 tab' : ''}）',
        (tester) async {
          await _pump(tester, c, inline: inline);
          final scheme = c.theme.colorScheme;
          final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
          final darkOnMedia = c.onMedia && !c.opaque;
          final indicator = bar.indicatorColor!;
          final selected = bar.selectedLabelColor!;

          final expectedIndicator = darkOnMedia
              ? Color.alphaBlend(
                  TpSystemColorsDark.tintBackground,
                  TpSystemColorsDark.secondary,
                )
              : Color.alphaBlend(scheme.primaryContainer, scheme.surface);
          expect(indicator, expectedIndicator);
          expect(indicator.a, 1, reason: '選取底不透明，深色玻璃上選中標籤才有 4.5:1');
          expect(
            selected,
            darkOnMedia ? TpSystemColorsDark.tint : scheme.primary,
          );
          expect(bar.selectedIconColor, selected);

          final glass = bar.settings!.glassColor;
          final backdrops = c.onMedia
              ? const [Colors.white, Colors.black]
              : [scheme.surface];
          for (final backdrop in backdrops) {
            final behind = Color.alphaBlend(glass, backdrop);
            final fill = Color.alphaBlend(indicator, behind);
            expect(
              _contrast(selected, fill),
              greaterThanOrEqualTo(4.5),
              reason: '選中標籤對淡柔褐底（背景 $backdrop）',
            );
          }
          final unselected = bar.unselectedLabelColor!;
          expect(
            (unselected.r, unselected.g, unselected.b),
            isNot((selected.r, selected.g, selected.b)),
            reason: '選中不只靠底色，前景也不同',
          );
        },
      );
    }
  }
}
