import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/places_autocomplete_session.dart';
import 'package:tripline/api/poi_repository.dart';

void main() {
  late DioAdapter dioAdapter;
  late List<RequestOptions> recordedRequests;
  late PlacesAutocompleteSession session;

  setUp(() {
    final dio = Dio();
    dioAdapter = DioAdapter(
      dio: dio,
      matcher: const UrlRequestMatcher(matchMethod: true),
    );
    recordedRequests = [];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          recordedRequests.add(options);
          handler.next(options);
        },
      ),
    );
    dioAdapter
      ..onPost(
        '/places/autocomplete',
        (server) => server.reply(200, {'predictions': []}),
      )
      ..onGet(
        '/places/resolve',
        (server) => server.reply(200, {'placeId': 'p1', 'name': '首里城'}),
      );
    final tokens = ['session-1', 'session-2'].iterator;
    session = PlacesAutocompleteSession(
      repository: PoiRepository(client: ApiClient(dio: dio)),
      generateToken: () => (tokens..moveNext()).current,
    );
  });

  String? sentToken(RequestOptions request) => request.method == 'GET'
      ? request.queryParameters['sessionToken'] as String?
      : (request.data as Map<String, dynamic>)['sessionToken'] as String?;

  test('同一次輸入的建議查詢與選定後的地點詳情共用同一個 sessionToken', () async {
    await session.autocomplete('首');
    await session.autocomplete('首里', regionCode: 'JP');
    await session.resolve('p1');

    expect(recordedRequests.map(sentToken), [
      'session-1',
      'session-1',
      'session-1',
    ]);
    expect(recordedRequests.last.queryParameters['placeId'], 'p1');
  });

  test('選完地點後的下一次建議查詢開新的 sessionToken', () async {
    await session.autocomplete('首里');
    await session.resolve('p1');
    await session.autocomplete('美麗海');
    await session.resolve('p1');

    expect(recordedRequests.map(sentToken), [
      'session-1',
      'session-1',
      'session-2',
      'session-2',
    ]);
  });
}
