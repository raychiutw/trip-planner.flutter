import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_compact_date_field.dart';

void main() {
  const buttonKey = ValueKey('date-button');
  const locale = Locale('zh', 'TW');

  Future<List<DateTime>> openField(
    WidgetTester tester, {
    required DateTime value,
    required DateTime firstDate,
    required DateTime lastDate,
  }) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            children: [
              TpCompactDateField(
                label: '到期日',
                buttonKey: buttonKey,
                value: value,
                firstDate: firstDate,
                lastDate: lastDate,
                onChanged: picked.add,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(buttonKey));
    await tester.pumpAndSettle();
    return picked;
  }

  Finder day(String text) => find.descendant(
    of: find.byType(CalendarDatePicker),
    matching: find.text(text),
  );

  testWidgets('月曆沿用 locale，範圍外的日期選不到', (tester) async {
    final picked = await openField(
      tester,
      value: DateTime(2026, 4, 24),
      firstDate: DateTime(2026, 4, 23),
      lastDate: DateTime(2026, 4, 25),
    );

    expect(
      Localizations.localeOf(tester.element(find.byType(CalendarDatePicker))),
      locale,
    );
    await tester.tap(day('26'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
    await tester.tap(day('25'));
    await tester.pumpAndSettle();
    expect(picked, [DateTime(2026, 4, 25)]);
  });

  for (final (month, lastDay) in [(11, 30), (8, 31)]) {
    testWidgets('2026/$month 的最後一週完整落在月曆內', (tester) async {
      await openField(
        tester,
        value: DateTime(2026, month, 15),
        firstDate: DateTime(2026, 1, 1),
        lastDate: DateTime(2026, 12, 31),
      );

      final calendar = find.byType(CalendarDatePicker);
      final box = tester.renderObject<RenderBox>(calendar);
      expect(
        box.size.height,
        greaterThanOrEqualTo(box.getMaxIntrinsicHeight(box.size.width)),
      );
      expect(
        tester.getRect(day('$lastDay')).bottom,
        lessThanOrEqualTo(tester.getRect(calendar).bottom),
      );
    });
  }
}
