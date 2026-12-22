import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_action_item.dart';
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
final _header = find.byKey(const ValueKey('tp-root-glass-header'));

Future<void> _scroll(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(CustomScrollView), Offset(0, -dy));
  await tester.pumpAndSettle();
}

void main() {
  group('頁面標題', () {
    testWidgets('只給頁面名稱時畫面上沒有標題，捲動後也不出現，讀屏仍讀得到', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: const TpRootHeaderConfig(pageName: '收藏'),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      void expectOnlySemanticTitle() {
        expect(find.text('收藏'), findsNothing);
        expect(_inlineTitle, findsNothing);
        expect(
          tester.getSemantics(find.bySemanticsLabel('收藏')),
          matchesSemantics(label: '收藏', isHeader: true),
        );
      }

      expectOnlySemanticTitle();
      expect(
        tester.getRect(find.text('第 1 列')).top,
        closeTo(tester.getRect(_header).bottom + TpSpacing.s3, 1),
        reason: '內容往上補滿，不留標題的空白',
      );

      await _scroll(tester, 300);
      expectOnlySemanticTitle();
      semantics.dispose();
    });

    testWidgets('膠囊標題靠左、包玻璃、捲動後仍在，長名稱截斷不壓到右側按鈕', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          TpRootScaffold(
            header: TpRootHeaderConfig(
              pageName: '分帳',
              titleMode: TpRootTitleMode.capsule,
              title: const Text('2027圓夢之旅～滑雪藏王樹冰與銀山溫泉八日'),
              actions: [
                TpToolbarActionGroup(
                  children: [
                    TpToolbarIconButton(
                      icon: Icons.add,
                      tooltip: '新增',
                      onPressed: () {},
                    ),
                    TpMoreMenuButton<int>(
                      items: const [TpActionItem(value: 1, label: '結算')],
                      onSelected: (_) {},
                    ),
                  ],
                ),
              ],
            ),
            body: TpRootScrollView(slivers: _rows(40)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scroll(tester, 300);

      final capsule = find.ancestor(
        of: _inlineTitle,
        matching: find.byType(GlassContainer),
      );
      expect(capsule, findsOneWidget);
      final rect = tester.getRect(capsule);
      expect(rect.left, tester.getRect(_header).left);
      expect(rect.height, 44);
      expect(
        rect.right,
        lessThanOrEqualTo(
          tester.getRect(find.byType(TpToolbarActionGroup)).left - TpSpacing.s2,
        ),
      );
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: _inlineTitle,
                matching: find.byType(RichText),
              ),
            )
            .didExceedMaxLines,
        isTrue,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('分帳')),
        matchesSemantics(label: '分帳', isHeader: true),
      );
      semantics.dispose();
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

    testWidgets('錨點模式內容太短、錨點捲不到標題列底下時，標題列仍不顯示 inline 標題', (tester) async {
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
        findsNothing,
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
            header: const TpRootHeaderConfig(pageName: '收藏'),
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
  });
}
