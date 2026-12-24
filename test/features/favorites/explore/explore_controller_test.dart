import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/favorites_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/models/poi_search_result.dart';

class _MockPoiRepository extends Mock implements PoiRepository {}

class _MockFavoritesRepository extends Mock implements FavoritesRepository {}

PoiSearchResult _poi(String placeId, String name, String category) =>
    PoiSearchResult(placeId: placeId, name: name, category: category);

PoiSearchPage _page(List<PoiSearchResult> results, [String? next]) =>
    (results: results, nextPageToken: next);

ProviderContainer _container(
  _MockPoiRepository poi,
  _MockFavoritesRepository fav,
) {
  final container = ProviderContainer(
    overrides: [
      poiRepositoryProvider.overrideWithValue(poi),
      favoritesRepositoryProvider.overrideWithValue(fav),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  test('search：成功更新 results + searching=false', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
    when(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page([_poi('p1', '首里城', 'tourist_attraction')]));

    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);

    await controller.search('首里城');
    final state = container.read(exploreControllerProvider);
    expect(state.results.single.name, '首里城');
    expect(state.searching, isFalse);
  });

  group('推薦與搜尋（#771）', () {
    late _MockPoiRepository poi;
    late ProviderContainer container;
    late ExploreController controller;
    late List<(String, String?)> requests;
    late Map<(String, String?), Object> replies;

    ExploreState state() => container.read(exploreControllerProvider);
    List<String> names() => [for (final poi in state().results) poi.name];

    setUp(() {
      poi = _MockPoiRepository();
      final fav = _MockFavoritesRepository();
      when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
      requests = [];
      replies = {};
      when(
        () => poi.searchPoiPage(
          q: any(named: 'q'),
          limit: any(named: 'limit'),
          region: any(named: 'region'),
          pageToken: any(named: 'pageToken'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        final key = (
          invocation.namedArguments[#q] as String,
          invocation.namedArguments[#region] as String?,
        );
        requests.add(key);
        final reply = replies[key];
        if (reply is Future<PoiSearchPage>) return reply;
        if (reply is PoiSearchPage) return reply;
        if (reply != null) throw reply;
        return _page([_poi('${key.$1}@${key.$2}', '${key.$1}景點', 'park')]);
      });
      container = _container(poi, fav);
      controller = container.read(exploreControllerProvider.notifier);
    });

    test('打開時查一次目前地區的推薦，搜尋文字留空；再次進頁不重查', () async {
      final first = controller.open();
      final second = controller.open();
      await Future.wait([first, second]);
      await controller.open();

      expect(requests, [('東京', '全部地區')]);
      expect(names(), ['東京景點']);
      expect(state().query, '');
      expect(state().showsSearchResults, isFalse);
    });

    test('推薦跟著地區換，換回看過的地區不重查', () async {
      await controller.open();
      await controller.setRegion('沖繩');
      expect(names(), ['沖繩景點']);
      await controller.setRegion('京都');
      await controller.setRegion('沖繩');

      expect(names(), ['沖繩景點']);
      expect(requests, [('東京', '全部地區'), ('沖繩', '沖繩'), ('京都', '京都')]);
    });

    test('換地區時不留前一個地區的推薦；來回切換沿用還沒回來的查詢', () async {
      await controller.open();
      final slow = Completer<PoiSearchPage>();
      replies[('沖繩', '沖繩')] = slow.future;

      final first = controller.setRegion('沖繩');
      expect(names(), isEmpty);
      expect(state().searching, isTrue);
      await controller.setRegion('全部地區');
      expect(names(), ['東京景點']);
      expect(state().searching, isFalse);
      final again = controller.setRegion('沖繩');
      slow.complete(_page([_poi('n', '波上宮', 'shinto_shrine')]));
      await Future.wait([first, again]);

      expect(names(), ['波上宮']);
      expect(requests, hasLength(2));
    });

    test('搜尋後是搜尋結果；清除文字回到推薦且不重查', () async {
      await controller.open();
      await controller.search(' 水族館 ');
      expect(state().query, '水族館');
      expect(state().showsSearchResults, isTrue);

      await controller.clearSearch();

      expect(names(), ['東京景點']);
      expect(state().query, '');
      expect(state().showsSearchResults, isFalse);
      expect(requests, [('東京', '全部地區'), ('水族館', '全部地區')]);
    });

    test('清除文字後，還沒回來的搜尋不會蓋掉推薦', () async {
      await controller.open();
      final slow = Completer<PoiSearchPage>();
      replies[('水族館', '全部地區')] = slow.future;
      final search = controller.search('水族館');
      await controller.clearSearch();
      slow.complete(_page([_poi('a', '美麗海', 'aquarium')]));
      await search;

      expect(names(), ['東京景點']);
      expect(state().showsSearchResults, isFalse);
      expect(state().searching, isFalse);
    });

    test('搜尋中換地區不另外查詢；清除後才顯示新地區的推薦', () async {
      await controller.open();
      await controller.search('水族館');
      await controller.setRegion('沖繩');
      expect(names(), ['水族館景點']);
      expect(requests, hasLength(2));

      await controller.clearSearch();
      expect(names(), ['沖繩景點']);
      expect(requests.last, ('沖繩', '沖繩'));
      expect(requests, hasLength(3));
    });

    test('不到 2 個字不送出，說明原因並保留畫面上的結果', () async {
      await controller.open();
      await controller.search('水');

      expect(state().queryError, '至少輸入 2 個字');
      expect(names(), ['東京景點']);
      expect(requests, hasLength(1));

      controller.clearQueryError();
      expect(state().queryError, isNull);
    });

    test('搜尋失敗保留先前結果；重試只再查同一個搜尋', () async {
      await controller.open();
      replies[('水族館', '全部地區')] = Exception('x');
      await controller.search('水族館');

      expect(state().errorMessage, '請稍後再試');
      expect(names(), ['東京景點']);
      expect(state().showsSearchResults, isFalse);

      replies.clear();
      await controller.retry();
      expect(state().errorMessage, isNull);
      expect(names(), ['水族館景點']);
      expect(state().showsSearchResults, isTrue);
      expect(requests, hasLength(3));
    });

    test('推薦載入失敗後再次進頁不自動重查，按重試才查', () async {
      replies[('東京', '全部地區')] = Exception('x');
      await controller.open();
      await controller.open();
      expect(requests, hasLength(1));
      expect(state().errorMessage, isNotNull);

      replies.clear();
      await controller.retry();
      expect(names(), ['東京景點']);
      expect(requests, hasLength(2));
    });

    test('收藏失敗不當成搜尋失敗', () async {
      await controller.open();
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
      ).thenThrow(Exception('x'));

      await controller.toggleFavorite(state().results.single);

      expect(state().favoriteError, '收藏操作失敗，請稍後再試');
      expect(state().errorMessage, isNull);
      expect(requests, hasLength(1));
    });
  });

  group('載入更多（#772）', () {
    late ProviderContainer container;
    late ExploreController controller;
    late List<(String, String?, String?)> requests;
    late Map<(String, String?), Object> replies;

    ExploreState state() => container.read(exploreControllerProvider);
    List<String> ids() => [for (final poi in state().results) poi.placeId];
    PoiSearchPage page(List<String> ids, [String? next]) =>
        _page([for (final id in ids) _poi(id, id, 'park')], next);

    setUp(() {
      final poi = _MockPoiRepository();
      final fav = _MockFavoritesRepository();
      requests = [];
      replies = {
        ('東京', null): page(['a', 'b'], 't2'),
        ('東京', 't2'): page(['b', 'c', 'c'], 't3'),
        ('東京', 't3'): page(['d'], 't4'),
        ('拉麵', null): page(['r'], 'r2'),
        ('拉麵', 'r2'): page(['s']),
        ('沖繩', null): page(['o'], 'o2'),
      };
      when(
        () => poi.searchPoiPage(
          q: any(named: 'q'),
          region: any(named: 'region'),
          pageToken: any(named: 'pageToken'),
        ),
      ).thenAnswer((invocation) async {
        final q = invocation.namedArguments[#q] as String;
        final token = invocation.namedArguments[#pageToken] as String?;
        requests.add((q, invocation.namedArguments[#region] as String?, token));
        final reply = replies[(q, token)]!;
        if (reply is Future<PoiSearchPage>) return reply;
        if (reply is PoiSearchPage) return reply;
        throw reply;
      });
      container = _container(poi, fav);
      controller = container.read(exploreControllerProvider.notifier);
    });

    test('接在後面、去掉重複，最多三頁', () async {
      await controller.open();
      expect(state().hasMore, isTrue);
      await controller.loadMore();
      expect(ids(), ['a', 'b', 'c']);
      expect(state().hasMore, isTrue);
      await controller.loadMore();
      expect(ids(), ['a', 'b', 'c', 'd']);
      expect(state().hasMore, isFalse, reason: '第三頁還有 token 也不再載入');

      await controller.loadMore();
      expect(requests.map((r) => r.$3), [null, 't2', 't3']);
    });

    test('沒有下一頁就不能載入', () async {
      await controller.search('拉麵');
      await controller.loadMore();
      expect(ids(), ['r', 's']);
      expect(state().hasMore, isFalse);
      await controller.loadMore();
      expect(requests, hasLength(2));
    });

    test('載入中再按一次不重複查詢', () async {
      await controller.open();
      final slow = Completer<PoiSearchPage>();
      replies[('東京', 't2')] = slow.future;
      final first = controller.loadMore();
      final second = controller.loadMore();
      expect(state().loadingMore, isTrue);
      slow.complete(page(['c']));
      await Future.wait([first, second]);
      expect(state().loadingMore, isFalse);
      expect(ids(), ['a', 'b', 'c']);
      expect(requests, hasLength(2));
    });

    test('換關鍵字後，還沒回來的下一頁不混進來；清除文字時已經接好、不重查', () async {
      await controller.open();
      final slow = Completer<PoiSearchPage>();
      replies[('東京', 't2')] = slow.future;
      final more = controller.loadMore();
      await controller.search('拉麵');
      expect(state().loadingMore, isFalse);
      slow.complete(page(['c'], 't3'));
      await more;
      expect(ids(), ['r']);

      await controller.clearSearch();
      expect(ids(), ['a', 'b', 'c']);
      expect(requests, hasLength(3));
    });

    test('換地區後，還沒回來的下一頁不混進來', () async {
      await controller.open();
      final slow = Completer<PoiSearchPage>();
      replies[('東京', 't2')] = slow.future;
      final more = controller.loadMore();
      await controller.setRegion('沖繩');
      slow.complete(page(['c'], 't3'));
      await more;
      expect(ids(), ['o']);
    });

    test('搜尋後換地區，下一頁仍用原本搜尋的地區', () async {
      await controller.search('拉麵');
      await controller.setRegion('沖繩');
      await controller.loadMore();
      expect(requests.last, ('拉麵', '全部地區', 'r2'));
    });

    test('選了分類再載入，分類保留，只多出符合的結果', () async {
      replies[('東京', null)] = _page([
        _poi('a', 'a', 'ramen_restaurant'),
        _poi('b', 'b', 'park'),
      ], 't2');
      replies[('東京', 't2')] = _page([
        _poi('c', 'c', 'ramen_restaurant'),
        _poi('d', 'd', 'park'),
      ]);
      await controller.open();
      controller.setCategory('拉麵店');
      await controller.loadMore();
      expect(state().category, '拉麵店');
      expect(state().filteredResults.map((poi) => poi.placeId), ['a', 'c']);
    });

    test('失敗保留已有結果，重試查同一頁', () async {
      await controller.open();
      final next = replies[('東京', 't2')]!;
      replies[('東京', 't2')] = Exception('x');
      await controller.loadMore();
      expect(ids(), ['a', 'b']);
      expect(state().loadMoreError, '請稍後再試');
      expect(state().errorMessage, isNull);
      expect(state().hasMore, isTrue);

      replies[('東京', 't2')] = next;
      await controller.loadMore();
      expect(ids(), ['a', 'b', 'c']);
      expect(state().loadMoreError, isNull);
      expect(requests.map((r) => r.$3), [null, 't2', 't2']);
    });
  });

  test('fineCategories 聚合細類計數，filteredResults 精確篩選', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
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
        _poi('p3', '第二間拉麵', 'ramen_restaurant'),
        _poi('p2', '城堡', 'tourist_attraction'),
      ]),
    );
    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);
    await controller.search('沖繩');

    final categories = container.read(exploreControllerProvider).fineCategories;
    expect(categories.first, (label: '拉麵店', poiType: 'restaurant', count: 2));

    controller.setCategory('拉麵店');
    final state = container.read(exploreControllerProvider);
    expect(state.filteredResults.map((p) => p.name), ['拉麵店', '第二間拉麵']);

    controller.setCategory('all');
    expect(
      container.read(exploreControllerProvider).filteredResults,
      hasLength(3),
    );
  });

  test('新搜尋會重設先前的細分類', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
    when(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page([_poi('p1', '拉麵店', 'ramen_restaurant')]));
    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);
    await controller.search('東京');
    controller.setCategory('拉麵店');

    await controller.search('大阪');

    expect(container.read(exploreControllerProvider).category, 'all');
  });

  test('toggleFavorite：未收藏 → find-or-create + addFavorite + 重抓', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    var listCalls = 0;
    when(() => fav.fetchFavorites()).thenAnswer((_) async {
      listCalls++;
      return const [];
    });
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

    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);
    await container
        .read(exploreControllerProvider.notifier)
        .ensureSavedLoaded();

    await controller.toggleFavorite(_poi('p1', '暖暮拉麵', 'ramen_restaurant'));

    verify(
      () => poi.findOrCreatePoi(
        name: '暖暮拉麵',
        type: 'restaurant',
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        address: any(named: 'address'),
        category: 'ramen_restaurant',
        placeId: 'p1',
      ),
    ).called(1);
    verify(() => fav.addFavorite(501)).called(1);
    expect(listCalls, greaterThanOrEqualTo(2)); // 初載 + toggle 後重抓
  });

  test('toggleFavorite：名稱相同但 poiType 不一致仍視為已收藏 → 取消(delete)而非重建', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    // favorite 以 server poiType 'attraction' 儲存；search 結果 category 'aquarium'
    // 經 mapGooglePrimaryTypeToPoiType 會映射成 'activity' → 舊版 key 不一致會誤判未收藏。
    when(() => fav.fetchFavorites()).thenAnswer(
      (_) async => const [
        PoiFavorite(
          id: 7,
          userId: 'u-1',
          poiId: 501,
          favoritedAt: '2026-06-01T00:00:00Z',
          poiName: '美麗海水族館',
          poiType: 'attraction',
        ),
      ],
    );
    when(() => fav.deleteFavorite(any())).thenAnswer((_) async {});

    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);
    await controller.ensureSavedLoaded();

    final result = _poi('p9', '美麗海水族館', 'aquarium');
    expect(container.read(exploreControllerProvider).isSaved(result), isTrue);

    await controller.toggleFavorite(result);

    verify(() => fav.deleteFavorite(7)).called(1);
    verifyNever(
      () => poi.findOrCreatePoi(
        name: any(named: 'name'),
        type: any(named: 'type'),
        lat: any(named: 'lat'),
        lng: any(named: 'lng'),
        address: any(named: 'address'),
        category: any(named: 'category'),
        placeId: any(named: 'placeId'),
      ),
    );
  });

  test('search race:後發搜尋勝出,過期結果被丟棄（sequence guard）', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
    final slow = Completer<PoiSearchPage>();
    when(
      () => poi.searchPoiPage(
        q: 'AAAA',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) => slow.future);
    when(
      () => poi.searchPoiPage(
        q: 'BBBB',
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) async => _page([_poi('pb', 'B結果', 'x')]));

    final container = _container(poi, fav);
    final controller = container.read(exploreControllerProvider.notifier);

    final firstSearch = controller.search('AAAA'); // seq=1,卡在 slow.future
    await controller.search('BBBB'); // seq=2,先回 B
    expect(
      container.read(exploreControllerProvider).results.single.name,
      'B結果',
    );

    slow.complete(_page([_poi('pa', 'A結果', 'x')])); // A 回來但 seq 過期 → 丟棄
    await firstSearch;
    expect(
      container.read(exploreControllerProvider).results.single.name,
      'B結果',
    );
  });

  test('toggleFavorite 後 invalidate favoritesProvider（收藏 tab 會刷新）', () async {
    final poi = _MockPoiRepository();
    final fav = _MockFavoritesRepository();
    when(() => fav.fetchFavorites()).thenAnswer((_) async => const []);
    // favoritesProvider 走 watchFavorites（SWR）；invalidate → 重新訂閱再呼叫一次。
    var watchCalls = 0;
    when(() => fav.watchFavorites()).thenAnswer((_) {
      watchCalls++;
      return Stream.value(const []);
    });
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

    final container = _container(poi, fav);
    container.listen(favoritesProvider, (_, _) {}); // 模擬收藏 tab 正在顯示
    await container.read(favoritesProvider.future); // favoritesProvider 首抓
    final beforeToggle = watchCalls;

    await container
        .read(exploreControllerProvider.notifier)
        .toggleFavorite(_poi('p1', '店', 'ramen_restaurant'));
    await container.read(favoritesProvider.future); // 若有 invalidate → 重抓

    // favoritesProvider 因 invalidate 重抓（收藏 tab 刷新）→ watchFavorites 再被呼叫
    expect(watchCalls, greaterThan(beforeToggle));
  });
}
