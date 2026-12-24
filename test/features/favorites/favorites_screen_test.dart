import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/ui/tp_selection_circle.dart';
import 'package:tripline/ui/tp_chip.dart';
import 'package:tripline/api/favorites_repository.dart';
import 'package:tripline/app/app_form_page.dart';
import 'package:tripline/app/app_loading_skeleton.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/features/favorites/add_to_trip/add_to_trip_screen.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/features/favorites/favorites_screen.dart';
import 'package:tripline/features/favorites/poi_favorite_card.dart';
import 'package:tripline/models/add_to_trip.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_app_bar.dart';

import '../../helpers/solid_accent.dart';

class MockFavoritesRepository extends Mock implements FavoritesRepository {}

const _favorites = [
  PoiFavorite(
    id: 7,
    userId: 'u-1',
    poiId: 501,
    favoritedAt: '2026-06-01T10:00:00Z',
    poiName: '美麗海水族館',
    poiAddress: '沖繩縣國頭郡本部町石川424',
    poiType: 'attraction',
    note: '雨天備案',
    poiRating: 4.6,
  ),
  PoiFavorite(
    id: 8,
    userId: 'u-1',
    poiId: 502,
    favoritedAt: '2026-06-02T10:00:00Z',
    poiName: '暖暮拉麵',
    poiAddress: '那霸市牧志2-16-10',
    poiType: 'restaurant',
    note: '晚餐候補',
  ),
];

List<PoiFavorite> _manyFavorites() => [
  for (var i = 1; i <= 200; i++)
    PoiFavorite(
      id: i,
      userId: 'u-1',
      poiId: 1000 + i,
      favoritedAt: DateTime.utc(
        2026,
        1,
        1,
      ).add(Duration(days: i)).toIso8601String(),
      poiName: '收藏地點 $i',
      poiAddress: i.isEven ? '東京千代田區' : '沖繩縣那霸市',
      poiType: i.isEven ? 'restaurant' : 'attraction',
    ),
];

Widget buildApp({TextScaler textScaler = TextScaler.noScaling}) => MaterialApp(
  theme: AppTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: textScaler),
    child: child!,
  ),
  home: const FavoritesScreen(),
);

Future<void> _swipeRemove(WidgetTester tester, int id) async {
  final key = ValueKey('favorite-dismiss-$id');
  await tester.drag(find.byKey(key), const Offset(-500, 0));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey<Object>(('swipe-delete-action', key))));
}

Finder _sectionCount(String text) => find.descendant(
  of: find.byKey(const ValueKey('favorites-section-header')),
  matching: find.text(text),
);

Future<void> _openFavoritesFilter(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('favorites-filter-action')));
  await tester.pumpAndSettle();
}

void main() {
  final view = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .implicitView!;
  setUp(
    () => view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1,
  );
  tearDown(view.reset);

  group('FavoritesScreen', () {
    testWidgets('載入中用列表骨架並保留可朗讀標籤,不是單一 spinner', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = StreamController<List<PoiFavorite>>();
      addTearDown(controller.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => controller.stream),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(find.byType(AppListLoadingSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.bySemanticsLabel('正在載入收藏'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('header 的新增、篩選與排序共用一片玻璃，中間只有間距、沒有分隔線', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      final group = find.byKey(const ValueKey('favorites-header-group'));
      expect(group, findsOneWidget);

      // 三顆相關動作都在同一片容器裡。
      for (final key in [
        'favorites-add-action',
        'favorites-filter-action',
        'favorites-sort-action',
      ]) {
        expect(
          find.descendant(of: group, matching: find.byKey(ValueKey(key))),
          findsOneWidget,
          reason: key,
        );
      }

      // 一片玻璃：群組提供容器，裡面的按鈕不再各自畫一顆玻璃。
      expect(
        find.descendant(of: group, matching: find.byType(GlassContainer)),
        findsOneWidget,
      );
      final buttons = tester.widgetList<GlassButton>(
        find.descendant(of: group, matching: find.byType(GlassButton)),
      );
      expect(buttons, hasLength(3));
      for (final button in buttons) {
        expect(
          button.style,
          GlassButtonStyle.transparent,
          reason: '群組內的公開按鈕保留操作，材質由共同容器提供',
        );
        expect(button.useOwnLayer, isFalse);
      }

      // 只以間距分隔 —— HIG Toolbars 不提分隔線。
      expect(
        find.descendant(of: group, matching: find.byType(VerticalDivider)),
        findsNothing,
      );
      expect(
        find.descendant(of: group, matching: find.byType(Divider)),
        findsNothing,
      );

      // 帳號鈕自成一組，不入群組。
      expect(
        find.descendant(
          of: group,
          matching: find.byType(TpAccountAvatarButton),
        ),
        findsNothing,
      );
      expect(find.byType(TpAccountAvatarButton), findsOneWidget);

      // 每顆按鈕都仍是完整 44pt 觸控目標。
      for (final key in [
        'favorites-add-action',
        'favorites-filter-action',
        'favorites-sort-action',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey(key))).height,
          greaterThanOrEqualTo(44),
          reason: key,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('篩選視窗的「地區」小標與上方標籤的間距和其他分組相同', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      await _openFavoritesFilter(tester);

      final chips = find.descendant(
        of: find.byType(AppFormPage),
        matching: find.byType(TpChip),
      );
      final gap =
          tester.getTopLeft(find.text('地區')).dy -
          tester.getRect(chips.last).bottom;
      expect(gap, greaterThanOrEqualTo(TpSpacing.s4));
    });

    testWidgets('收藏每一列的可點擊節點都有語意標籤，讀得出地點名稱（VoiceOver，#544 A11）', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      // 名稱只能有一個節點，避免 VoiceOver 把同一列念兩次。
      expect(find.bySemanticsLabel(RegExp('暖暮拉麵')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('渲染收藏清單 N 卡', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('tp-root-glass-header')),
        findsOneWidget,
      );
      expect(find.text('收藏'), findsNothing);
      expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
      expect(find.byKey(const ValueKey('tp-app-bar-close')), findsNothing);
      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('favorites-grouped-list')),
        findsOneWidget,
      );
      expect(_sectionCount('最近加入 · 2 個地點'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsOneWidget);
      expect(find.byType(TpChip), findsNothing);
      expect(find.byType(TpSelectionCircle), findsNothing);
      expect(
        find.byKey(const ValueKey('favorites-search-action')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('favorites-sort-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-add-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-search-input')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('account-avatar-button')),
        findsOneWidget,
      );
    });

    testWidgets('數量 hero（#1889）：搜尋框下方、清單上方，總數與各地分布，沒有實心柔褐', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith(
              (ref) => Stream.value([
                ..._favorites,
                const PoiFavorite(
                  id: 9,
                  userId: 'u-1',
                  poiId: 503,
                  favoritedAt: '2026-06-03T10:00:00Z',
                  poiName: '古宇利島',
                  poiAddress: '沖繩縣國頭郡今歸仁村古宇利',
                  poiType: 'attraction',
                ),
              ]),
            ),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      final hero = find.byKey(const ValueKey('favorites-hero'));
      Finder inHero(String text) =>
          find.descendant(of: hero, matching: find.text(text));
      expect(
        find.descendant(of: find.byType(CustomScrollView), matching: hero),
        findsOneWidget,
      );
      expect(inHero('我的收藏'), findsOneWidget);
      expect(inHero('3 個地點'), findsOneWidget);
      expect(inHero('沖繩 2 · 其他 1'), findsOneWidget);
      expect(
        tester.getTopLeft(hero).dy,
        greaterThan(
          tester
              .getBottomLeft(
                find.byKey(const ValueKey('favorites-search-input')),
              )
              .dy,
        ),
      );
      expect(
        tester.getBottomLeft(hero).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('favorites-grouped-list')))
              .dy,
        ),
      );
      expect(
        visibleSolidFills(tester, AppTheme.light().colorScheme.tintFill),
        isEmpty,
      );
    });

    testWidgets('沒有收藏時不顯示數量 hero', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('favorites-hero')), findsNothing);
    });

    for (final (size, scale) in [
      (const Size(402, 874), 2.0),
      (const Size(320, 568), 3.2),
    ]) {
      testWidgets('${size.width}pt、$scale 倍字級時店名與地址用整列寬度換行，不截斷', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
            ],
            child: buildApp(textScaler: TextScaler.linear(scale)),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        for (final id in [8, 7]) {
          final card = find.byKey(ValueKey('favorite-card-$id'));
          await tester.scrollUntilVisible(
            card,
            200,
            scrollable: find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pump();
          final cardRect = tester.getRect(card);
          final more = tester.getRect(
            find.byKey(ValueKey('favorite-card-more-$id')),
          );
          for (final key in ['favorite-title-$id', 'favorite-address-$id']) {
            final text = find.byKey(ValueKey(key));
            final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: text, matching: find.byType(RichText)),
            );
            expect(paragraph.didExceedMaxLines, isFalse, reason: key);
            expect(
              paragraph.constraints.maxWidth,
              closeTo(cardRect.width - TpSpacing.s3 - TpSpacing.s1, 0.1),
              reason: key,
            );
            expect(
              tester.getRect(text).top,
              greaterThanOrEqualTo(more.bottom),
              reason: key,
            );
          }
          expect(more.right, lessThanOrEqualTo(cardRect.right));
          expect(tester.takeException(), isNull);
        }
      });
    }

    for (final (scale, indent) in [(1.0, 64.0), (2.0, 12.0)]) {
      testWidgets('$scale 倍字級時分隔線對齊文字起點', (tester) async {
        tester.view.physicalSize = const Size(402, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
            ],
            child: buildApp(textScaler: TextScaler.linear(scale)),
          ),
        );
        await tester.pump();
        final divider = tester.widget<Divider>(
          find.descendant(
            of: find.byKey(const ValueKey('favorites-grouped-list')),
            matching: find.byType(Divider),
          ),
        );
        expect(divider.indent, indent);
        final list = tester.getRect(
          find.byKey(const ValueKey('favorites-grouped-list')),
        );
        final title = tester.getRect(
          find.byKey(const ValueKey('favorite-title-7')),
        );
        expect(title.left - list.left, closeTo(indent, 1));
      });
    }

    testWidgets('320pt 與最大字級時 200 筆收藏的區段標題不溢位，標題不被擠窄', (tester) async {
      tester.view.physicalSize = const Size(320, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith(
              (ref) => Stream.value(_manyFavorites()),
            ),
          ],
          child: buildApp(textScaler: const TextScaler.linear(3.2)),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final summary = find.byKey(const ValueKey('favorites-result-summary'));
      final texts = find.descendant(of: summary, matching: find.byType(Text));
      expect(texts, findsOneWidget);
      expect(
        tester.getRect(texts).right,
        lessThanOrEqualTo(320 - TpSpacing.s4),
      );
    });

    testWidgets('一般字級時店名與地址仍是單行，位置不變', (tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      final card = tester.getRect(
        find.byKey(const ValueKey('favorite-card-7')),
      );
      Rect at(String key) => tester
          .getRect(find.byKey(ValueKey('favorite-$key-7')))
          .shift(-card.topLeft);
      expect(at('title').topLeft, const Offset(64, 12));
      expect(at('title').height, 24);
      expect(at('address').topLeft, const Offset(64, 40));
      expect(at('address').height, 20);
      expect(at('leading').left, 12);
      expect(at('leading').center.dy, card.height / 2);
      expect(at('card-more').center.dy, card.height / 2);
    });

    testWidgets('320pt / 200% 字級仍直接顯示新增與排序且 Header 不溢位', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(textScaler: const TextScaler.linear(2)),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('favorites-search-action')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('favorites-search-input')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-sort-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-add-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('account-avatar-button')),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('搜尋收藏會比對名稱、地址與備註', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      final searchInput = find.byKey(const ValueKey('favorites-search-input'));
      expect(searchInput, findsOneWidget);
      expect(find.text('收藏'), findsNothing);
      expect(
        find.byKey(const ValueKey('favorites-add-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-search-cancel')),
        findsNothing,
      );

      await tester.enterText(searchInput, '牧志');
      await tester.pump();

      expect(_sectionCount('搜尋結果 · 1 個地點'), findsOneWidget);
      expect(find.byType(PoiFavoriteCard), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsNothing);

      await tester.enterText(searchInput, '雨天');
      await tester.pump();

      expect(find.byType(PoiFavoriteCard), findsOneWidget);
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsNothing);

      await tester.enterText(searchInput, '');
      await tester.pump();
      expect(find.text('收藏'), findsNothing);
      expect(searchInput, findsOneWidget);
      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
    });

    testWidgets('鍵盤 Search 可送出，清除搜尋不改變既有篩選', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await _openFavoritesFilter(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-type-restaurant')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();

      final searchInput = find.byKey(const ValueKey('favorites-search-input'));
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: searchInput,
                matching: find.byType(EditableText),
              ),
            )
            .textInputAction,
        TextInputAction.search,
      );
      await tester.enterText(searchInput, '暖暮');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.text('暖暮拉麵'), findsOneWidget);

      await tester.tap(find.byIcon(CupertinoIcons.xmark_circle_fill));
      await tester.pump();

      expect(
        find.byKey(const ValueKey('favorites-condition-餐廳')),
        findsOneWidget,
      );
      expect(find.text('暖暮拉麵'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsNothing);
    });

    testWidgets('「東京都」的收藏歸在東京，不是京都', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith(
              (ref) => Stream.value([
                for (final (id, address) in const [
                  (1, '東京都台東區淺草 2-3-1'),
                  (2, '京都府京都市東山區'),
                ])
                  PoiFavorite(
                    id: id,
                    userId: 'u-1',
                    poiId: 500 + id,
                    favoritedAt: '2026-06-01T10:00:00Z',
                    poiName: '地點 $id',
                    poiAddress: address,
                    poiType: 'attraction',
                  ),
              ]),
            ),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(find.textContaining('東京 1'), findsOneWidget);
      expect(find.textContaining('京都 1'), findsOneWidget);
    });

    testWidgets('清單的小標寫目前的排序，搜尋時寫搜尋結果', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      final heading = find.byKey(const ValueKey('favorites-section-header'));
      Finder says(String text) =>
          find.descendant(of: heading, matching: find.text(text));

      expect(says('最近加入 · 2 個地點'), findsOneWidget);
      for (final (key, label) in const [
        ('oldest', '最早加入'),
        ('name', '名稱'),
        ('region', '地區'),
      ]) {
        await tester.tap(find.byKey(const ValueKey('favorites-sort-action')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('favorites-sort-$key')));
        await tester.pumpAndSettle();
        expect(says('$label · 2 個地點'), findsOneWidget);
      }

      await tester.enterText(
        find.byKey(const ValueKey('favorites-search-input')),
        '拉麵',
      );
      await tester.pumpAndSettle();
      expect(says('搜尋結果 · 1 個地點'), findsOneWidget);
    });

    testWidgets('寬螢幕用標籤直接篩選，條件寫在清單上方並可清除', (tester) async {
      tester.view
        ..physicalSize = const Size(1024, 768)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('favorites-filter-action')),
        findsNothing,
      );
      TpChip chip(String key) =>
          tester.widget<TpChip>(find.byKey(ValueKey('favorites-$key')));
      expect(chip('type-all').selected, isTrue);
      expect(chip('region-all').label, '全部  2');

      await tester.tap(find.byKey(const ValueKey('favorites-type-restaurant')));
      await tester.pumpAndSettle();
      expect(chip('type-restaurant').selected, isTrue);
      expect(find.text('暖暮拉麵'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('favorites-condition-餐廳')));
      await tester.pumpAndSettle();
      expect(chip('type-all').selected, isTrue);
      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('favorites-region-沖繩')));
      await tester.pumpAndSettle();
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsNothing);
    });

    testWidgets('手機的篩選鈕開底部視窗，重設後套用回到全部', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      expect(find.byType(TpChip), findsNothing);

      await _openFavoritesFilter(tester);
      expect(find.text('篩選收藏'), findsOneWidget);
      expect(find.byTooltip('取消'), findsOneWidget);
      expect(find.byTooltip('套用'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('favorites-type-restaurant')));
      await tester.tap(find.byKey(const ValueKey('favorites-region-其他')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('favorites-condition-餐廳')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-condition-其他')),
        findsOneWidget,
      );
      expect(find.byTooltip('篩選，餐廳、其他'), findsOneWidget);

      await _openFavoritesFilter(tester);
      await tester.tap(find.byKey(const ValueKey('favorites-filter-reset')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();
      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('favorites-filter-summary')),
        findsNothing,
      );
    });

    testWidgets('多選有自己的標題列：全選、選取收藏、完成，整列都能點', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorites-sort-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-select-action')));
      await tester.pumpAndSettle();

      expect(find.text('選取收藏'), findsOneWidget);
      expect(find.byKey(const ValueKey('favorites-toolbar')), findsNothing);
      expect(find.byKey(const ValueKey('favorite-card-more-7')), findsNothing);
      expect(find.byKey(const ValueKey('favorites-add-action')), findsNothing);
      expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('favorite-title-7')));
      await tester.pumpAndSettle();
      expect(find.text('已選 1 個'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('favorites-select-all')));
      await tester.pumpAndSettle();
      expect(find.text('已選 2 個'), findsOneWidget);

      await tester.tap(find.byTooltip('完成'));
      await tester.pumpAndSettle();
      expect(find.text('選取收藏'), findsNothing);
      expect(find.byType(TpSelectionCircle), findsNothing);
      expect(find.byKey(const ValueKey('favorites-toolbar')), findsNothing);
    });

    testWidgets('類型篩選只保留指定類型並可切回全部', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await _openFavoritesFilter(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-type-restaurant')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();

      expect(find.byType(PoiFavoriteCard), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsOneWidget);
      expect(find.text('美麗海水族館'), findsNothing);

      await _openFavoritesFilter(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-type-all')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();

      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
    });

    testWidgets('地區篩選只保留指定地區並可切回全部', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await _openFavoritesFilter(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-region-沖繩')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();

      expect(find.byType(PoiFavoriteCard), findsOneWidget);
      expect(find.text('美麗海水族館'), findsOneWidget);
      expect(find.text('暖暮拉麵'), findsNothing);

      await _openFavoritesFilter(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-region-all')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();

      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
    });

    testWidgets('大量地區與大字時可捲到底部，取消後保留原篩選', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const regions = ['沖繩', '京都', '大阪', '東京', '釜山', '首爾', '台北', '其他'];
      final favorites = [
        for (var i = 0; i < regions.length; i++)
          PoiFavorite(
            id: i + 1,
            userId: 'u-1',
            poiId: 500 + i,
            favoritedAt: '2026-06-01T10:00:00Z',
            poiName: '地點 ${regions[i]}',
            poiAddress: regions[i],
            poiType: 'attraction',
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(favorites)),
          ],
          child: buildApp(textScaler: const TextScaler.linear(2)),
        ),
      );
      await tester.pump();

      await _openFavoritesFilter(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('favorites-filter-reset')),
        250,
        scrollable: find
            .descendant(
              of: find.byType(AppFormPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.byKey(const ValueKey('favorites-filter-reset')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('favorites-filter-apply')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(
        find.byKey(const ValueKey('favorites-region-東京')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-region-東京')));
      await tester.tap(find.byKey(const ValueKey('favorites-filter-apply')));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('地點 東京'),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      expect(
        find.byKey(const ValueKey('favorites-condition-東京')),
        findsOneWidget,
      );
      expect(find.text('地點 東京'), findsOneWidget);

      await _openFavoritesFilter(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('favorites-region-京都')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-region-京都')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('捨棄變更'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('favorites-condition-東京')),
        findsOneWidget,
      );
      expect(find.text('地點 東京'), findsOneWidget);
      expect(find.text('地點 京都'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty → 還沒有收藏 hero', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith(
              (ref) => Stream.value(const <PoiFavorite>[]),
            ),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(find.byType(PoiFavoriteCard), findsNothing);
      expect(find.text('還沒有收藏的地點'), findsOneWidget);
      expect(find.text('去探索'), findsOneWidget); // 引導去已上線的探索
      expect(find.textContaining('即將推出'), findsNothing); // 過時文案已移除
    });

    testWidgets('error → 重試後成功', (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            favoritesProvider.overrideWith((ref) {
              attempts++;
              if (attempts == 1) return Stream.error(Exception('network'));
              return Stream.value(_favorites);
            }),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('重試'), findsOneWidget);
      await tester.tap(find.text('重試'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));
    });

    testWidgets('卡片移除先顯示具名確認，保留不會呼叫 API', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();
      expect(find.byType(PoiFavoriteCard), findsNWidgets(2));

      await _swipeRemove(tester, 7);
      await tester.pumpAndSettle();

      expect(find.byType(TpAlertDialog), findsOneWidget);
      expect(find.text('移除「美麗海水族館」？'), findsOneWidget);
      expect(find.text('將從收藏移除「美麗海水族館」。移除後無法復原。'), findsOneWidget);
      expect(
        tester
            .widget<CupertinoDialogAction>(
              find.widgetWithText(CupertinoDialogAction, '移除'),
            )
            .isDestructiveAction,
        isTrue,
      );
      await tester.tap(find.text('保留'));
      await tester.pumpAndSettle();

      verifyNever(() => mockRepo.deleteFavorite(any()));
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
    });

    testWidgets('server 成功前保留卡片並鎖定重送，成功後才移除且沒有復原', (tester) async {
      final mockRepo = MockFavoritesRepository();
      final deletion = Completer<void>();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) => deletion.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await _swipeRemove(tester, 7);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pump();

      verify(() => mockRepo.deleteFavorite(7)).called(1);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('favorite-delete-progress-7')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('favorite-card-more-7')),
        warnIfMissed: false,
      );
      await tester.pump();
      verifyNever(() => mockRepo.deleteFavorite(7));

      deletion.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
      expect(find.text('復原'), findsNothing);
      expect(find.textContaining('Undo'), findsNothing);
    });

    testWidgets('左滑只揭露移除，VoiceOver 與按鈕都進入同一確認', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(
        tester
            .widgetList<Semantics>(find.byType(Semantics))
            .any(
              (widget) =>
                  widget.properties.customSemanticsActions?.keys.any(
                    (action) => action.label == '移除',
                  ) ??
                  false,
            ),
        isTrue,
      );
      await tester.drag(
        find.byKey(const ValueKey('favorite-dismiss-7')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      verifyNever(() => mockRepo.deleteFavorite(any()));
      await tester.tap(
        find.byKey(
          const ValueKey<Object>((
            'swipe-delete-action',
            ValueKey('favorite-dismiss-7'),
          )),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TpAlertDialog), findsOneWidget);
      expect(find.text('移除「美麗海水族館」？'), findsOneWidget);
      await tester.tap(find.text('保留'));
      await tester.pumpAndSettle();

      verifyNever(() => mockRepo.deleteFavorite(any()));
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
    });

    testWidgets('左滑移除成功後才移除卡片', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.drag(
        find.byKey(const ValueKey('favorite-dismiss-7')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<Object>((
            'swipe-delete-action',
            ValueKey('favorite-dismiss-7'),
          )),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      verify(() => mockRepo.deleteFavorite(7)).called(1);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
      expect(find.text('復原'), findsNothing);
    });

    testWidgets('左滑移除失敗保留卡片並提供重試', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(
        () => mockRepo.deleteFavorite(7),
      ).thenAnswer((_) async => throw Exception('network'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.drag(
        find.byKey(const ValueKey('favorite-dismiss-7')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<Object>((
            'swipe-delete-action',
            ValueKey('favorite-dismiss-7'),
          )),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(find.text('無法移除「美麗海水族館」，收藏仍保留。'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);
    });

    testWidgets('長按收藏卡在卡片旁展開玻璃選單：加入行程／選取／移除帶圖示，不再是底部動作表', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();

      expect(find.byType(TpActionSheet), findsNothing);
      expect(find.text('取消'), findsNothing, reason: '不再是底部動作表');
      const menuLabels = {
        'favorite-menu-add-7': '加入行程',
        'favorite-menu-select-7': '選取',
        'favorite-menu-delete-7': '移除',
      };
      for (final entry in menuLabels.entries) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(entry.key)),
            matching: find.text(entry.value),
          ),
          findsOneWidget,
          reason: entry.value,
        );
      }
      for (final symbol in [
        CupertinoIcons.calendar_badge_plus,
        CupertinoIcons.check_mark_circled,
        CupertinoIcons.delete,
      ]) {
        expect(find.byIcon(symbol), findsOneWidget, reason: '$symbol');
      }
      final deleteLabel = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('favorite-menu-delete-7')),
          matching: find.text('移除'),
        ),
      );
      expect(deleteLabel.style?.color, AppTheme.light().colorScheme.error);

      // 選單從卡片附近展開，不是貼在畫面底部。
      final card = tester.getRect(
        find.byKey(const ValueKey('favorite-card-7')),
      );
      final add = tester.getRect(
        find.byKey(const ValueKey('favorite-menu-add-7')),
      );
      expect(add.top, lessThan(card.bottom + 120));
      expect(add.top, greaterThan(card.top - 120));

      // 點選單外面關閉且不動到卡片。
      await tester.tapAt(const Offset(20, 590));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-menu-add-7')), findsNothing);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('favorite-select-7')), findsNothing);
    });

    testWidgets('「⋯」維持 44×44 與「收藏選項」名稱、不套玻璃，且與長按開同一組動作', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      final more = find.byKey(const ValueKey('favorite-card-more-7'));
      final size = tester.getSize(more);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(
        find.descendant(of: more, matching: find.byType(GlassButton)),
        findsNothing,
        reason: '內容卡上的入口不疊玻璃',
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('收藏選項').first)
            .getSemanticsData()
            .flagsCollection
            .isButton,
        isTrue,
      );

      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final key in [
        'favorite-menu-add-7',
        'favorite-menu-select-7',
        'favorite-menu-delete-7',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      await tester.tap(find.byKey(const ValueKey('favorite-menu-select-7')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('favorite-menu-select-7')),
        findsNothing,
      );
      expect(
        tester
            .widget<TpSelectionCircle>(
              find.byKey(const ValueKey('favorite-select-7')),
            )
            .selected,
        isTrue,
        reason: '「⋯」的選取與長按選單結果相同',
      );
      expect(
        tester
            .widget<TpSelectionCircle>(
              find.byKey(const ValueKey('favorite-select-7')),
            )
            .semanticLabel,
        startsWith('選取'),
        reason: '選取模式勾選圓 要有名稱',
      );
      semantics.dispose();
    });

    testWidgets('「⋯」→ 加入行程 → 開加入行程視窗，只開一個，取消回到收藏', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesRepositoryProvider.overrideWithValue(mockRepo),
            myTripsProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('favorite-card-more-7')));
      await tester.pumpAndSettle();
      final add = find.byKey(const ValueKey('favorite-menu-add-7'));
      await tester.tap(add);
      await tester.tap(add, warnIfMissed: false);
      await tester.pumpAndSettle();

      final args =
          tester.widget<AddToTripScreen>(find.byType(AddToTripScreen)).args
              as AddToTripFavorite;
      expect(args.favoriteId, 7);
      expect(args.displayName, '美麗海水族館');

      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(AddToTripScreen), findsNothing);
      expect(find.byType(FavoritesScreen), findsOneWidget);
    });

    testWidgets('長按選單的 destructive 移除使用相同確認與結果', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      expect(find.text('移除'), findsOneWidget);
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();

      expect(find.text('移除「美麗海水族館」？'), findsOneWidget);
      expect(find.text('將從收藏移除「美麗海水族館」。移除後無法復原。'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '移除'));
      await tester.pumpAndSettle();

      verify(() => mockRepo.deleteFavorite(7)).called(1);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
      expect(find.text('復原'), findsNothing);
    });

    testWidgets('手機收藏選單移除會顯示破壞性確認', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = MockFavoritesRepository();
      when(
        repository.watchFavorites,
      ).thenAnswer((_) => Stream.value(_favorites));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesRepositoryProvider.overrideWithValue(repository),
          ],
          child: buildApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();

      expect(find.byType(TpActionSheet), findsOneWidget);
      expect(
        tester
            .widget<CupertinoActionSheetAction>(
              find.widgetWithText(CupertinoActionSheetAction, '移除'),
            )
            .isDestructiveAction,
        isTrue,
      );
    });

    testWidgets('長按選單取消移除不會呼叫 API', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保留'));
      await tester.pumpAndSettle();

      verifyNever(() => mockRepo.deleteFavorite(any()));
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
    });

    testWidgets('長按選單移除失敗保留卡片並提供重試', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(
        () => mockRepo.deleteFavorite(7),
      ).thenAnswer((_) async => throw Exception('network'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '移除'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(find.text('無法移除「美麗海水族館」，收藏仍保留。'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);
    });

    testWidgets('移除失敗保留卡片與選取並提供重試', (tester) async {
      final mockRepo = MockFavoritesRepository();
      var attempts = 0;
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw Exception('network');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('選取'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-delete-selected')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(
        tester
            .widget<TpSelectionCircle>(
              find.byKey(const ValueKey('favorite-select-7')),
            )
            .selected,
        isTrue,
      );
      expect(find.text('1 個收藏移除失敗，資料仍保留。'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);

      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
    });

    testWidgets('排序選單顯示目前勾選並切換為最早加入', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(_favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(
        tester.getTopLeft(find.text('暖暮拉麵')).dy,
        lessThan(tester.getTopLeft(find.text('美麗海水族館')).dy),
      );

      await tester.tap(find.byKey(const ValueKey('favorites-sort-action')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('favorites-sort-newest')),
        findsOneWidget,
      );
      expect(find.byIcon(CupertinoIcons.check_mark), findsOneWidget);
      // 排序是值選項：目前排序只有勾選；其他值不配字符；選取是動作才有字符。
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('favorites-sort-newest')),
          matching: find.byType(Icon),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('favorites-sort-oldest')),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('favorites-select-action')),
          matching: find.byIcon(CupertinoIcons.check_mark_circled),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('favorites-sort-oldest')));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('美麗海水族館')).dy,
        lessThan(tester.getTopLeft(find.text('暖暮拉麵')).dy),
      );
    });

    testWidgets('選取多個收藏 → 確認批次移除 → 逐筆 deleteFavorite + refresh', (
      tester,
    ) async {
      final mockRepo = MockFavoritesRepository();
      var fetchCount = 0;
      when(mockRepo.watchFavorites).thenAnswer((_) {
        fetchCount++;
        return Stream.value(_favorites);
      });
      when(() => mockRepo.deleteFavorite(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('選取'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-select-8')));
      await tester.pump();

      expect(find.byKey(const ValueKey('favorites-toolbar')), findsOneWidget);
      expect(find.text('已選 2 個'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('favorites-delete-selected')));
      await tester.pumpAndSettle();

      expect(find.byType(TpAlertDialog), findsOneWidget);
      expect(find.text('移除 2 個收藏？'), findsOneWidget);
      expect(find.text('將移除「美麗海水族館」、「暖暮拉麵」。移除後無法復原。'), findsOneWidget);
      expect(
        tester
            .widget<CupertinoDialogAction>(
              find.widgetWithText(CupertinoDialogAction, '移除'),
            )
            .isDestructiveAction,
        isTrue,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      verify(() => mockRepo.deleteFavorite(7)).called(1);
      verify(() => mockRepo.deleteFavorite(8)).called(1);
      expect(fetchCount, 2); // 初載 + 批次移除後 invalidate refresh
      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
      expect(find.byKey(const ValueKey('favorite-card-8')), findsNothing);
      expect(find.text('復原'), findsNothing);
    });

    testWidgets('批次移除按鈕有可讀語意，取消後保留選取且不呼叫 API', (tester) async {
      final semantics = tester.ensureSemantics();
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('選取'));
      await tester.pumpAndSettle();

      final deleteButton = find.byKey(
        const ValueKey('favorites-delete-selected'),
      );
      expect(tester.getSemantics(deleteButton).label, contains('移除'));
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保留'));
      await tester.pumpAndSettle();

      verifyNever(() => mockRepo.deleteFavorite(any()));
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(
        tester
            .widget<TpSelectionCircle>(
              find.byKey(const ValueKey('favorite-select-7')),
            )
            .selected,
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('批次移除 pending 時所有公開入口共用同一鎖，不會重複送出', (tester) async {
      final mockRepo = MockFavoritesRepository();
      final deletion = Completer<void>();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) => deletion.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('選取'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorites-delete-selected')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => mockRepo.deleteFavorite(7)).called(1);
      expect(find.byKey(const ValueKey('favorite-card-7')), findsOneWidget);
      expect(find.byType(TpAlertDialog), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('favorites-delete-selected')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TpAlertDialog), findsNothing);
      verifyNever(() => mockRepo.deleteFavorite(7));

      deletion.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
    });

    testWidgets('批次移除只移除成功項目，失敗項目保留選取與重試', (tester) async {
      final mockRepo = MockFavoritesRepository();
      var secondAttempts = 0;
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(_favorites));
      when(() => mockRepo.deleteFavorite(7)).thenAnswer((_) async {});
      when(() => mockRepo.deleteFavorite(8)).thenAnswer((_) async {
        secondAttempts++;
        if (secondAttempts == 1) throw Exception('network');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: buildApp(),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byKey(const ValueKey('favorite-card-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('選取'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-select-8')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorites-delete-selected')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-card-7')), findsNothing);
      expect(find.byKey(const ValueKey('favorite-card-8')), findsOneWidget);
      expect(
        tester
            .widget<TpSelectionCircle>(
              find.byKey(const ValueKey('favorite-select-8')),
            )
            .selected,
        isTrue,
      );
      expect(find.text('已選 1 個'), findsOneWidget);
      expect(find.text('1 個收藏移除失敗，資料仍保留。'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);

      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(find.text('移除 1 個收藏？'), findsOneWidget);
      expect(find.text('將移除「暖暮拉麵」。移除後無法復原。'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(TpAlertDialog),
          matching: find.text('移除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(secondAttempts, 2);
      expect(find.byKey(const ValueKey('favorite-card-8')), findsNothing);
    });

    testWidgets('分頁清單篩選後以讀屏即時宣告結果數', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favoritesProvider.overrideWith(
                (ref) => Stream.value(_manyFavorites()),
              ),
            ],
            child: buildApp(),
          ),
        );
        await tester.pump();

        expect(_sectionCount('最近加入 · 200 個地點'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('favorites-search-input')),
          '收藏地點 200',
        );
        await tester.pump();

        final resultCount = _sectionCount('搜尋結果 · 1 個地點');
        expect(resultCount, findsOneWidget);
        expect(
          tester.getSemantics(resultCount).flagsCollection.isLiveRegion,
          isTrue,
        );
        await tester.enterText(
          find.byKey(const ValueKey('favorites-search-input')),
          '',
        );
        await tester.pump();
        expect(_sectionCount('最近加入 · 200 個地點'), findsOneWidget);
        expect(
          tester
              .getSemantics(
                find.byKey(const ValueKey('favorites-result-summary')),
              )
              .label,
          contains('200 個地點'),
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('換頁時由分頁控制宣告目前頁碼與範圍', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favoritesProvider.overrideWith(
                (ref) => Stream.value(_manyFavorites()),
              ),
            ],
            child: buildApp(),
          ),
        );
        await tester.pump();

        final pagination = find.byKey(const ValueKey('favorites-pagination'));
        final scrollView = find.byType(CustomScrollView);
        for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
          await tester.drag(scrollView, const Offset(0, -500));
          await tester.pump();
        }
        final summary = find.byKey(const ValueKey('favorites-page-summary'));
        expect(tester.getSemantics(summary).label, contains('第 1 / 9 頁'));
        await tester.ensureVisible(
          find.byKey(const ValueKey('favorites-page-next')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('favorites-page-next')));
        await tester.pump();
        // 翻頁後回到頂端,要再捲回分頁列才讀得到摘要。
        for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
          await tester.drag(scrollView, const Offset(0, -500));
          await tester.pump();
        }

        expect(tester.getSemantics(summary).label, contains('第 2 / 9 頁'));
        expect(tester.getSemantics(summary).label, contains('顯示第 25 至 48 個'));
        expect(tester.getSemantics(summary).label, isNot(contains('個地點')));
        expect(
          tester.getSemantics(summary).flagsCollection.isLiveRegion,
          isTrue,
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('翻頁後回到清單頂端', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith(
              (ref) => Stream.value(_manyFavorites()),
            ),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      final pagination = find.byKey(const ValueKey('favorites-pagination'));
      final scrollView = find.byType(CustomScrollView);
      for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
        await tester.drag(scrollView, const Offset(0, -500));
        await tester.pump();
      }
      ScrollPosition position() =>
          tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(position().pixels, greaterThan(0));

      await tester.ensureVisible(
        find.byKey(const ValueKey('favorites-page-next')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorites-page-next')));
      await tester.pumpAndSettle();

      expect(position().pixels, 0, reason: '翻頁後內容換了一批,視線不該停在舊的捲動位置');
    });

    testWidgets('篩選零筆時宣告結果數並保留清除操作', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favoritesProvider.overrideWith(
                (ref) => Stream.value(_manyFavorites()),
              ),
            ],
            child: buildApp(),
          ),
        );
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('favorites-search-input')),
          '不存在的收藏',
        );
        await tester.pump();

        final summary = find.byKey(const ValueKey('favorites-result-summary'));
        expect(tester.getSemantics(summary).label, contains('0 個地點'));
        expect(
          tester.getSemantics(summary).flagsCollection.isLiveRegion,
          isTrue,
        );
        expect(
          find.byKey(const ValueKey('favorites-search-no-match-clear')),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('收藏達 200 筆時分頁，每頁 24 筆且篩選重置頁碼', (tester) async {
      final favorites = _manyFavorites();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesProvider.overrideWith((ref) => Stream.value(favorites)),
          ],
          child: buildApp(),
        ),
      );
      await tester.pump();

      expect(find.text('收藏地點 200'), findsOneWidget);
      expect(find.text('收藏地點 176'), findsNothing);

      final pagination = find.byKey(const ValueKey('favorites-pagination'));
      final scrollView = find.byType(CustomScrollView);
      for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
        await tester.drag(scrollView, const Offset(0, -500));
        await tester.pump();
      }
      expect(pagination, findsOneWidget);
      expect(find.text('1-24 / 200'), findsOneWidget);
      expect(find.text('第 1 / 9 頁'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('favorites-page-next')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorites-page-next')));
      await tester.pump();
      for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
        await tester.drag(scrollView, const Offset(0, -500));
        await tester.pump();
      }

      expect(find.text('25-48 / 200'), findsOneWidget);
      expect(find.text('第 2 / 9 頁'), findsOneWidget);

      await tester.fling(scrollView, const Offset(0, 5000), 10000);
      await tester.pumpAndSettle();

      final searchInput = find.byKey(const ValueKey('favorites-search-input'));
      await tester.enterText(searchInput, '收藏地點 1');
      await tester.pump();

      expect(find.text('收藏地點 1', skipOffstage: false), findsWidgets);
      for (var i = 0; i < 8 && pagination.evaluate().isEmpty; i++) {
        await tester.drag(scrollView, const Offset(0, -500));
        await tester.pump();
      }
      expect(find.text('第 1 / 5 頁'), findsOneWidget);
      expect(find.byType(PoiFavoriteCard), findsWidgets);
    });

    testWidgets('Header 新增 action → 導到 /favorites/explore', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(const []));

      final router = GoRouter(
        initialLocation: '/favorites',
        routes: [
          GoRoute(
            path: '/favorites',
            builder: (context, state) => const FavoritesScreen(),
            routes: [
              GoRoute(
                path: 'explore',
                builder: (context, state) =>
                    const Scaffold(body: Text('EXPLORE-PROBE')),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('favorites-add-action')));
      await tester.pumpAndSettle();
      expect(find.text('EXPLORE-PROBE'), findsOneWidget);
    });

    testWidgets('empty「去探索」→ 導到 /favorites/explore', (tester) async {
      final mockRepo = MockFavoritesRepository();
      when(mockRepo.watchFavorites).thenAnswer((_) => Stream.value(const []));

      final router = GoRouter(
        initialLocation: '/favorites',
        routes: [
          GoRoute(
            path: '/favorites',
            builder: (context, state) => const FavoritesScreen(),
            routes: [
              GoRoute(
                path: 'explore',
                builder: (context, state) =>
                    const Scaffold(body: Text('EXPLORE-PROBE')),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [favoritesRepositoryProvider.overrideWithValue(mockRepo)],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('favorites-empty-explore')));
      await tester.pumpAndSettle();
      expect(find.text('EXPLORE-PROBE'), findsOneWidget);
    });
  });
}
