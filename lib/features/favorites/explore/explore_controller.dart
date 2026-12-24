/// 探索畫面狀態機（query/region/category/results/savedMap）。
library;

import 'package:dio/dio.dart' show DioException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show isOfflineError;
import '../../../api/favorites_repository.dart';
import '../../../api/poi_repository.dart';
import '../../../api/providers.dart';
import '../../../app/error_message.dart';
import '../../../models/poi_favorite.dart';
import '../../../models/poi_search_result.dart';
import '../../../models/poi_type.dart';
import '../favorites_providers.dart';

final poiRepositoryProvider = Provider<PoiRepository>(
  (ref) => PoiRepository(client: ref.watch(apiClientProvider)),
);

typedef ExploreCategory = ({String label, String poiType, int count});

/// 探索畫面不可變狀態。
class ExploreState {
  const ExploreState({
    this.query = '',
    this.region = kAllRegions,
    this.category = 'all',
    this.results = const [],
    this.savedMap = const {},
    this.searching = false,
    this.savingPlaceIds = const {},
    this.errorMessage,
    this.favoriteError,
    this.queryError,
    this.showsSearchResults = false,
    this.loaded = false,
    this.resultsScope,
    this.hasMore = false,
    this.loadingMore = false,
    this.loadMoreError,
  });

  /// 已送出的搜尋文字；空字串代表正在看推薦景點。
  final String query;
  final String region;
  final String category;
  final List<PoiSearchResult> results;
  final Map<String, int> savedMap; // poiName(trim) → favoriteId
  final bool searching;
  final Set<String> savingPlaceIds;

  /// 推薦或搜尋失敗的原因。
  final String? errorMessage;
  final String? favoriteError;

  /// 搜尋文字不能送出的原因。
  final String? queryError;

  /// [results] 來自搜尋；false 時是推薦景點。
  final bool showsSearchResults;

  /// 第一次推薦已經有結果或失敗；之前都算載入中。
  final bool loaded;

  /// [results] 屬於哪一次查詢；換成別的查詢時清單回到最上面。
  final Object? resultsScope;
  final bool hasMore;
  final bool loadingMore;
  final String? loadMoreError;

  /// 依搜尋結果動態聚合 Google primaryType 細分類。
  List<ExploreCategory> get fineCategories {
    final categories = <String, ({String poiType, int count, int order})>{};
    for (final poi in results) {
      final label = poiCategoryLabel(poi.category) ?? '其他';
      final existing = categories[label];
      categories[label] = (
        poiType:
            existing?.poiType ?? mapGooglePrimaryTypeToPoiType(poi.category),
        count: (existing?.count ?? 0) + 1,
        order: existing?.order ?? categories.length,
      );
    }
    final sorted = [
      for (final entry in categories.entries)
        (
          label: entry.key,
          poiType: entry.value.poiType,
          count: entry.value.count,
        ),
    ];
    sorted.sort((a, b) {
      final countOrder = b.count.compareTo(a.count);
      return countOrder != 0
          ? countOrder
          : categories[a.label]!.order.compareTo(categories[b.label]!.order);
    });
    return sorted;
  }

  String get activeCategoryLabel => category == 'all' ? '全部' : category;

  /// category client-side filter（精確比對顯示中的 Google 細分類）。
  List<PoiSearchResult> get filteredResults {
    if (category == 'all') return results;
    return results
        .where((poi) => (poiCategoryLabel(poi.category) ?? '其他') == category)
        .toList();
  }

  bool isSaved(PoiSearchResult poi) => savedMap.containsKey(_savedKey(poi));

  ExploreState copyWith({
    String? query,
    String? region,
    String? category,
    List<PoiSearchResult>? results,
    Map<String, int>? savedMap,
    bool? searching,
    Set<String>? savingPlaceIds,
    Object? errorMessage = _sentinel,
    Object? favoriteError = _sentinel,
    Object? queryError = _sentinel,
    bool? showsSearchResults,
    bool? loaded,
    Object? resultsScope,
    bool? hasMore,
    bool? loadingMore,
    Object? loadMoreError = _sentinel,
  }) {
    return ExploreState(
      query: query ?? this.query,
      region: region ?? this.region,
      category: category ?? this.category,
      results: results ?? this.results,
      savedMap: savedMap ?? this.savedMap,
      searching: searching ?? this.searching,
      savingPlaceIds: savingPlaceIds ?? this.savingPlaceIds,
      errorMessage: errorMessage == _sentinel
          ? this.errorMessage
          : errorMessage as String?,
      favoriteError: favoriteError == _sentinel
          ? this.favoriteError
          : favoriteError as String?,
      queryError: queryError == _sentinel
          ? this.queryError
          : queryError as String?,
      showsSearchResults: showsSearchResults ?? this.showsSearchResults,
      loaded: loaded ?? this.loaded,
      resultsScope: resultsScope ?? this.resultsScope,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreError: loadMoreError == _sentinel
          ? this.loadMoreError
          : loadMoreError as String?,
    );
  }

  static const _sentinel = Object();
}

// 收藏比對只用「名稱」作 key:search result 帶 Google category、favorite 帶
// server 正規化後的 poiType,兩者經 mapGooglePrimaryTypeToPoiType 後可能不一致
//（find-or-create 命中既有 POI 時 type 不重算）→ 用名稱單一來源避免取消收藏失效。
String _savedKey(PoiSearchResult poi) => poi.name.trim();

const kAllRegions = '全部地區';
const _searchFailed = '請稍後再試';
const _offline = '目前無法連線，請檢查網路後再試';

/// 每一頁都是一次計費查詢，上限與 Web 相同。
const _maxPages = 3;

typedef _Scope = ({String query, String region});
typedef _Found = ({
  List<PoiSearchResult> results,
  String? nextPageToken,
  int pages,
});

bool _hasMore(_Found found) =>
    found.nextPageToken != null && found.pages < _maxPages;

String _reasonOf(Exception error) =>
    error is DioException && isOfflineError(error)
    ? _offline
    : userFacingApiError(error, fallback: _searchFailed);

class ExploreController extends Notifier<ExploreState> {
  int _requestSeq = 0;
  bool _opened = false;

  /// 地點查詢按次計費：同一個地區與關鍵字在這次使用中只查一次。
  final _found = <_Scope, _Found>{};
  final _pending = <_Scope, Future<PoiSearchPage>>{};
  final _loadingMore = <_Scope>{};

  @override
  ExploreState build() => const ExploreState();

  PoiRepository get _poi => ref.read(poiRepositoryProvider);
  FavoritesRepository get _fav => ref.read(favoritesRepositoryProvider);

  /// 載入已收藏 map（進頁呼叫一次）。
  Future<void> ensureSavedLoaded() async {
    try {
      final favorites = await _fav.fetchFavorites();
      state = state.copyWith(savedMap: _buildSavedMap(favorites));
    } on Exception {
      // 收藏 map 載入失敗不阻擋搜尋
    }
  }

  void setCategory(String category) =>
      state = state.copyWith(category: category);

  /// 進頁時顯示目前地區的推薦；已經載入過就維持原本的畫面。
  Future<void> open() async {
    if (_opened) return;
    _opened = true;
    await _showRecommendations();
  }

  /// 看推薦時換成新地區的推薦；搜尋中只記下地區，下次送出才套用（與 Web 相同）。
  Future<void> setRegion(String region) async {
    if (region == state.region) return;
    state = state.copyWith(region: region);
    if (state.query.isEmpty) await _showRecommendations();
  }

  Future<void> search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.length < 2) {
      state = state.copyWith(queryError: '至少輸入 2 個字');
      return;
    }
    state = state.copyWith(query: query, queryError: null);
    await _show((query: query, region: state.region));
  }

  /// 清空文字＝結束搜尋，回到推薦。
  Future<void> clearSearch() async {
    clearQueryError();
    if (state.query.isNotEmpty) await _showRecommendations();
  }

  void clearQueryError() {
    if (state.queryError != null) state = state.copyWith(queryError: null);
  }

  Future<void> retry() =>
      state.query.isEmpty ? _showRecommendations() : search(state.query);

  Future<void> _showRecommendations() {
    final region = state.region;
    state = state.copyWith(
      query: '',
      category: 'all',
      results: const [],
      showsSearchResults: false,
    );
    return _show((
      query: region == kAllRegions ? '東京' : region,
      region: region,
    ));
  }

  Future<void> _show(_Scope scope) async {
    final seq = ++_requestSeq;
    final isSearch = state.query.isNotEmpty;
    void apply(_Found found) => state = state.copyWith(
      category: 'all',
      results: found.results,
      resultsScope: scope,
      hasMore: _hasMore(found),
      loadingMore: _loadingMore.contains(scope),
      loadMoreError: null,
      showsSearchResults: isSearch,
      loaded: true,
      searching: false,
      errorMessage: null,
    );
    if (_found[scope] case final found?) {
      apply(found);
      return;
    }
    state = state.copyWith(searching: true, errorMessage: null);
    try {
      final page = await (_pending[scope] ??= _poi.searchPoiPage(
        q: scope.query,
        region: scope.region,
      ));
      final found = _found[scope] ??= (
        results: page.results,
        nextPageToken: page.nextPageToken,
        pages: 1,
      );
      if (seq == _requestSeq) apply(found);
    } on Exception catch (error) {
      if (seq != _requestSeq) return;
      state = state.copyWith(
        searching: false,
        loaded: true,
        errorMessage: _reasonOf(error),
      );
    } finally {
      _pending.remove(scope);
    }
  }

  /// 載入目前結果的下一頁，接在後面；沿用這批結果的關鍵字與地區。
  Future<void> loadMore() async {
    final scope = state.resultsScope;
    if (scope is! _Scope || state.searching || !state.hasMore) return;
    final before = _found[scope]!;
    if (!_loadingMore.add(scope)) return;
    state = state.copyWith(loadingMore: true, loadMoreError: null);
    String? failure;
    try {
      final page = await _poi.searchPoiPage(
        q: scope.query,
        region: scope.region,
        pageToken: before.nextPageToken,
      );
      final seen = {for (final poi in before.results) poi.placeId};
      _found[scope] = (
        results: [
          ...before.results,
          for (final poi in page.results)
            if (seen.add(poi.placeId)) poi,
        ],
        nextPageToken: page.nextPageToken,
        pages: before.pages + 1,
      );
    } on Exception catch (error) {
      failure = _reasonOf(error);
    }
    _loadingMore.remove(scope);
    if (state.resultsScope != scope || state.results.isEmpty) return;
    final found = _found[scope]!;
    state = state.copyWith(
      results: found.results,
      hasMore: _hasMore(found),
      loadingMore: false,
      loadMoreError: failure,
    );
  }

  /// heart toggle:未收藏→find-or-create+addFavorite;已收藏→removeFavorite。
  Future<void> toggleFavorite(PoiSearchResult poi) async {
    if (state.savingPlaceIds.contains(poi.placeId)) return;
    state = state.copyWith(
      savingPlaceIds: {...state.savingPlaceIds, poi.placeId},
      favoriteError: null,
    );
    try {
      final key = _savedKey(poi);
      final existingId = state.savedMap[key];
      if (existingId != null) {
        await _fav.deleteFavorite(existingId);
      } else {
        final poiId = await _poi.findOrCreatePoi(
          name: poi.name,
          type: mapGooglePrimaryTypeToPoiType(poi.category),
          lat: poi.lat,
          lng: poi.lng,
          address: poi.address,
          category: poi.category,
          placeId: poi.placeId,
        );
        await _fav.addFavorite(poiId);
      }
      final favorites = await _fav.fetchFavorites();
      state = state.copyWith(savedMap: _buildSavedMap(favorites));
      ref.invalidate(favoritesProvider);
    } on Exception {
      state = state.copyWith(favoriteError: '收藏操作失敗，請稍後再試');
    } finally {
      state = state.copyWith(
        savingPlaceIds: {...state.savingPlaceIds}..remove(poi.placeId),
      );
    }
  }

  static Map<String, int> _buildSavedMap(List<PoiFavorite> favorites) {
    return {
      for (final f in favorites)
        if (f.poiName != null) f.poiName!.trim(): f.id,
    };
  }
}

final exploreControllerProvider =
    NotifierProvider<ExploreController, ExploreState>(ExploreController.new);
