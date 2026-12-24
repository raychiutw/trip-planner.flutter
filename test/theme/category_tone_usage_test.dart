import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/expense/expense_widgets.dart';
import 'package:tripline/features/favorites/poi_favorite_card.dart';
import 'package:tripline/features/trip_detail/widgets/timeline_entry_tile.dart';
import 'package:tripline/features/trip_detail/widgets/travel_pill.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/theme/app_theme.dart';

const _brown = (container: Color(0xFFEBDDCB), text: Color(0xFF6A4826));
const _caramel = (container: Color(0xFFF7E8D3), text: Color(0xFF7D5226));
const _cocoa = (container: Color(0xFFE8D8C7), text: Color(0xFF4F3119));

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: child),
    ),
  ),
);

Color? _containerUnder(WidgetTester tester, Finder of) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: of, matching: find.byType(DecoratedBox)),
    )
    .map((box) => (box.decoration as BoxDecoration).color)
    .first;

void main() {
  for (final (type, label, tone) in [
    ('attraction', '景點', _brown),
    ('hotel', '飯店', _caramel),
    ('restaurant', '餐廳', _cocoa),
  ]) {
    testWidgets('停留點「$label」用同一套分類色階並保留文字', (tester) async {
      await _pump(
        tester,
        TimelineEntryTile(
          entry: TimelineEntry.fromJson({
            'id': 1,
            'title': '停留點',
            'sortOrder': 0,
            'master': {'poiId': 9, 'name': '停留點', 'type': type},
          }),
          number: 1,
          isFirst: true,
        ),
      );
      final text = find.text(label);
      expect(tester.widget<Text>(text).style!.color, tone.text);
      expect(_containerUnder(tester, text), tone.container);
    });
  }

  testWidgets('交通膠囊是焦糖淡底，圖示與文字都在', (tester) async {
    await _pump(
      tester,
      const TravelPill(travel: Travel(type: 'walk', min: 12)),
    );
    final text = find.text('12 分鐘');
    expect(tester.widget<Text>(text).style!.color, _caramel.text);
    expect(_containerUnder(tester, text), _caramel.container);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.directions_walk)).color,
      _caramel.text,
    );
  });

  testWidgets('收藏的圖示方塊跟著地點分類', (tester) async {
    await _pump(
      tester,
      PoiFavoriteCard(
        favorite: const PoiFavorite(
          id: 1,
          userId: 'u',
          poiId: 2,
          favoritedAt: '2026-06-01T10:00:00Z',
          poiName: '壽司',
          poiType: 'restaurant',
        ),
        onRemove: () {},
      ),
    );
    final icon = find.byIcon(CupertinoIcons.location_solid);
    expect(tester.widget<Icon>(icon).color, _cocoa.text);
    expect(_containerUnder(tester, icon), _cocoa.container);
  });

  test('支出分類共用同一套色階', () {
    expect(
      {
        for (final c in ExpenseCategory.values)
          c.name: expenseCategoryTone(c).name,
      },
      {
        'food': 'cocoa',
        'transport': 'caramel',
        'lodging': 'caramel',
        'ticket': 'brown',
        'shopping': 'brown',
        'other': 'brown',
      },
    );
  });
}
