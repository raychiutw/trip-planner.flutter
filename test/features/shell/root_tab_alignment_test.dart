import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/root_tabs.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../helpers/root_tab_probe_router.dart';

// #305：以公開語意、實際文字與觸控結果驗證；不限制套件選取膠囊比例。

final _labels = [for (final tab in RootTab.values) tab.label];

GoRouter _shellRouter() => rootTabProbeRouter();

Future<void> _loadLabelFont(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final family in ['Roboto', 'CupertinoSystemText', '.SF Pro Text']) {
      final loader = FontLoader(family);
      for (final weight in ['Regular', 'Bold']) {
        final font = File(
          'test/fixtures/fonts/noto-sans-tc/NotoSansTC-$weight.ttf',
        );
        loader.addFont(
          Future.value(ByteData.sublistView(font.readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });
}

Future<void> _pumpShell(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  await _loadLabelFont(tester);
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = _shellRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _tabBar = find.byKey(const ValueKey('apple-root-tab-bar'));

void main() {
  testWidgets('選取標籤實際使用品牌tint前景', (tester) async {
    await _pumpShell(tester);
    final colors = tester
        .widgetList<Text>(
          find.descendant(of: _tabBar, matching: find.text('Bot')),
        )
        .map((text) => text.style?.color)
        .toSet();
    expect(colors, contains(AppTheme.light().colorScheme.primary));
  });

  testWidgets('320pt 與300%文字時標籤字級封頂1.35倍並保留44pt觸控區', (tester) async {
    await _pumpShell(tester, size: const Size(320, 568), textScale: 3);
    for (final label in _labels) {
      final tab = find.bySemanticsLabel(label);
      final target = tester.getRect(tab);
      expect(target.width, greaterThanOrEqualTo(44));
      expect(target.height, greaterThanOrEqualTo(44));
      final text = find
          .descendant(of: _tabBar, matching: find.text(label))
          .first;
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.textScaler.scale(10), closeTo(13.5, 0.001));
      final origin = paragraph.localToGlobal(Offset.zero);
      final right = paragraph.localToGlobal(Offset(paragraph.size.width, 0));
      expect(
        (right - origin).distance,
        closeTo(paragraph.size.width, 0.1),
        reason: '$label 封頂後不得再被縮放',
      );
      expect(paragraph.didExceedMaxLines, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('一般字級時標籤照系統字級放大', (tester) async {
    await _pumpShell(tester, textScale: 1.2);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: _tabBar, matching: find.text('分帳')).first,
    );
    expect(paragraph.textScaler.scale(10), closeTo(12, 0.001));
  });

  testWidgets('字級被封頂時長按 tab 顯示放大提示，放開後消失並切到該 tab', (tester) async {
    await _pumpShell(tester, size: const Size(320, 568), textScale: 3);
    final viewer = find.byKey(const ValueKey('root-tab-large-content-viewer'));
    expect(viewer, findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('分帳')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(viewer, findsOneWidget);
    expect(
      find.descendant(of: viewer, matching: find.text('分帳')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: viewer,
        matching: find.byIcon(
          CupertinoIcons.arrow_right_arrow_left_circle_fill,
        ),
      ),
      findsOneWidget,
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    expect(find.text('PROBE-EXPENSE'), findsOneWidget);
  });

  testWidgets('字級未被封頂時長按不顯示放大提示', (tester) async {
    await _pumpShell(tester, textScale: 1.2);
    final gesture = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('分帳')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(
      find.byKey(const ValueKey('root-tab-large-content-viewer')),
      findsNothing,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('regular root tab 可拖曳選取並顯示目的頁面', (tester) async {
    await _pumpShell(tester, size: const Size(900, 1200));
    final start = tester.getCenter(find.bySemanticsLabel('Bot'));
    final end = tester.getCenter(find.bySemanticsLabel('行程'));
    await tester.dragFrom(start, end - start);
    await tester.pumpAndSettle();
    expect(find.text('PROBE-TRIPS'), findsOneWidget);
  });

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(900, 1200),
  ]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('五個tab在$size、文字$scale完整可讀且可操作', (tester) async {
        final semantics = tester.ensureSemantics();
        await _pumpShell(tester, size: size, textScale: scale);
        for (var selected = 0; selected < _labels.length; selected++) {
          final label = _labels[selected];
          final target = find.bySemanticsLabel(label);
          await tester.tapAt(tester.getCenter(target));
          await tester.pumpAndSettle();
          expect(
            find.text(rootTabProbeMarker(RootTab.values[selected])),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(target)
                .getSemanticsData()
                .flagsCollection
                .isSelected,
            Tristate.isTrue,
          );
          double previousRight = 0;
          for (final name in _labels) {
            final rect = tester.getRect(find.bySemanticsLabel(name));
            expect(rect.width, greaterThanOrEqualTo(44));
            expect(rect.height, greaterThanOrEqualTo(44));
            expect(rect.left, greaterThanOrEqualTo(previousRight));
            previousRight = rect.right;
            final text = find
                .descendant(of: _tabBar, matching: find.text(name))
                .first;
            final paragraph = tester.renderObject<RenderParagraph>(text);
            final topLeft = paragraph.localToGlobal(Offset.zero);
            final bottomRight = paragraph.localToGlobal(
              paragraph.size.bottomRight(Offset.zero),
            );
            expect(rect.contains(topLeft), isTrue, reason: '$name 標籤左上角在可操作區內');
            expect(
              rect.contains(bottomRight),
              isTrue,
              reason: '$name 標籤右下角在可操作區內',
            );
            expect(paragraph.didExceedMaxLines, isFalse);
          }
        }
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  }

  testWidgets('root tab 的字符除了 Bot 機器人之外都來自 CupertinoIcons', (tester) async {
    // `SFIcons` 的 glyph 墨跡沒有置中在字框裡：在 60pt 下模擬器實測
    // `sf_suitcase_fill` 偏右 **+9.7pt**、`sf_suitcase` 偏右 +8.8pt，而三個
    // `CupertinoIcons`（chat_bubble_fill／map_fill／heart_fill）都在 ±0.3pt
    // 內。換算到 tab bar 的 24pt 字符約偏 4.8pt，與 chrome 截圖量到的 5pt 吻合。
    //
    // 這不是版面問題（#170 修的是欄位對齊），是字型本身。混用兩個字型家族
    // 就會有一個字符對不齊，所以整排統一。
    await _pumpShell(tester);

    final icons = tester
        .widgetList<Icon>(
          find.descendant(of: _tabBar, matching: find.byType(Icon)),
        )
        .map((icon) => icon.icon)
        .whereType<IconData>()
        .toList();

    expect(icons, isNotEmpty);
    for (final icon in icons) {
      if (icon == Icons.smart_toy || icon == Icons.smart_toy_outlined) {
        continue;
      }
      expect(
        icon.fontFamily,
        'CupertinoIcons',
        reason: 'root tab 混用字型家族會讓其中一個字符對不齊：$icon',
      );
    }
  });
}
