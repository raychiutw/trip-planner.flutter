import 'dart:ui' show Tristate;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/ui/tp_chip.dart';
import 'package:tripline/ui/tp_settings_group.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/favorites_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart';
import 'package:tripline/features/favorites/explore/explore_screen.dart';
import 'package:tripline/features/favorites/explore/poi_search_card.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/theme/app_theme.dart';

class _MockPoiRepository extends Mock implements PoiRepository {}

class _MockFavoritesRepository extends Mock implements FavoritesRepository {}

PoiSearchResult _poi(String id, String name, String category) =>
    PoiSearchResult(placeId: id, name: name, category: category);

PoiSearchPage _page(List<PoiSearchResult> results, [String? next]) =>
    (results: results, nextPageToken: next);

/// 地區按鈕；選單展開時選項裡也有同樣的文字。
Finder regionButton(String region) => find.descendant(
  of: find.byKey(const ValueKey('explore-region')),
  matching: find.text(region),
);

void main() {
  late _MockPoiRepository poi;
  late _MockFavoritesRepository fav;

  setUp(() {
    poi = _MockPoiRepository();
    fav = _MockFavoritesRepository();
    when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
    when(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => _page([
        _poi('p1', '拉麵店', 'ramen_restaurant'),
        _poi('p2', '首里城', 'tourist_attraction'),
      ]),
    );
  });

  Widget buildApp() => ProviderScope(
    overrides: [
      poiRepositoryProvider.overrideWithValue(poi),
      favoritesRepositoryProvider.overrideWithValue(fav),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const ExploreScreen()),
  );

  testWidgets('探索頁每個可點擊節點都有語意標籤（VoiceOver，#544 A11）', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.enterText(
      find.byKey(const ValueKey('explore-search-field')),
      '東京',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // 只能有一個節點叫「搜尋地點」，否則 VoiceOver 會把同一個欄位念兩次。
    expect(find.bySemanticsLabel('搜尋地點'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('搜尋欄在內容最上方，地區與分類在下方；離開搜尋不改地區', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('explore-search-field'));
    final region = regionButton('全部地區');
    expect(tester.getRect(field).bottom, lessThan(tester.getRect(region).top));
    expect(
      tester.getRect(region).bottom,
      lessThan(
        tester.getRect(find.byKey(const ValueKey('explore-category-all'))).top,
      ),
    );

    await tester.tap(region);
    await tester.pumpAndSettle();
    await tester.tap(find.text('沖繩'));
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pump();
    await tester.tap(find.byTooltip('結束搜尋'));
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoSearchTextField>(field).controller!.text, '');
    expect(regionButton('沖繩'), findsOneWidget);
  });

  testWidgets('寬螢幕的搜尋與結果最寬 860 並靠左對齊標題，手機維持全寬', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('explore-search-field'));
    final results = find.byKey(const ValueKey('explore-results-list'));
    expect(tester.getSize(results).width, 860);
    expect(tester.getTopLeft(results).dx, 0);
    expect(tester.getSize(field).width, 860 - 32);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.getSize(results).width, 390);
  });

  testWidgets('AX 字級分類 chip 列高度跟著字級放大,文字不被裁切', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          poiRepositoryProvider.overrideWithValue(poi),
          favoritesRepositoryProvider.overrideWithValue(fav),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(3)),
            child: child!,
          ),
          home: const ExploreScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('explore-category-all'));
    final row = find.ancestor(of: chip, matching: find.byType(ListView));
    expect(tester.getSize(row.first).height, greaterThanOrEqualTo(44 * 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('地區選單朗讀目前選取並用新地區搜尋', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.longPress(regionButton('全部地區'));
    await tester.pump();
    expect(find.text('切換搜尋地區'), findsOneWidget);
    // 讀屏聽到的是合併後的資料：按鈕、名稱與展開狀態同在一個節點。
    final trigger = tester
        .getSemantics(regionButton('全部地區'))
        .getSemanticsData();
    expect(trigger.flagsCollection.isButton, isTrue);
    expect(trigger.label, contains('全部地區'));
    expect(trigger.flagsCollection.isExpanded, Tristate.isFalse);
    await tester.tap(regionButton('全部地區'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(
            find.descendant(
              of: find.byType(GlassMenuItem),
              matching: find.text('全部地區'),
            ),
          )
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    // 地區是值選項：目前選取只以勾選標示，其他值不配圖示；自訂地區是動作才有字符。
    Finder menuItem(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(GlassMenuItem),
    );
    expect(
      find.descendant(of: menuItem('全部地區'), matching: find.byType(Icon)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: menuItem('全部地區'),
        matching: find.byIcon(CupertinoIcons.check_mark),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: menuItem('沖繩'), matching: find.byType(Icon)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: menuItem('自訂地區…'),
        matching: find.byIcon(CupertinoIcons.add),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('沖繩'));
    await tester.pumpAndSettle();
    expect(regionButton('沖繩'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('explore-search-field')),
      '水族館',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    verify(
      () => poi.searchPoiPage(
        q: '水族館',
        limit: any(named: 'limit'),
        region: '沖繩',
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).called(1);
    semantics.dispose();
  });

  testWidgets('自訂地區直接取消可正常返回探索', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(regionButton('全部地區'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自訂地區…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('自訂地區'), findsNothing);
    expect(regionButton('全部地區'), findsOneWidget);
  });

  testWidgets('自訂地區取消保留篩選，拒絕捨棄後可儲存，空白切回全部', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(regionButton('全部地區'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('沖繩'));
    await tester.pumpAndSettle();

    Future<void> openCustomRegion(String region) async {
      await tester.tap(regionButton(region));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自訂地區…'));
      await tester.pumpAndSettle();
      expect(find.text('自訂地區'), findsOneWidget);
    }

    Future<void> searchWithRegion(String region) async {
      clearInteractions(poi);
      await tester.enterText(
        find.byKey(const ValueKey('explore-search-field')),
        '水族館',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      verify(
        () => poi.searchPoiPage(
          q: '水族館',
          limit: any(named: 'limit'),
          region: region,
          pageToken: any(named: 'pageToken'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).called(1);
    }

    await openCustomRegion('沖繩');
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('自訂地區'), findsNothing);
    expect(regionButton('沖繩'), findsOneWidget);
    await searchWithRegion('沖繩');

    await openCustomRegion('沖繩');
    final field = find.byKey(const ValueKey('explore-custom-region-field'));
    await tester.enterText(field, '  大阪  ');
    await tester.pump();
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('捨棄變更'), findsOneWidget);
    await tester.tapAt(const Offset(200, 500));
    await tester.pumpAndSettle();
    expect(find.text('捨棄變更'), findsNothing);
    expect(find.text('自訂地區'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, '  大阪  ');
    await tester.tap(find.byTooltip('切換'));
    await tester.pumpAndSettle();
    expect(find.text('自訂地區'), findsNothing);
    expect(regionButton('大阪'), findsOneWidget);
    await searchWithRegion('大阪');

    await openCustomRegion('大阪');
    await tester.enterText(field, '   ');
    await tester.tap(find.byTooltip('切換'));
    await tester.pumpAndSettle();
    expect(find.text('自訂地區'), findsNothing);
    expect(regionButton('全部地區'), findsOneWidget);
    await searchWithRegion('全部地區');
  });

  testWidgets('自訂地區的鍵盤 Done 與下拉關閉遵守提交及捨棄 guard', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(regionButton('全部地區'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自訂地區…'));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey('explore-custom-region-field'));
    await tester.enterText(field, '  大阪  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(regionButton('大阪'), findsOneWidget);
    expect(find.text('自訂地區'), findsNothing);

    await tester.tap(regionButton('大阪'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自訂地區…'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '京都');

    final sheet = find.byType(GlassModalSheetScaffold);
    final rect = tester.getRect(sheet);
    await tester.timedDragFrom(
      Offset(rect.center.dx, rect.top + 10),
      const Offset(0, 650),
      const Duration(milliseconds: 800),
    );
    await tester.pumpAndSettle();
    expect(find.text('捨棄變更'), findsOneWidget);
    expect(regionButton('大阪'), findsOneWidget);

    await tester.tapAt(const Offset(200, 500));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, '京都');
    expect(find.text('自訂地區'), findsOneWidget);
  });

  testWidgets('進頁 auto-search seed → 顯示結果卡', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('探索'), findsOneWidget); // AppBar
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
    verify(
      () => poi.searchPoiPage(
        q: '東京',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).called(1);
  });

  testWidgets('動態細分類 chip「拉麵店」→ 只剩拉麵店', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('拉麵店  1'));
    await tester.pumpAndSettle();

    expect(find.byType(PoiSearchCard), findsOneWidget);
    expect(find.byKey(const ValueKey('poi-card-p1')), findsOneWidget);
    expect(find.text('首里城'), findsNothing);
  });

  testWidgets('更多分類可取消，選取後顯示選中狀態並精確篩選', (tester) async {
    when(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => _page([
        _poi('p1', '拉麵店', 'ramen_restaurant'),
        _poi('p2', '壽司店', 'sushi_restaurant'),
        _poi('p3', '神社', 'shinto_shrine'),
        _poi('p4', '百貨', 'department_store'),
        _poi('p5', '車站', 'subway_station'),
      ]),
    );
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('explore-more-categories'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();

    // 由 chip 展開的錨定選單，不再是底部動作表；分類是值選項，不配圖示。
    expect(find.byType(TpActionSheet), findsNothing);
    expect(find.text('取消'), findsNothing);
    final subwayItem = find.byKey(const ValueKey('explore-category-menu-地鐵站'));
    expect(
      find.descendant(of: subwayItem, matching: find.text('地鐵站  1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: subwayItem, matching: find.byType(Icon)),
      findsNothing,
      reason: '未選取的分類值沒有圖示，也沒有勾選',
    );
    final chipRect = tester.getRect(more.first);
    final itemRect = tester.getRect(subwayItem);
    expect(
      itemRect.top,
      lessThan(chipRect.bottom + 120),
      reason: '從 chip 附近展開',
    );

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(subwayItem, findsNothing);
    expect(find.byType(PoiSearchCard), findsNWidgets(5), reason: '關閉不改篩選');

    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('地鐵站  1'));
    await tester.pumpAndSettle();

    final selectedMore = tester.widget<TpChip>(more);
    expect(selectedMore.selected, isTrue);
    expect(find.byType(PoiSearchCard), findsOneWidget);
    expect(find.text('車站'), findsOneWidget);

    // 重開：目前選取的分類以勾選標示，其他值仍無圖示。
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: subwayItem,
        matching: find.byIcon(CupertinoIcons.check_mark),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('explore-category-menu-百貨公司')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(PoiSearchCard), findsOneWidget, reason: '關閉不改篩選');
  });

  int searchCount() => verify(
    () => poi.searchPoiPage(
      q: any(named: 'q'),
      limit: any(named: 'limit'),
      region: any(named: 'region'),
      pageToken: any(named: 'pageToken'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).callCount;

  final searchField = find.byKey(const ValueKey('explore-search-field'));
  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(searchField, text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  testWidgets('打字不查詢，按鍵盤的搜尋才查；不到 2 個字說明原因', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(searchCount(), 1);
    expect(
      tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('explore-results-list')),
          )
          .keyboardDismissBehavior,
      ScrollViewKeyboardDismissBehavior.onDrag,
    );

    for (final text in ['水', '水族', '水族館']) {
      await tester.enterText(searchField, text);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('推薦景點'), findsOneWidget);

    await submit(tester, '水');
    expect(find.text('至少輸入 2 個字'), findsOneWidget);
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
    await tester.enterText(searchField, '水族館');
    await tester.pumpAndSettle();
    expect(find.text('至少輸入 2 個字'), findsNothing);
    verifyNever(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    );

    await submit(tester, '水族館');
    expect(searchCount(), 1);
    expect(find.text('搜尋結果'), findsOneWidget);
    expect(find.text('推薦景點'), findsNothing);
  });

  testWidgets('清除文字回到推薦景點，不重查', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await submit(tester, '水族館');
    expect(searchCount(), 2);

    await tester.tap(searchField);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('結束搜尋'));
    await tester.pumpAndSettle();

    expect(find.text('推薦景點'), findsOneWidget);
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
    verifyNever(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    );
  });

  testWidgets('地區按鈕的箭頭是圖示；結果放在同一張共用圓角卡片', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('▾'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('explore-region')),
        matching: find.byIcon(CupertinoIcons.chevron_down),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(TpGroupedSurface),
        matching: find.byType(PoiSearchCard),
      ),
      findsNWidgets(2),
    );
    expect(find.byType(TpGroupedSurface), findsOneWidget);
  });

  testWidgets('離開再返回探索頁會保留搜尋文字與結果', (tester) async {
    final container = ProviderContainer(
      overrides: [
        poiRepositoryProvider.overrideWithValue(poi),
        favoritesRepositoryProvider.overrideWithValue(fav),
      ],
    );
    addTearDown(container.dispose);

    Widget app(Widget home) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light(), home: home),
    );

    await tester.pumpWidget(app(const ExploreScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('explore-search-field')),
      '大阪景點',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.pumpWidget(app(const Scaffold(body: Text('OTHER'))));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(const ExploreScreen()));
    await tester.pumpAndSettle();

    final searchField = tester.widget<CupertinoSearchTextField>(
      find.byKey(const ValueKey('explore-search-field')),
    );
    expect(searchField.controller?.text, '大阪景點');
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
    verify(
      () => poi.searchPoiPage(
        q: '大阪景點',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).called(1);
  });

  testWidgets('點 heart → 觸發 find-or-create + addFavorite', (tester) async {
    when(
      () => poi.findOrCreatePoi(
        name: any(named: 'name'),
        type: any(named: 'type'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        address: any(named: 'address'),
        category: any(named: 'category'),
        placeId: any(named: 'placeId'),
      ),
    ).thenAnswer((_) async => 501);
    when(() => fav.addFavorite(any())).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('poi-heart-p1')));
    await tester.pumpAndSettle();

    verify(() => fav.addFavorite(501)).called(1);
  });

  testWidgets('搜尋沒有結果時說明並可回到推薦', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    when(
      () => poi.searchPoiPage(
        q: '不存在',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page(const []));
    await submit(tester, '不存在');

    expect(find.byType(PoiSearchCard), findsNothing);
    expect(find.text('沒有找到「不存在」的結果'), findsOneWidget);
    expect(find.text('換個關鍵字試試？'), findsOneWidget);

    await tester.tap(find.text('回到推薦'));
    await tester.pumpAndSettle();
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
    expect(
      tester.widget<CupertinoSearchTextField>(searchField).controller!.text,
      '',
    );
  });

  testWidgets('這個地區沒有推薦時說明，並可點建議直接搜尋', (tester) async {
    when(
      () => poi.searchPoiPage(
        q: '東京',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page(const []));
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('試試這些'), findsOneWidget);
    expect(find.text('看起來這個地區暫時沒結果，點下方建議或自行搜尋。'), findsOneWidget);

    await tester.ensureVisible(find.text('首里城'));
    await tester.tap(find.text('首里城'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CupertinoSearchTextField>(searchField).controller!.text,
      '首里城',
    );
    expect(find.text('搜尋結果'), findsOneWidget);
    expect(find.byType(PoiSearchCard), findsNWidgets(2));
  });

  testWidgets('搜尋失敗保留先前結果並說明，重新搜尋後換成新結果', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    when(
      () => poi.searchPoiPage(
        q: '水族館',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenThrow(Exception('x'));
    await submit(tester, '水族館');

    expect(find.textContaining('搜尋失敗，仍顯示先前結果。'), findsOneWidget);
    expect(find.text('推薦景點'), findsOneWidget);
    expect(find.byType(PoiSearchCard), findsNWidgets(2));

    when(
      () => poi.searchPoiPage(
        q: '水族館',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page([_poi('p9', '美麗海水族館', 'aquarium')]));
    await tester.tap(find.text('重新搜尋'));
    await tester.pumpAndSettle();
    expect(find.textContaining('仍顯示先前結果'), findsNothing);
    expect(find.text('美麗海水族館'), findsOneWidget);
  });

  for (final c in <(String, Object, String)>[
    (
      '斷線',
      DioException(
        requestOptions: RequestOptions(path: '/poi-search'),
        type: DioExceptionType.connectionError,
      ),
      '目前無法連線，請檢查網路後再試',
    ),
    (
      '被限流',
      const ApiError(status: 429, code: 'RATE_LIMITED', message: 'HTTP 429'),
      '操作太頻繁，請稍後再試',
    ),
    (
      '伺服器錯誤',
      const ApiError(status: 503, code: 'HTTP_503', message: 'HTTP 503'),
      '伺服器暫時無法處理，請稍後再試',
    ),
    (
      '額度用完',
      const ApiError(
        status: 429,
        code: 'MAPS_QUOTA_EXHAUSTED',
        message: '本月查詢額度已用完',
        payload: {
          'error': {'reason': 'monthly_limit', 'resumeDate': '2027-01-01'},
        },
      ),
      '本月查詢額度已用完，1 月 1 日恢復',
    ),
  ]) {
    testWidgets('推薦載入失敗依原因說明：${c.$1}', (tester) async {
      when(
        () => poi.searchPoiPage(
          q: any(named: 'q'),
          limit: any(named: 'limit'),
          region: any(named: 'region'),
          pageToken: any(named: 'pageToken'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenThrow(c.$2);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text(c.$3), findsOneWidget);
      expect(find.text('重新搜尋'), findsOneWidget);
      expect(find.text('推薦景點'), findsNothing);
    });
  }

  testWidgets('打開就有推薦景點，搜尋欄留空', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('推薦景點'), findsOneWidget);
    expect(
      tester.widget<CupertinoSearchTextField>(searchField).controller!.text,
      '',
    );
  });

  group('載入更多（#772）', () {
    late List<String?> tokens;
    late Object second;
    final more = find.byKey(const ValueKey('explore-load-more'));
    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('explore-results-list')),
      matching: find.byType(Scrollable),
    );
    double offset(WidgetTester tester) =>
        tester.state<ScrollableState>(scrollable.first).position.pixels;

    void stubPages({int firstPage = 20}) {
      tokens = [];
      second = _page([
        for (var i = 19; i < 40; i++) _poi('p$i', '景點 $i', 'park'),
      ]);
      when(
        () => poi.searchPoiPage(
          q: any(named: 'q'),
          limit: any(named: 'limit'),
          region: any(named: 'region'),
          pageToken: any(named: 'pageToken'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        final token = invocation.namedArguments[#pageToken] as String?;
        tokens.add(token);
        if (token == null) {
          return _page([
            for (var i = 0; i < firstPage; i++) _poi('p$i', '景點 $i', 'park'),
          ], 't2');
        }
        final reply = second;
        if (reply is PoiSearchPage) return reply;
        throw reply;
      });
    }

    testWidgets('不捲動不多查；捲到底接上下一頁並保留位置，沒有更多時說明', (tester) async {
      stubPages();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(tokens, [null]);

      await tester.drag(scrollable.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tokens, [null], reason: '離底部還遠');

      final position = tester.state<ScrollableState>(scrollable.first).position;
      final bottom = position.maxScrollExtent;
      await tester.drag(scrollable.first, Offset(0, -(bottom - 300)));
      await tester.pumpAndSettle();
      expect(tokens, [null, 't2']);
      expect(find.byType(PoiSearchCard), findsNWidgets(40));
      expect(offset(tester), closeTo(bottom, 60));
      expect(position.maxScrollExtent, greaterThan(bottom + 500));
      expect(more, findsNothing);
      expect(find.text('已顯示全部 40 筆結果'), findsOneWidget);
    });

    testWidgets('結果不滿一頁時不自動查，按「載入更多」才查', (tester) async {
      stubPages(firstPage: 1);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(tokens, [null]);
      expect(find.text('載入更多'), findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(tokens, [null, 't2']);
    });

    testWidgets('載入失敗保留結果與位置，捲動不自動重查，按重試才查', (tester) async {
      stubPages();
      final next = second;
      second = const ApiError(
        status: 429,
        code: 'MAPS_QUOTA_EXHAUSTED',
        message: '查詢額度暫時用完，請稍後再試',
      );
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(more, 400, scrollable: scrollable.first);
      await tester.pumpAndSettle();
      expect(tokens, [null, 't2']);
      expect(find.byType(PoiSearchCard), findsNWidgets(20));
      expect(find.text('載入更多失敗。查詢額度暫時用完，請稍後再試'), findsOneWidget);

      await tester.drag(scrollable.first, const Offset(0, 80));
      await tester.drag(scrollable.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tokens, [null, 't2']);

      second = next;
      await tester.tap(find.text('重試載入更多'));
      await tester.pumpAndSettle();
      expect(tokens, [null, 't2', 't2']);
      expect(find.byType(PoiSearchCard), findsNWidgets(40));
    });

    testWidgets('換成新的搜尋時從最上面開始', (tester) async {
      stubPages();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.drag(scrollable.first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(offset(tester), greaterThan(0));
      await submit(tester, '公園');
      expect(offset(tester), 0);
    });
  });
}
