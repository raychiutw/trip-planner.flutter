import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';
import 'package:tripline/api/trip_repository.dart';

import 'sync_simulation.dart';

/// 把 [SyncSimulation] 的伺服器接到 [ApiClient]，讓測試走真的 repository 與引擎。
class TripServer implements HttpClientAdapter {
  TripServer(this.subject) {
    client = ApiClient(dio: Dio()..httpClientAdapter = this, cacheStore: cache);
    repo = TripRepository(client: client);
  }

  final Subject subject;
  late final SyncSimulation server = SyncSimulation(subject);
  final CacheStore cache = InMemoryCacheStore();
  final List<String> requests = [];
  late final ApiClient client;
  late final TripRepository repo;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final query = options.queryParameters;
    final path = options.uri.path.replaceFirst('/api', '');
    requests.add(
      [
        options.method,
        path,
        if (options.method == 'DELETE') query['expectedVersion'],
      ].join(' '),
    );
    try {
      return _json(
        200,
        await server.send(
          options.method,
          path,
          body: options.data,
          query: options.method == 'DELETE' && query.isNotEmpty
              ? {'expectedVersion': int.parse('${query['expectedVersion']}')}
              : null,
        ),
      );
    } on ApiError catch (e) {
      return _json(e.status, e.payload);
    } on OfflineSendFailure {
      throw DioException.connectionError(requestOptions: options, reason: '離線');
    }
  }

  ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
