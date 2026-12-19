import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trips/widgets/trip_country_section.dart';
import 'package:tripline/theme/app_theme.dart';

void main() {
  Widget host({List<String> selected = const []}) => MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: TripCountrySection(
          selected: selected,
          suggested: const [],
          hasDestinations: true,
          onAdd: (_) {},
          onRemove: (_) {},
        ),
      ),
    ),
  );

  Finder chip(String code) => find.byKey(ValueKey('trip-country-chip-$code'));

  testWidgets('抓不到國家時只先列出幾個常去國家，按「更多國家」才全部展開', (tester) async {
    await tester.pumpWidget(host());

    expect(chip('JP'), findsOneWidget);
    expect(chip('MN'), findsNothing);

    await tester.tap(find.text('更多國家'));
    await tester.pump();

    expect(chip('MN'), findsOneWidget);
    expect(find.text('更多國家'), findsNothing);
  });
}
