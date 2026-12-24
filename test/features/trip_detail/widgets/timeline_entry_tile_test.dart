import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/features/trip_detail/widgets/timeline_entry_tile.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_tag.dart';
import 'package:tripline/ui/tp_action_item.dart';
import 'package:tripline/ui/tp_app_bar.dart';

Future<void> pumpTile(
  WidgetTester tester,
  TimelineEntry entry, {
  int number = 1,
  bool isFirst = false,
  bool expanded = false,
  VoidCallback? onTap,
  Widget? expandedChild,
  Widget? mapLinks,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: textScaler),
        child: Scaffold(
          body: TimelineEntryTile(
            entry: entry,
            number: number,
            isFirst: isFirst,
            expanded: expanded,
            onTap: onTap,
            expandedChild: expandedChild,
            mapLinks: mapLinks,
          ),
        ),
      ),
    ),
  );
}

/// 依時間軸畫面的接法組裝停留點卡片：`⋯` 與長按共用同一顆 [TpMoreMenuController]，
/// 點卡片則切換展開區塊。
class _MenuTileHost extends StatefulWidget {
  const _MenuTileHost({this.longPressEnabled = true});

  /// 排序編輯模式下畫面不會給長按入口，以 false 模擬。
  final bool longPressEnabled;

  @override
  State<_MenuTileHost> createState() => _MenuTileHostState();
}

class _MenuTileHostState extends State<_MenuTileHost> {
  final TpMoreMenuController _menuController = TpMoreMenuController();
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return TimelineEntryTile(
      entry: const TimelineEntry(
        id: 60,
        sortOrder: 0,
        version: 1,
        title: '首里城',
        // 有備選景點才有展開入口（#191）。
        alternates: [EntryPoiInfo(poiId: 600, name: '備選景點')],
      ),
      number: 1,
      expanded: _expanded,
      onTap: () => setState(() => _expanded = !_expanded),
      onLongPress: widget.longPressEnabled ? _menuController.openContext : null,
      expandedChild: _expanded ? const Text('展開區塊') : null,
      trailing: TpMoreMenuButton<int>(
        key: const ValueKey('entry-more-60'),
        controller: _menuController,
        tooltip: '停留點操作',
        items: const [
          TpActionItem(value: 0, label: '編輯停留點', icon: CupertinoIcons.pencil),
          TpActionItem(value: 2, label: '換景點', icon: CupertinoIcons.map),
          TpActionItem(value: 1, label: '刪除停留點', icon: CupertinoIcons.delete),
        ],
        contextItems: const [
          TpActionItem(value: 0, label: '編輯停留點', icon: CupertinoIcons.pencil),
          TpActionItem(value: 1, label: '刪除停留點', icon: CupertinoIcons.delete),
        ],
        onSelected: (_) {},
      ),
    );
  }
}

Future<void> pumpMenuTile(
  WidgetTester tester, {
  bool longPressEnabled = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: _MenuTileHost(longPressEnabled: longPressEnabled)),
    ),
  );
}

Future<void> dismissMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

BoxDecoration dotDecoration(WidgetTester tester, int entryId) {
  final container = tester.widget<Container>(
    find.byKey(ValueKey('entry-dot-$entryId')),
  );
  return container.decoration! as BoxDecoration;
}

void expectBrandNode(WidgetTester tester, int entryId) {
  final colors = AppTheme.light().colorScheme;
  final decoration = dotDecoration(tester, entryId);
  expect(decoration.color, colors.surface);
  expect(decoration.border!.top.color, TpSystemColorsLight.tint);
  expect(decoration.border!.top.width, 2);
}

/// 七個欄位(行程描述、地點描述、行程備註、地點備註、價格、營業時間、訂位)全滿的停留點。
const _sevenFieldEntry = TimelineEntry(
  id: 60,
  sortOrder: 0,
  version: 1,
  startTime: '09:30',
  endTime: '11:00',
  title: '美麗海水族館',
  description: '黑潮之海旁集合',
  note: '行程備註：帶泳具',
  master: EntryPoiInfo(
    poiId: 601,
    name: '沖縄美ら海水族館',
    type: 'attraction',
    category: '景點',
    description: '世界最大級水槽',
    note: '3-37 Toyosaki, Tomigusuku, Okinawa 901-0225日本',
    price: '成人 2180 日圓',
    hours: '08:30–18:30',
    reservation: '線上預約可享折扣',
  ),
);

const _sevenFieldTexts = [
  '黑潮之海旁集合',
  '備註：行程備註：帶泳具',
  '世界最大級水槽',
  '3-37 Toyosaki, Tomigusuku, Okinawa 901-0225日本',
  '成人 2180 日圓',
  '08:30–18:30',
  '線上預約可享折扣',
];

void main() {
  group('TimelineEntryTile 收合與展開', () {
    testWidgets('收合時只有標題、時間、分類，細節與地圖按鈕都不出現', (tester) async {
      await pumpTile(
        tester,
        _sevenFieldEntry,
        onTap: () {},
        mapLinks: TextButton(
          key: const ValueKey('test-map-link'),
          onPressed: () {},
          child: const Text('Google 地圖'),
        ),
      );

      expect(find.byKey(const ValueKey('entry-details-60')), findsNothing);
      for (final text in _sevenFieldTexts) {
        expect(
          find.textContaining(text, findRichText: true),
          findsNothing,
          reason: '收合狀態不得畫出「$text」',
        );
      }

      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('09:30 - 11:00'), findsOneWidget);
      expect(find.text('景點'), findsOneWidget);
      expect(find.byKey(const ValueKey('test-map-link')), findsNothing);
    });

    testWidgets('長備註不再撐高收合的卡片 —— 與沒有備註時同高', (tester) async {
      await pumpTile(tester, _sevenFieldEntry, onTap: () {});
      final withDetails = tester.getSize(
        find.byKey(const ValueKey('entry-card-60')),
      );

      await pumpTile(
        tester,
        const TimelineEntry(
          id: 60,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '美麗海水族館',
          master: EntryPoiInfo(
            poiId: 601,
            name: '沖縄美ら海水族館',
            type: 'attraction',
            category: '景點',
          ),
        ),
        onTap: () {},
      );
      final withoutDetails = tester.getSize(
        find.byKey(const ValueKey('entry-card-60')),
      );

      expect(withDetails.height, withoutDetails.height);
    });

    testWidgets('展開後七個欄位與地圖按鈕可見，且與備選景點都在同一張卡片裡', (tester) async {
      await pumpTile(
        tester,
        _sevenFieldEntry,
        expanded: true,
        onTap: () {},
        mapLinks: TextButton(
          key: const ValueKey('test-map-link'),
          onPressed: () {},
          child: const Text('Google 地圖'),
        ),
        expandedChild: Container(
          key: const ValueKey('test-alternates'),
          height: 40,
          color: const Color(0xFF00FF00),
        ),
      );

      for (final text in _sevenFieldTexts) {
        expect(
          find.textContaining(text, findRichText: true),
          findsOneWidget,
          reason: '展開後必須看得到「$text」',
        );
      }

      final card = tester.getRect(find.byKey(const ValueKey('entry-card-60')));
      final details = tester.getRect(
        find.byKey(const ValueKey('entry-details-60')),
      );
      final alternates = tester.getRect(
        find.byKey(const ValueKey('test-alternates')),
      );
      final map = tester.getRect(find.byKey(const ValueKey('test-map-link')));
      for (final rect in [details, map, alternates]) {
        expect(
          card.contains(rect.topLeft) && card.contains(rect.bottomRight),
          isTrue,
          reason: '展開的內容留在同一張卡片裡',
        );
      }
      expect(alternates.top, greaterThanOrEqualTo(details.bottom));
      expect(alternates.top, greaterThanOrEqualTo(map.bottom));
    });

    testWidgets('七個欄位與備選景點皆空 → 沒有可點但展不開的空殼', (tester) async {
      var taps = 0;
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 61,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          title: '沒有任何細節的停留點',
        ),
        onTap: () => taps++,
      );

      final semantics = tester.ensureSemantics();
      await tester.tap(find.text('沒有任何細節的停留點'));
      await tester.pumpAndSettle();
      expect(taps, 0, reason: '沒東西可展開就不該吃點擊');

      final node = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-61')),
      );
      expect(node.getSemanticsData().flagsCollection.isButton, isFalse);
      expect(node.getSemanticsData().hint, isEmpty);
      expect(
        node.getSemanticsData().flagsCollection.isExpanded,
        Tristate.none,
        reason: '不該對讀螢幕宣告可展開',
      );
      semantics.dispose();
    });

    testWidgets('只有備選景點、七個欄位全空時仍可展開', (tester) async {
      var taps = 0;
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 62,
          sortOrder: 0,
          version: 1,
          title: '只有備選的停留點',
          alternates: [EntryPoiInfo(poiId: 620, name: '備選景點')],
        ),
        onTap: () => taps++,
      );

      await tester.tap(find.text('只有備選的停留點'));
      expect(taps, 1);
    });

    testWidgets('無障礙提示描述整個展開區，不再只提備選景點', (tester) async {
      final semantics = tester.ensureSemantics();

      await pumpTile(tester, _sevenFieldEntry, onTap: () {});
      var node = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-60')),
      );
      expect(node.getSemanticsData().hint, '點兩下展開停留點細節');

      await pumpTile(tester, _sevenFieldEntry, expanded: true, onTap: () {});
      node = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-60')),
      );
      expect(node.getSemanticsData().hint, '點兩下收合停留點細節');
      semantics.dispose();
    });

    testWidgets('放大字級時收合的卡片仍排得下標題與時間', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpTile(
        tester,
        _sevenFieldEntry,
        onTap: () {},
        textScaler: const TextScaler.linear(2),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('09:30 - 11:00'), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-details-60')), findsNothing);
    });
  });

  group('TimelineEntryTile', () {
    testWidgets('顯示時間、標題、master meta（名稱/分類/評分)', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 1,
          sortOrder: 0,
          version: 0,
          startTime: '09:30',
          title: '美麗海水族館',
          description: '世界最大級水槽',
          master: EntryPoiInfo(
            poiId: 100,
            name: '沖縄美ら海水族館',
            type: 'attraction',
            category: '景點',
            rating: 4.6,
          ),
        ),
      );
      expect(find.text('09:30'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('景點'), findsOneWidget);
      expect(find.text('4.6'), findsOneWidget);
      expect(find.text('世界最大級水槽'), findsNothing, reason: '描述已收進展開區');
    });

    testWidgets('展開後完整顯示多行備註，不截斷或改成刪節號', (tester) async {
      const note = '第一行：集合地點\n第二行：取票方式\n第三行：預約代碼\n第四行：飲食需求\n第五行：其他提醒';
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 48,
          sortOrder: 0,
          version: 1,
          title: '首里城',
          description: note,
        ),
        expanded: true,
        onTap: () {},
      );

      final details = tester.widget<RichText>(
        find.descendant(
          of: find.byKey(const ValueKey('entry-details-48')),
          matching: find.byType(RichText),
        ),
      );
      expect(details.text.toPlainText(), contains(note));
      expect(details.maxLines, isNull);
      expect(details.overflow, isNot(TextOverflow.ellipsis));
    });

    testWidgets('地點 POI note 以備註標示呈現，不與行程 description 混淆', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 49,
          sortOrder: 0,
          version: 1,
          title: '首里城',
          description: '使用者行程備註',
          note: '地點資料備註',
        ),
        expanded: true,
        onTap: () {},
      );

      final details = tester.widget<RichText>(
        find.descendant(
          of: find.byKey(const ValueKey('entry-details-49')),
          matching: find.byType(RichText),
        ),
      );
      expect(details.text.toPlainText(), startsWith('使用者行程備註\n'));
      expect(details.text.toPlainText(), contains('備註：地點資料備註'));
    });

    testWidgets('英文 master.category 顯示細類中文 label，不外露 primaryType', (
      tester,
    ) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 8,
          sortOrder: 0,
          version: 0,
          title: '暖暮拉麵',
          master: EntryPoiInfo(
            poiId: 101,
            type: 'restaurant',
            category: 'ramen_restaurant',
          ),
        ),
      );

      expect(find.text('拉麵店'), findsOneWidget);
      expect(find.text('ramen_restaurant'), findsNothing);
    });

    testWidgets('純中文 master.category 顯示原樣', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 9,
          sortOrder: 0,
          version: 0,
          title: '岸本食堂',
          master: EntryPoiInfo(poiId: 102, type: 'restaurant', category: '沖繩麵'),
        ),
      );

      expect(find.text('沖繩麵'), findsOneWidget);
      expect(find.text('景點'), findsNothing);
    });

    testWidgets('所有 POI 類型共用柔褐空心節點', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 2,
          sortOrder: 0,
          version: 0,
          title: '暖暮拉麵',
          master: EntryPoiInfo(poiId: 1, type: 'restaurant'),
        ),
      );
      expectBrandNode(tester, 2);
    });

    testWidgets('POI 類型不改變卡片底色，也不加邊框', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 20,
          sortOrder: 0,
          version: 0,
          title: '暖暮拉麵',
          master: EntryPoiInfo(poiId: 1, type: 'restaurant'),
        ),
      );

      final decoration =
          tester
                  .widget<Container>(
                    find.byKey(const ValueKey('entry-card-20')),
                  )
                  .decoration!
              as BoxDecoration;
      final colors = AppTheme.light().colorScheme;
      expect(decoration.color, colors.surfaceContainerLow);
      expect(decoration.border!.top.color.a, 0);
    });

    testWidgets('master 為 null → accentDeep;startTime 缺則用 time', (
      tester,
    ) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 3,
          sortOrder: 0,
          version: 0,
          time: '14:00',
          title: '自由活動',
        ),
      );
      expectBrandNode(tester, 3);
      expect(find.text('14:00'), findsOneWidget);
    });

    testWidgets('rail badge 顯示停留點編號', (tester) async {
      await pumpTile(
        tester,
        number: 3,
        const TimelineEntry(id: 7, sortOrder: 0, version: 0, title: '首里城'),
      );
      final badge = find.byKey(const ValueKey('entry-dot-7'));
      expect(badge, findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('3')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.text('3')).style?.color,
        TpSystemColorsLight.tintDeep,
      );
    });

    testWidgets('時間軸節點與連接線是柔褐裝飾，螢幕閱讀器略過', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpTile(
        tester,
        number: 3,
        const TimelineEntry(id: 8, sortOrder: 0, version: 0, title: '首里城'),
      );
      final colors = AppTheme.light().colorScheme;
      for (final key in ['entry-rail-line-8', 'entry-rail-gap-8']) {
        final line = tester.widget<Container>(find.byKey(ValueKey(key)));
        expect(line.color, colors.primaryContainer, reason: key);
        expect(tester.getSize(find.byKey(ValueKey(key))).width, 2, reason: key);
      }
      expect(
        find.descendant(
          of: find.byType(ExcludeSemantics),
          matching: find.byKey(const ValueKey('entry-dot-8')),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('3'), findsNothing);
      semantics.dispose();
    });

    testWidgets('類型標籤用分類色階，其他內文維持中性', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 9,
          sortOrder: 0,
          version: 0,
          startTime: '12:00',
          endTime: '12:45',
          title: '一蘭拉麵',
          master: EntryPoiInfo(
            poiId: 501,
            type: 'restaurant',
            category: 'ramen_restaurant',
          ),
        ),
      );
      final colors = AppTheme.light().colorScheme;
      expect(
        tester
            .widget<TpTag>(find.byKey(const ValueKey('entry-category-9')))
            .tone,
        TpTone.cocoa,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('entry-duration-9')))
            .style
            ?.color,
        colors.onSurfaceVariant,
      );
      expect(
        tester.widget<Text>(find.text('一蘭拉麵')).style?.color,
        isNot(TpSystemColorsLight.tintDeep),
      );
    });

    testWidgets('start + end 皆有 → 顯示時長', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 4,
          sortOrder: 0,
          version: 0,
          startTime: '09:00',
          endTime: '11:00',
          title: '美麗海水族館',
        ),
      );
      expect(find.text('2 hr'), findsOneWidget);
    });

    testWidgets('缺 endTime → 不顯示時長', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 5,
          sortOrder: 0,
          version: 0,
          startTime: '09:00',
          title: '美麗海水族館',
        ),
      );
      expect(find.textContaining('hr'), findsNothing);
    });

    testWidgets('有 onTap：點內容卡觸發 callback', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TimelineEntryTile(
              entry: const TimelineEntry(
                id: 11,
                sortOrder: 0,
                version: 1,
                title: '首里城',
                description: '正殿復原工程中',
              ),
              number: 1,
              onTap: () => tapped++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('首里城'));
      expect(tapped, 1);
    });

    testWidgets('地圖控制不會誤觸卡片展開，不能編輯時點時間等同點卡片', (tester) async {
      var cardTaps = 0;
      var mapTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TimelineEntryTile(
              entry: const TimelineEntry(
                id: 13,
                sortOrder: 0,
                version: 1,
                startTime: '09:30',
                title: '互動測試',
                description: '有細節，所以卡片可展開',
              ),
              number: 1,
              expanded: true,
              onTap: () => cardTaps++,
              mapLinks: TextButton(
                key: const ValueKey('test-map-link'),
                onPressed: () => mapTaps++,
                child: const Text('Google 地圖'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('test-map-link')));
      expect(mapTaps, 1);
      expect(cardTaps, 0, reason: '地圖控制有自己的動作，不該再冒泡到卡片');

      // 時間沒有自己的動作，點它等同點卡片 —— 卡片中央不留死區。
      await tester.tap(find.byKey(const ValueKey('entry-time-13')));
      expect(cardTaps, 1);
      expect(mapTaps, 1);
    });

    testWidgets('內容卡以單一語意朗讀名稱、時間、類型與動作', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TimelineEntryTile(
              entry: const TimelineEntry(
                id: 12,
                sortOrder: 0,
                version: 1,
                startTime: '09:30',
                title: '首里城',
                description: '正殿復原工程中',
                master: EntryPoiInfo(poiId: 2, type: 'attraction'),
              ),
              number: 1,
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('首里城，09:30，景點'), findsOneWidget);
      final node = tester.getSemantics(find.bySemanticsLabel('首里城，09:30，景點'));
      expect(node.getSemanticsData().hint, '點兩下展開停留點細節');
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(
        node.getSemanticsData().flagsCollection.isExpanded,
        Tristate.isFalse,
      );
      semantics.dispose();
    });

    testWidgets('shows start and end time and announces the complete range', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 40,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '清水寺',
        ),
      );

      expect(find.text('09:30 - 11:00'), findsOneWidget);
      expect(find.text('09:30'), findsNothing);
      final semanticsNode = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-40')),
      );
      expect(semanticsNode.getSemanticsData().label, contains('09:30 - 11:00'));
      semantics.dispose();
    });

    testWidgets('iOS Large keeps the complete range on one visible line', (
      tester,
    ) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 43,
          sortOrder: 0,
          version: 1,
          startTime: '20:50',
          endTime: '21:50',
          title: '那覇空港',
        ),
        textScaler: const TextScaler.linear(1.25),
      );

      expect(find.text('20:50 - 21:50'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('那覇空港')).style?.fontSize,
        17,
      ); // 條目標題 = HIG body
      expect(kTimelineRailWidth, 32);
      expect(
        find.byKey(const ValueKey('timeline-entry-d1-43')),
        findsOneWidget,
      );
      expect(
        tester.getCenter(find.byKey(const ValueKey('entry-dot-43'))).dy,
        closeTo(tester.getCenter(find.text('那覇空港')).dy, 1),
        reason: '停留點編號對齊名稱那一列，展開後不會跑到卡片中間',
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('entry-dot-43'))),
        const Size(27.5, 27.5),
        reason: '序號圓點隨 Dynamic Type 等比放大,數字才不會溢出圓外',
      );
    });

    testWidgets('AX 字級標題完整換行、序號圓點與 rail 隨字級放大', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpTile(
        tester,
        const TimelineEntry(
          id: 45,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '很長但仍需要完整閱讀的景點名稱一二三四五六七八九十',
        ),
        number: 12,
        textScaler: const TextScaler.linear(3),
      );

      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(find.text('很長但仍需要完整閱讀的景點名稱一二三四五六七八九十'));
      expect(title.maxLines, isNull);
      expect(title.overflow, isNot(TextOverflow.ellipsis));
      final dot = tester.getSize(find.byKey(const ValueKey('entry-dot-45')));
      expect(dot, const Size(66, 66));
      expect(
        tester.getSize(find.text('12')).height,
        lessThanOrEqualTo(dot.height),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('entry-rail-line-45'))).width,
        2,
      );
    });

    testWidgets('時間、分類、停留時長與評分同一行，沒有資料的不佔位', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 44,
          sortOrder: 0,
          version: 1,
          startTime: '12:00',
          endTime: '12:45',
          title: '首里城',
          master: EntryPoiInfo(
            poiId: 502,
            type: 'attraction',
            category: 'tourist_attraction',
            rating: 4.7,
          ),
        ),
      );

      final time = tester.getRect(find.byKey(const ValueKey('entry-time-44')));
      final duration = tester.getRect(
        find.byKey(const ValueKey('entry-duration-44')),
      );
      final category = tester.getRect(
        find.byKey(const ValueKey('entry-category-44')),
      );
      final rating = tester.getRect(
        find.byKey(const ValueKey('entry-rating-44')),
      );
      for (final rect in [duration, category, rating]) {
        expect((time.center.dy - rect.center.dy).abs(), lessThan(5));
      }
      expect(category.left, greaterThan(time.right));
      expect(find.text('45 min'), findsOneWidget);

      await pumpTile(
        tester,
        const TimelineEntry(
          id: 44,
          sortOrder: 0,
          version: 1,
          title: '首里城',
          master: EntryPoiInfo(poiId: 502, category: 'tourist_attraction'),
        ),
      );
      expect(find.byKey(const ValueKey('entry-duration-44')), findsNothing);
      expect(find.byKey(const ValueKey('entry-rating-44')), findsNothing);
      expect(find.text('·'), findsNothing);
    });

    testWidgets('legacy time fallback also drives the displayed duration', (
      tester,
    ) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 47,
          sortOrder: 0,
          version: 1,
          time: '12:00',
          endTime: '12:45',
          title: '舊資料停留點',
        ),
      );

      expect(find.text('12:00 - 12:45'), findsOneWidget);
      expect(find.text('45 min'), findsOneWidget);
    });

    testWidgets(
      'first stop rail starts at the marker for a dynamic-height card',
      (tester) async {
        await pumpTile(
          tester,
          const TimelineEntry(
            id: 46,
            sortOrder: 0,
            version: 1,
            title: '第一個會因為標題折成兩行而長高的停留點，標題本身就夠長了',
          ),
          isFirst: true,
        );

        final dot = tester.getRect(find.byKey(const ValueKey('entry-dot-46')));
        final rail = tester.getRect(
          find.byKey(const ValueKey('entry-rail-line-46')),
        );
        expect(rail.top, closeTo(dot.center.dy, 0.1));
        expect(rail.bottom, greaterThan(dot.bottom));
      },
    );

    testWidgets(
      'last stop rail continues below its marker and across spacing',
      (tester) async {
        await pumpTile(
          tester,
          const TimelineEntry(id: 45, sortOrder: 0, version: 1, title: '那覇空港'),
          number: 3,
        );

        final dot = tester.getRect(find.byKey(const ValueKey('entry-dot-45')));
        final rail = tester.getRect(
          find.byKey(const ValueKey('entry-rail-line-45')),
        );
        final gap = tester.getRect(
          find.byKey(const ValueKey('entry-rail-gap-45')),
        );
        expect(rail.bottom, greaterThan(dot.bottom));
        expect(gap.height, TpSpacing.s3);
        expect(gap.top, closeTo(rail.bottom, 0.1));
      },
    );

    testWidgets('Google primary type is the first secondary row', (
      tester,
    ) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 41,
          sortOrder: 0,
          version: 1,
          title: '一蘭拉麵',
          master: EntryPoiInfo(
            poiId: 501,
            type: 'restaurant',
            category: 'ramen_restaurant',
          ),
        ),
      );

      expect(find.byKey(const ValueKey('entry-category-41')), findsOneWidget);
      expect(find.text('拉麵店'), findsOneWidget);
      expect(find.text('ramen_restaurant'), findsNothing);
    });

    testWidgets('accessibility text uses stacked layout without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpTile(
        tester,
        const TimelineEntry(
          id: 42,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '很長但仍需要完整閱讀的景點名稱',
          master: EntryPoiInfo(poiId: 502, category: 'tourist_attraction'),
        ),
        textScaler: const TextScaler.linear(2),
      );

      expect(
        find.byKey(const ValueKey('timeline-entry-d1-42')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('很長但仍需要完整閱讀的景點名稱'), findsOneWidget);
      expect(find.text('09:30 - 11:00'), findsOneWidget);
    });

    testWidgets('maximum accessibility text keeps the time range on one line', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpTile(
        tester,
        const TimelineEntry(
          id: 48,
          sortOrder: 0,
          version: 1,
          startTime: '12:00',
          endTime: '12:45',
          title: '大字體停留點',
        ),
        textScaler: const TextScaler.linear(3),
      );

      expect(tester.takeException(), isNull);
      final timeFinder = find.text('12:00 - 12:45');
      final timeText = tester.widget<Text>(timeFinder);
      expect(timeText.maxLines, 1);
      expect(timeText.softWrap, isFalse);
      expect(
        find.byIcon(CupertinoIcons.clock),
        findsNothing,
        reason: '大字級時移除裝飾性圖示，把寬度留給完整時間與 Dynamic Type',
      );

      final paragraph = tester.renderObject<RenderParagraph>(timeFinder);
      final naturalSize = paragraph.getDryLayout(const BoxConstraints());
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(naturalSize.width - 0.1),
        reason: '完整起訖時間不得被截斷或改成刪節號',
      );
      final cardRect = tester.getRect(
        find.byKey(const ValueKey('entry-card-48')),
      );
      final paintedTime = tester.getRect(timeFinder);
      expect(
        paintedTime.left,
        greaterThanOrEqualTo(cardRect.left),
        reason: '定版要求不折行；實際繪製後的完整時間必須落在卡片內',
      );
      expect(
        paintedTime.right,
        lessThanOrEqualTo(cardRect.right),
        reason: '定版要求不折行；實際繪製後的完整時間必須落在卡片內',
      );
    });

    testWidgets('不能編輯時，時間在語意上不是按鈕，也沒有點擊動作', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 60,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '純顯示時間',
        ),
      );

      final node = tester.getSemantics(find.text('09:30 - 11:00'));
      final data = node.getSemanticsData();
      expect(
        data.flagsCollection.isButton,
        isFalse,
        reason: '時間是純顯示，讀螢幕不該把它念成按鈕',
      );
      expect(
        data.hasAction(SemanticsAction.tap),
        isFalse,
        reason: '時間不該提供「點兩下以啟動」的動作',
      );
      semantics.dispose();
    });

    testWidgets('不能編輯時，時間貼合文字高度', (tester) async {
      await pumpTile(
        tester,
        const TimelineEntry(
          id: 61,
          sortOrder: 0,
          version: 1,
          startTime: '09:30',
          endTime: '11:00',
          title: '純顯示時間',
        ),
      );

      expect(
        find.byType(ActionChip),
        findsNothing,
        reason: '時間不得再做成 ActionChip',
      );
      final timeBox = tester.getRect(
        find.byKey(const ValueKey('entry-time-61')),
      );
      final timeText = tester.getRect(find.text('09:30 - 11:00'));
      expect(
        timeBox.height,
        closeTo(timeText.height, 1),
        reason: '純顯示的時間只佔文字高度，不再帶按鈕的內距與最小點擊區',
      );
    });

    testWidgets('不能編輯時，點時間與點卡片本體一樣會展開', (tester) async {
      await tester.pumpWidget(
        const _ExpandableTileHost(
          entry: TimelineEntry(
            id: 62,
            sortOrder: 0,
            version: 1,
            startTime: '09:30',
            endTime: '11:00',
            title: '互動測試',
            // 有備選景點才有展開入口（#191）。
            alternates: [EntryPoiInfo(poiId: 620, name: '備選景點')],
          ),
        ),
      );

      // 時間是純顯示（不是按鈕、沒有自己的動作），但它就長在卡片上，
      // 點它與點卡片其他地方一樣展開 —— 不留一塊點了沒反應的死區。
      await tester.tap(find.text('09:30 - 11:00'));
      await tester.pumpAndSettle();
      expect(find.text('展開後的細節'), findsOneWidget, reason: '點時間應展開');

      await tester.tap(find.text('互動測試'));
      await tester.pumpAndSettle();
      expect(
        find.text('展開後的細節'),
        findsNothing,
        reason: '對照組：再點一次收合，證明上面的斷言不是恆真',
      );
    });

    testWidgets('長按內容卡叫出動作選單', (tester) async {
      await pumpMenuTile(tester);

      await tester.longPress(find.text('首里城'));
      await tester.pumpAndSettle();

      expect(find.text('編輯停留點'), findsOneWidget);
      expect(find.text('編輯停留點'), findsOneWidget);
      expect(find.text('刪除停留點'), findsOneWidget);
    });

    testWidgets('⋯ 是完整選單，長按從同一個位置展開常用的幾項', (tester) async {
      await pumpMenuTile(tester);

      await tester.tap(find.byKey(const ValueKey('entry-more-60')));
      await tester.pumpAndSettle();
      final byMoreButton = tester.getRect(find.text('編輯停留點'));
      expect(find.text('換景點'), findsOneWidget);
      expect(find.text('刪除停留點'), findsOneWidget);
      await dismissMenu(tester);
      expect(find.text('編輯停留點'), findsNothing);

      await tester.longPress(find.text('首里城'));
      await tester.pumpAndSettle();
      final byLongPress = tester.getRect(find.text('編輯停留點'));
      expect(find.text('換景點'), findsNothing);
      expect(find.text('刪除停留點'), findsOneWidget);
      expect(
        (byLongPress.center - byMoreButton.center).distance,
        lessThan(0.1),
        reason: '同一個入口位置，忽略 spring 收斂的浮點誤差',
      );
      expect(byLongPress.width, closeTo(byMoreButton.width, 0.1));
      expect(byLongPress.height, closeTo(byMoreButton.height, 0.1));
    });

    testWidgets('完整選單還在收合時長按，換成常用的幾項', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpMenuTile(tester);
      await tester.tap(find.byKey(const ValueKey('entry-more-60')));
      await tester.pumpAndSettle();
      expect(find.text('換景點'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 16));

      final card = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-60')),
      );
      card.owner!.performAction(card.id, SemanticsAction.longPress);
      await tester.pumpAndSettle();

      expect(find.text('編輯停留點'), findsOneWidget);
      expect(find.text('換景點'), findsNothing);
      semantics.dispose();
    });

    testWidgets('長按不觸發卡片展開，收起選單後點卡片仍會展開', (tester) async {
      await pumpMenuTile(tester);

      await tester.longPress(find.text('首里城'));
      await tester.pumpAndSettle();
      expect(find.text('展開區塊'), findsNothing);

      await dismissMenu(tester);
      await tester.tap(find.text('首里城'));
      await tester.pumpAndSettle();

      expect(find.text('展開區塊'), findsOneWidget);
      expect(find.text('編輯停留點'), findsNothing);
    });

    testWidgets('沒有長按入口時（排序編輯模式）長按不叫選單', (tester) async {
      await pumpMenuTile(tester, longPressEnabled: false);

      await tester.longPress(find.text('首里城'));
      await tester.pumpAndSettle();

      expect(find.text('編輯停留點'), findsNothing);
      expect(find.text('刪除停留點'), findsNothing);
    });

    testWidgets('讀螢幕使用者可用長按語意動作叫出選單', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpMenuTile(tester);

      final node = tester.getSemantics(
        find.byKey(const ValueKey('timeline-entry-content-60')),
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );

      node.owner!.performAction(node.id, SemanticsAction.longPress);
      await tester.pumpAndSettle();

      expect(find.text('編輯停留點'), findsOneWidget);
      expect(find.text('刪除停留點'), findsOneWidget);
      semantics.dispose();
    });
  });
}

/// 讓 `expanded` 真的隨點擊變動的宿主，測「點下去畫面有沒有變」而非 callback。
class _ExpandableTileHost extends StatefulWidget {
  const _ExpandableTileHost({required this.entry});

  final TimelineEntry entry;

  @override
  State<_ExpandableTileHost> createState() => _ExpandableTileHostState();
}

class _ExpandableTileHostState extends State<_ExpandableTileHost> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: TimelineEntryTile(
          entry: widget.entry,
          number: 1,
          expanded: _expanded,
          onTap: () => setState(() => _expanded = !_expanded),
          expandedChild: _expanded ? const Text('展開後的細節') : null,
        ),
      ),
    );
  }
}
