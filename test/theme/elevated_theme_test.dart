import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/theme/app_theme.dart';

void main() {
  for (final (name, size) in [
    ('compact', const Size(393, 852)),
    ('regular', const Size(1024, 1200)),
  ]) {
    testWidgets('深色 sheet（$name）裡的 Card 底色比 sheet 高一階', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppContentSheet<void>(
                context,
                title: '測試',
                builder: (_) => const Card(child: Text('卡片')),
              ),
              child: const Text('開啟'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('開啟'));
      await tester.pumpAndSettle();

      final material = tester.widget<Material>(
        find
            .descendant(of: find.byType(Card), matching: find.byType(Material))
            .first,
      );
      final sheet = Theme.of(tester.element(find.text('卡片'))).colorScheme;
      expect(material.color, sheet.surfaceContainerLow);
      expect(material.color, isNot(sheet.surface));
    });
  }
}
