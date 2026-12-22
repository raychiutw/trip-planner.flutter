import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_root_scaffold.dart';
import 'package:tripline/ui/tp_settings_group.dart';

const _phone = MediaQueryData(
  size: Size(390, 844),
  padding: EdgeInsets.only(top: 47, bottom: 34),
);

Widget _app(Widget home, {bool reduceTransparency = false}) => MaterialApp(
  theme: AppTheme.light(),
  home: AppAccessibilityScope(
    reduceTransparency: reduceTransparency,
    child: MediaQuery(data: _phone, child: home),
  ),
);

List<Widget> _rows(int count) => [
  SliverList.builder(
    itemCount: count,
    itemBuilder: (context, index) =>
        SizedBox(height: 60, child: Text('第 ${index + 1} 列')),
  ),
];

final _inlineTitle = find.byKey(const ValueKey('tp-root-header-title'));
final _largeTitle = find.byKey(const ValueKey('tp-root-large-title'));
final _header = find.byKey(const ValueKey('tp-root-glass-header'));

Future<void> _scroll(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(CustomScrollView), Offset(0, -dy));
  await tester.pumpAndSettle();
}

void main() {
  group('主分頁大標題', () {
    testWidgets('大標題 34pt 在捲動內容頂端，標題列此時不顯示 inline 標題', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('收藏'),
              titleMode: TpRootTitleMode.large,
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_largeTitle, findsOneWidget);
      expect(
        find.descendant(of: _largeTitle, matching: find.text('收藏')),
        findsOneWidget,
      );
      final style = tester
          .widget<RichText>(
            find.descendant(of: _largeTitle, matching: find.byType(RichText)),
          )
          .text
          .style!;
      expect(style.fontSize, 34);
      expect(style.fontWeight, FontWeight.w700);
      expect(
        tester.getRect(_largeTitle).top,
        greaterThanOrEqualTo(tester.getRect(_header).bottom),
        reason: '大標題在內容層，不在標題列裡',
      );
      expect(
        find.descendant(of: _header, matching: find.text('收藏')),
        findsNothing,
      );
      expect(
        tester.getSemantics(_largeTitle),
        matchesSemantics(label: '收藏', isHeader: true),
      );
    });

    testWidgets('捲過大標題後標題列出現置中的 inline 標題，捲回來再收起', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('收藏'),
              titleMode: TpRootTitleMode.large,
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scroll(tester, 300);
      expect(
        find.descendant(of: _header, matching: find.text('收藏')),
        findsOneWidget,
      );
      expect(
        tester.getCenter(_inlineTitle).dx,
        closeTo(tester.getCenter(_header).dx, 1),
        reason: 'inline 標題置中',
      );

      await _scroll(tester, -300);
      expect(
        find.descendant(of: _header, matching: find.text('收藏')),
        findsNothing,
      );
    });

    testWidgets('內容太短捲不動時只有大標題，標題列不重複', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('Bot'),
              titleMode: TpRootTitleMode.large,
            ),
            body: TpRootScrollView(slivers: _rows(1)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_largeTitle, findsOneWidget);
      expect(
        find.descendant(of: _header, matching: find.text('Bot')),
        findsNothing,
      );
    });

    testWidgets('大標題下方可放副標（例如切換行程）', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('分帳'),
              titleMode: TpRootTitleMode.large,
              largeTitleSubtitle: Text('沖繩自駕五日遊', key: ValueKey('subtitle')),
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byKey(const ValueKey('subtitle'))).top,
        greaterThanOrEqualTo(tester.getRect(find.text('分帳')).bottom),
      );
    });

    testWidgets('錨點模式：hero 捲到標題列底下才出現 inline 標題', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('沖繩自駕五日遊'),
              titleMode: TpRootTitleMode.anchored,
            ),
            body: TpRootScrollView(
              slivers: [
                const SliverToBoxAdapter(
                  child: TpRootTitleAnchor(
                    child: SizedBox(height: 200, child: Text('hero')),
                  ),
                ),
                ..._rows(40),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_largeTitle, findsNothing, reason: 'hero 就是頁面標題，不另放大標題');
      expect(
        find.descendant(of: _header, matching: find.text('沖繩自駕五日遊')),
        findsNothing,
      );

      await _scroll(tester, 400);
      expect(
        find.descendant(of: _header, matching: find.text('沖繩自駕五日遊')),
        findsOneWidget,
      );
    });

    testWidgets('錨點模式內容太短、錨點捲不到標題列底下時，標題列直接顯示 inline 標題', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('東京週末'),
              titleMode: TpRootTitleMode.anchored,
            ),
            body: TpRootScrollView(
              slivers: [
                const SliverToBoxAdapter(
                  child: TpRootTitleAnchor(
                    child: SizedBox(height: 150, child: Text('hero')),
                  ),
                ),
                ..._rows(2),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _header, matching: find.text('東京週末')),
        findsOneWidget,
      );
    });

    testWidgets('錨點模式沒有錨點時，標題列直接顯示 inline 標題', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('沖繩自駕五日遊'),
              titleMode: TpRootTitleMode.anchored,
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _header, matching: find.text('沖繩自駕五日遊')),
        findsOneWidget,
      );
    });
  });

  group('標題列', () {
    testWidgets('返回 chevron 自成一組玻璃，標題不在玻璃上', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: TpRootHeaderConfig(
              leading: TpToolbarIconButton(
                key: const ValueKey('back'),
                icon: Icons.chevron_left,
                tooltip: '返回行程列表',
                onPressed: () {},
              ),
              title: const Text('沖繩自駕五日遊'),
            ),
            body: TpRootScrollView(slivers: _rows(10)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('back')),
          matching: find.byType(GlassButton),
        ),
        findsOneWidget,
        reason: '返回鍵有自己的玻璃',
      );
      expect(
        find.ancestor(of: _inlineTitle, matching: find.byType(GlassContainer)),
        findsNothing,
        reason: '標題直接放在透明 bar 上',
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('back'))).right,
        lessThan(tester.getRect(_inlineTitle).left),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('back'))).left,
        tester.getRect(_header).left,
        reason: '返回鍵靠左',
      );
      expect(
        tester.getCenter(_inlineTitle).dx,
        closeTo(tester.getCenter(_header).dx, 1),
        reason: '有返回鍵時標題仍置中',
      );
    });

    testWidgets('減少透明度時返回鍵玻璃改不透明底', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: TpRootHeaderConfig(
              leading: TpToolbarIconButton(
                key: const ValueKey('back'),
                icon: Icons.chevron_left,
                tooltip: '返回',
                onPressed: () {},
              ),
              title: const Text('行程'),
            ),
            body: TpRootScrollView(slivers: _rows(10)),
          ),
          reduceTransparency: true,
        ),
      );
      await tester.pumpAndSettle();

      final button = tester.widget<GlassButton>(
        find.descendant(
          of: find.byKey(const ValueKey('back')),
          matching: find.byType(GlassButton),
        ),
      );
      expect(button.settings!.glassColor.a, 1);
      expect(button.settings!.blur, 0);
    });

    testWidgets('標題列與帶狀遮蔽不塗柔褐', (tester) async {
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(
              title: Text('收藏'),
              titleMode: TpRootTitleMode.large,
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
          reduceTransparency: true,
        ),
      );
      await tester.pumpAndSettle();

      final accents = {
        TpSystemColorsLight.tint,
        TpSystemColorsLight.tintDeep,
        TpSystemColorsLight.tintSubtle,
        TpSystemColorsLight.tintBackground,
      };
      final fills = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byKey(const ValueKey('tp-root-header-band')),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((box) => box.color);
      expect(fills, isNotEmpty);
      expect(fills.where(accents.contains), isEmpty);
    });
  });

  group('inset grouped 列表', () {
    testWidgets('群組圓角 26、列高至少 60', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: TpSettingsGroup(
              children: [
                TpSettingsRow(
                  key: const ValueKey('row'),
                  title: '外觀',
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );

      final surface = tester.widget<Material>(
        find.descendant(
          of: find.byType(TpGroupedSurface),
          matching: find.byType(Material),
        ),
      );
      expect(surface.borderRadius, BorderRadius.circular(26));
      expect(
        tester.getSize(find.byKey(const ValueKey('row'))).height,
        greaterThanOrEqualTo(60),
      );
    });

    testWidgets('類型圖示用淡柔褐圓底、柔褐圖示，且不被讀出', (tester) async {
      await tester.pumpWidget(
        _app(
          const Scaffold(
            body: Center(
              child: TpListIconBadge(
                key: ValueKey('badge'),
                icon: Icons.restaurant,
              ),
            ),
          ),
        ),
      );

      final badge = find.byKey(const ValueKey('badge'));
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: badge, matching: find.byType(DecoratedBox)),
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.color, TpSystemColorsLight.tintSubtle);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.restaurant)).color ??
            IconTheme.of(tester.element(find.byIcon(Icons.restaurant))).color,
        AppTheme.light().colorScheme.primary,
      );
      expect(tester.getSize(badge).width, tester.getSize(badge).height);
      expect(
        find.descendant(of: badge, matching: find.byType(ExcludeSemantics)),
        findsWidgets,
      );
    });
  });
}
