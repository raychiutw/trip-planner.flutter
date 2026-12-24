/// POI 搜尋與建立 repository（`/api/poi-search`、`/api/pois/find-or-create`）。
library;

import 'package:dio/dio.dart';

import '../models/place_details.dart';
import '../models/place_prediction.dart';
import '../models/poi_enrichment.dart';
import '../models/poi_search_result.dart';
import 'api_client.dart';

typedef PoiSearchPage = ({
  List<PoiSearchResult> results,
  String? nextPageToken,
});

class PoiRepository {
  PoiRepository({required ApiClient client}) : _client = client;

  final ApiClient _client;

  /// GET /poi-search?q=&limit=&region=（region「全部地區」/null/空 則省略）。
  Future<List<PoiSearchResult>> searchPois({
    required String q,
    int limit = 20,
    String? region,
    CancelToken? cancelToken,
  }) async => (await searchPoiPage(
    q: q,
    limit: limit,
    region: region,
    cancelToken: cancelToken,
  )).results;

  /// 同 [searchPois]，另外回傳下一頁的 token；帶 [pageToken] 就載那一頁。
  Future<PoiSearchPage> searchPoiPage({
    required String q,
    int limit = 20,
    String? region,
    String? pageToken,
    CancelToken? cancelToken,
  }) async {
    final query = <String, dynamic>{'q': q, 'limit': '$limit'};
    final trimmedRegion = region?.trim();
    if (trimmedRegion != null &&
        trimmedRegion.isNotEmpty &&
        trimmedRegion != '全部地區') {
      query['region'] = trimmedRegion;
    }
    if (pageToken != null) query['pageToken'] = pageToken;
    final responseBody = await _client.get(
      '/poi-search',
      query: query,
      cancelToken: cancelToken,
    );
    final json = responseBody as Map<String, dynamic>;
    return (
      results: [
        for (final poiJson in json['results'] as List<dynamic>? ?? const [])
          PoiSearchResult.fromJson(poiJson as Map<String, dynamic>),
      ],
      nextPageToken: json['nextPageToken'] as String?,
    );
  }

  /// POST /places/autocomplete（body: q/sessionToken/regionCode）→ predictions。
  Future<List<PlacePrediction>> autocompletePlaces({
    required String q,
    required String sessionToken,
    String? regionCode,
  }) async {
    final body = <String, dynamic>{
      'q': q.trim(),
      'sessionToken': sessionToken.trim(),
    };
    final trimmedRegion = regionCode?.trim();
    if (trimmedRegion != null && trimmedRegion.isNotEmpty) {
      body['regionCode'] = trimmedRegion;
    }
    final responseBody = await _client.post('/places/autocomplete', body: body);
    final predictions =
        (responseBody as Map<String, dynamic>)['predictions']
            as List<dynamic>? ??
        const [];
    return predictions
        .map(
          (predictionJson) =>
              PlacePrediction.fromJson(predictionJson as Map<String, dynamic>),
        )
        .toList();
  }

  /// GET /places/resolve?placeId=&sessionToken=（sessionToken 空白則省略）→ Place Details enrichment data.
  Future<PlaceDetails> resolvePlace(
    String placeId, {
    String? sessionToken,
  }) async {
    final query = <String, dynamic>{'placeId': placeId.trim()};
    final trimmedToken = sessionToken?.trim();
    if (trimmedToken != null && trimmedToken.isNotEmpty) {
      query['sessionToken'] = trimmedToken;
    }
    final responseBody = await _client.get('/places/resolve', query: query);
    return PlaceDetails.fromJson(responseBody as Map<String, dynamic>);
  }

  /// POST /pois/:id/enrich?tripId=... → refreshed POI status/details summary.
  Future<PoiEnrichmentResult> enrichPoi({
    required int poiId,
    String? tripId,
  }) async {
    final query = <String, dynamic>{};
    final trimmedTripId = tripId?.trim();
    if (trimmedTripId != null && trimmedTripId.isNotEmpty) {
      query['tripId'] = trimmedTripId;
    }
    final responseBody = await _client.post(
      '/pois/$poiId/enrich',
      query: query.isEmpty ? null : query,
    );
    return PoiEnrichmentResult.fromJson(responseBody as Map<String, dynamic>);
  }

  /// POST /pois/find-or-create（body 全 snake_case）→ 後端 pois PK。
  /// `type` 須先過 mapGooglePrimaryTypeToPoiType,否則後端 503。
  Future<int> findOrCreatePoi({
    required String name,
    required String type,
    double? lat,
    double? lng,
    String? address,
    String? category,
    String source = 'user-explore',
    String? placeId,
  }) async {
    final responseBody = await _client.post(
      '/pois/find-or-create',
      body: {
        'name': name,
        'type': type,
        'lat': lat,
        'lng': lng,
        'address': address,
        'category': category,
        'source': source,
        'place_id': placeId,
      },
    );
    return ((responseBody as Map<String, dynamic>)['id'] as num).toInt();
  }
}
