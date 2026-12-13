/// 地點建議 session：建議查詢與選定後的地點詳情共用同一個 sessionToken，選定後換新。
library;

import 'dart:math';

import '../models/place_details.dart';
import '../models/place_prediction.dart';
import 'poi_repository.dart';

class PlacesAutocompleteSession {
  PlacesAutocompleteSession({
    required PoiRepository repository,
    String Function()? generateToken,
  }) : _repository = repository,
       _generateToken = generateToken ?? _randomUuidV4;

  final PoiRepository _repository;
  final String Function() _generateToken;
  String? _token;

  String get _currentToken => _token ??= _generateToken();

  /// POST /places/autocomplete，帶本 session 的 sessionToken。
  Future<List<PlacePrediction>> autocomplete(String q, {String? regionCode}) {
    return _repository.autocompletePlaces(
      q: q,
      sessionToken: _currentToken,
      regionCode: regionCode,
    );
  }

  /// GET /places/resolve，帶本 session 的 sessionToken 後結束 session。
  Future<PlaceDetails> resolve(String placeId) {
    final closingToken = _currentToken;
    _token = null;
    return _repository.resolvePlace(placeId, sessionToken: closingToken);
  }
}

String _randomUuidV4() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
