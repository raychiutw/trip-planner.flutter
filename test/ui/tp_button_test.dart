import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_button.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  ThemeData? theme,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

Material _surface(WidgetTester tester, String label) => tester.widget<Material>(
  find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
);

Rect _surfaceRect(WidgetTester tester, String label) => tester.getRect(
  find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
);

double _fontSize(WidgetTester tester, String label) => tester
    .widget<RichText>(
      find.descendant(of: find.text(label), matching: find.byType(RichText)),
    )
    .text
    .style!
    .fontSize!;

void main() {
  for (final (size, height, font) in [
    (TpButtonSize.capsule, 44.0, 17.0),
    (TpButtonSize.inline, 36.0, 15.0),
    (TpButtonSize.value, 36.0, 17.0),
    (TpButtonSize.wide, 50.0, 17.0),
  ]) {
    for (final role in TpButtonRole.values) {
      testWidgets('${size.name}／${role.name}：高 $height、字 $font、點擊區至少 44', (
        tester,
      ) async {
        var taps = 0;
        await _pump(
          tester,
          TpButton(
            label: '動作',
            size: size,
            role: role,
            onPressed: () => taps++,
          ),
        );
        final rect = _surfaceRect(tester, '動作');
        expect(rect.height, height);
        expect(_fontSize(tester, '動作'), font);
        expect(
          tester.getSize(find.byType(TpButton)).height,
          height < 44 ? 44 : height,
        );
        await tester.tapAt(rect.topCenter - const Offset(0, 3));
        expect(taps, height < 44 ? 1 : 0, reason: '看得到的外形外 3pt');
      });
    }
  }

  testWidgets('整寬按鈕：手機滿寬，iPad 最寬 360 並置中', (tester) async {
    const button = TpButton(
      label: '儲存',
      size: TpButtonSize.wide,
      onPressed: null,
    );
    await _pump(tester, button);
    expect(_surfaceRect(tester, '儲存').width, 390);
    await _pump(tester, button, size: const Size(1024, 768));
    final rect = _surfaceRect(tester, '儲存');
    expect(rect.width, 360);
    expect(rect.center.dx, 512);
  });

  for (final (name, theme, primary, neutral, red) in [
    ('淺色', AppTheme.light(), 0xFF8A6038, 0xFFE4DACD, 0xFFB3261E),
    ('深色', AppTheme.dark(), 0xFFD0A576, 0xFF42372D, 0xFFFF8A7A),
  ]) {
    testWidgets('$name：主要是柔褐實底，刪除只用紅字，停用在原位變灰', (tester) async {
      await _pump(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TpButton(label: '加入', onPressed: () {}),
            TpButton(
              label: '刪除',
              role: TpButtonRole.destructive,
              onPressed: () {},
            ),
            const TpButton(label: '停用', onPressed: null),
          ],
        ),
        theme: theme,
      );
      expect(_surface(tester, '加入').color, Color(primary));
      expect(_surface(tester, '刪除').color, Color(neutral));
      expect(_surface(tester, '刪除').textStyle!.color, Color(red));
      expect(_surface(tester, '停用').color, Color(neutral));
      expect(_surfaceRect(tester, '停用').size, _surfaceRect(tester, '加入').size);
    });
  }

  testWidgets('沒指定樣式的 Material 按鈕也落在同一組尺寸', (tester) async {
    await _pump(
      tester,
      Column(
        children: [
          FilledButton(onPressed: () {}, child: const Text('主要')),
          OutlinedButton(onPressed: () {}, child: const Text('次要')),
          TextButton(onPressed: () {}, child: const Text('列內')),
        ],
      ),
    );
    expect(_surfaceRect(tester, '主要').height, 44);
    expect(_surfaceRect(tester, '次要').height, 44);
    expect(_surfaceRect(tester, '列內').height, 36);
  });
}
