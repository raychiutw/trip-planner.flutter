/// dio 封裝：Bearer 認證、錯誤轉換、暫時性失敗 retry、204 處理。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import 'api_error.dart';
import 'cache_read_policy.dart';
import 'cache/cache_keys.dart';
import 'cache/cache_owner.dart';
import 'cache/cache_store.dart';
import 'cache/expense_offline_ops.dart';
import 'cache/offline_op.dart';
import 'cache/offline_sync_engine.dart';
import 'cache/saved_edits.dart' show NotAdopted;
import 'cache/trip_offline_ops.dart';
import 'dpop/dpop_clock.dart';
import 'dpop/dpop_proof.dart';
import 'dpop/proof_key.dart';
import 'retry_policy.dart' as retry;

export 'cache/offline_sync_engine.dart' show FlushResult;
export 'cache/saved_edits.dart' show NotAdopted;

/// 本 build 連線的 API origin。預設新 api 的正式站，可用
/// --dart-define=TRIPLINE_API_ORIGIN 覆寫（本機開發指向本機後端、回切舊入口）。
/// 決定 base URL（`origin/api`）。
const String kTriplineOrigin = String.fromEnvironment(
  'TRIPLINE_API_ORIGIN',
  defaultValue: 'https://trip-planner-api-production.lean-lean.workers.dev',
);

/// 網頁版（分享頁、隱私頁）的 origin。與 API origin 分開：分享連結是給旅伴在
/// 瀏覽器開的網頁網址，不能用 API 的網域組。要與 App Link／Universal Link
/// 宣告的網域一致（見 `share_link_configuration_test`）。
const String kTriplineWebOrigin = String.fromEnvironment(
  'TRIPLINE_WEB_ORIGIN',
  defaultValue: 'https://trip-planner-dby.pages.dev',
);

/// 高基數 GET 的永續快取容量上限（path prefix → 最多保留幾筆）。
///
/// 這兩條路徑每個 query 都是新 key，且沒有任何 mutation 會 evict 它們 —— 快取
/// 只增不減，沒有上限就會無界成長。其他路徑靠 `evictionPrefixesFor` 在 mutation
/// 後失效，天生有界，不需要上限。
///
/// 100 對齊 web 版 `useRoute.ts` 的 IndexedDB LRU 容量。
const Map<String, int> kCacheCapacityByPathPrefix = {
  '/poi-search': 100,
  '/route': 100,
};

/// 連線層錯誤可回退快取；有 HTTP 回應的錯誤不可回退。
bool isOfflineError(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return true;
    default:
      return e.type == DioExceptionType.unknown && e.response == null;
  }
}

/// 提供 Bearer access token 與 refresh 能力。
/// 注入 ApiClient 後,有 token 就帶 `Authorization: Bearer`;null/無 token → 不帶認證。
abstract class BearerTokenSource {
  Future<String?> accessToken();

  /// 嘗試用 refresh token 換新 access token;成功(有新 token 可用)回 true。
  Future<bool> refresh();
}

/// token 被綁定到金鑰（DPoP，ADR-0015）時，提供簽 proof 的金鑰；沒綁定回 null，
/// [ApiClient] 就維持 Bearer。與 [BearerTokenSource] 分開，沒有金鑰概念的來源不必實作。
abstract interface class DpopKeyProvider {
  Future<ProofKey?> proofKey();
}

/// 能分辨登入身分是否換過的憑證來源。
abstract interface class LoginSession {
  /// 每次登入、登出或密封都會變。
  int get loginSession;
}

/// Tripline API client，base = `<origin>/api`。
class ApiClient {
  ApiClient({
    Dio? dio,
    String origin = kTriplineOrigin,
    BearerTokenSource? bearerSource,
    CacheStore? cacheStore,
    Map<String, int> cacheCapacityByPathPrefix = kCacheCapacityByPathPrefix,
    DpopClock? clock,
  }) : _bearerSource = bearerSource,
       _clock = clock ?? DpopClock(),
       _cacheStore = cacheStore,
       _cacheCapacityByPathPrefix = cacheCapacityByPathPrefix,
       _dio = dio ?? Dio() {
    _dio.options.baseUrl = '$origin/api';
    // 全收所有 status code，由 _send 自行判斷丟 ApiError
    _dio.options.validateStatus = (_) => true;
  }

  final BearerTokenSource? _bearerSource;
  final CacheStore? _cacheStore;
  final Map<String, int> _cacheCapacityByPathPrefix;
  final Dio _dio;

  /// 由 400 `invalid_dpop_proof` 的 `Date` 標頭校正，與 token 端點共用。
  final DpopClock _clock;

  late final OfflineSyncEngine? _offline = _cacheStore == null
      ? null
      : OfflineSyncEngine(
          send: _sendForOffline,
          store: _cacheStore,
          registry: OfflineOpRegistry([
            ...TripOfflineOps.specs,
            ...ExpenseOfflineOps.specs,
          ]),
        );

  Future<Object?> _sendForOffline(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
  }) async {
    final login = _login;
    final isOwner = await CacheOwner.isConfirmed(_cacheStore!);
    if (!isOwner || login != _login) throw _loginChanged;
    try {
      return await _send(
        method,
        path,
        body: body,
        query: query,
        policy: CacheReadPolicy.noStore,
        evictMutationCache: false,
      );
    } on DioException catch (e, stackTrace) {
      throw OfflineSendFailure(
        cause: e,
        stackTrace: stackTrace,
        isOffline: isOfflineError(e),
      );
    }
  }

  String get baseUrl => _dio.options.baseUrl;

  /// 新寫入排在 idle queue 後時通知同步層；由同步層統一處理結果、錯誤與 provider refresh。
  Stream<void> get queueFlushRequests =>
      _offline?.queueFlushRequests ?? const Stream<void>.empty();

  /// 較早的輸入因後來的存檔而沒有採用時發出。
  Stream<NotAdopted> get notAdopted =>
      _offline?.notAdopted ?? const Stream<NotAdopted>.empty();

  Future<dynamic> sendMutation(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    OfflineOp? optimistic,
  }) {
    final offline = _offline;
    if (offline == null || optimistic == null) {
      return _send(method, path, body: body, query: query);
    }
    return offline.sendMutation(
      method,
      path,
      body: body,
      query: query,
      optimistic: optimistic,
    );
  }

  /// 離線新增的 [id] 存好後，換成伺服器給的編號；其他編號原樣回傳。
  int currentId(int id) => _offline?.currentId(id) ?? id;

  Future<FlushResult> flushQueue() =>
      _offline?.flushQueue() ?? Future.value(FlushResult.empty);

  /// 用離線版本；內容已和 [c] 不同時不套用並回傳 false。
  Future<bool> resolveConflictKeepOurs(ConflictRecord c) =>
      _offline!.resolveConflictKeepOurs(c);

  /// 放棄這次的離線改動；內容已和 [c] 不同時不套用並回傳 false。
  Future<bool> resolveConflictKeepTheirs(ConflictRecord c) =>
      _offline!.resolveConflictKeepTheirs(c);

  /// 衝突的欄位用對方的，其餘照樣送出；內容已和 [c] 不同時不套用並回傳 false。
  Future<bool> resolveConflictMergeTheirs(ConflictRecord c) =>
      _offline!.resolveConflictMergeTheirs(c);

  /// 修正後另外存好了，移除 [c] 裡看過的內容。
  Future<void> resolveConflictFixed(ConflictRecord c) =>
      _offline!.resolveConflictFixed(c);

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
    CacheReadPolicy policy = CacheReadPolicy.cached,
  }) => _send(
    'GET',
    path,
    query: query,
    cancelToken: cancelToken,
    policy: policy,
  );

  Future<dynamic> head(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) => _send('HEAD', path, query: query, cancelToken: cancelToken);

  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
  }) => _send('POST', path, body: body, query: query);

  Future<dynamic> put(String path, {Object? body}) =>
      _send('PUT', path, body: body);

  Future<dynamic> patch(String path, {Object? body}) =>
      _send('PATCH', path, body: body);

  /// [resend] 為 false 時（body 帶密碼）任何情況都不自動重送；401 仍會先換 token。
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool resend = true,
  }) async {
    final generation = _cacheStore?.generation;
    final result = await _send(
      'DELETE',
      path,
      body: body,
      query: query,
      resend: resend,
    );
    await _offline?.rowDeleted(
      _offline.currentPath(path),
      generation: generation!,
    );
    return result;
  }

  /// SWR 讀取:先 emit 本機快取(stale),再抓網路;fresh 到達後套用尚未 flush 的
  /// 樂觀 patch(維持「快取 = server 真相 + pending patch」不變式)再 emit。
  /// 離線且已 emit 過 stale → 收斂不報錯;離線且無快取 → emit error。
  Stream<dynamic> getStream(String path, {Map<String, dynamic>? query}) async* {
    final store = _cacheStore;
    final key = cacheKeyFor('GET', path, query);
    final generation = store?.generation;
    var yieldedStale = false;
    if (store != null) {
      final stale = await _offline!.readStale(key);
      if (stale != null) {
        yield stale.data;
        yieldedStale = true;
      }
    }
    try {
      // 網路 leg 不走 get() 的離線回退(回退已由上面的 stale 處理),才能把 fresh
      // 當「server 真相」套 pending patch,不會對已 patch 的快取重複套用。
      final fresh = await _send(
        'GET',
        path,
        query: query,
        policy: CacheReadPolicy.noStore,
      );
      if (store == null) {
        yield fresh;
      } else {
        final patched = await _offline!.reconcileFresh(
          key,
          fresh,
          generation: generation,
        );
        if (patched != null && !(patched is String && patched.isEmpty)) {
          final capacity = _capacityFor(path);
          if (capacity != null) {
            await store.enforceCapacity('GET ${capacity.key}', capacity.value);
          }
        }
        yield patched;
      }
    } on DioException catch (e) {
      // 離線且已顯示 stale → 收斂;否則(無快取可顯示)讓 stream emit error。
      if (!isOfflineError(e) || !yieldedStale) rethrow;
    }
  }

  /// Authenticated streaming GET for text-based long-lived responses such as
  /// `text/event-stream`. This intentionally bypasses cache/SWR handling.
  Stream<String> getTextStream(
    String path, {
    Map<String, dynamic>? query,
    Map<String, String>? headers,
    CancelToken? cancelToken,
  }) => _getTextStream(
    path,
    query: query,
    extraHeaders: headers,
    cancelToken: cancelToken,
  );

  /// 解析 Retry-After；保留既有呼叫入口。
  static int parseRetryAfterSeconds(String? headerValue) =>
      retry.parseRetryAfterSeconds(headerValue);

  static bool _isEdgeBlockPage(Response<dynamic> response) {
    final statusCode = response.statusCode ?? 0;
    return statusCode >= 200 &&
        statusCode < 300 &&
        statusCode != 204 &&
        (response.headers
                .value(Headers.contentTypeHeader)
                ?.toLowerCase()
                .contains('text/html') ??
            false);
  }

  static ApiError _upstreamUnavailable(int statusCode) => ApiError(
    status: statusCode,
    code: 'SYS_UPSTREAM_UNAVAILABLE',
    message: '伺服器暫時無法回應，請稍後重試',
  );

  static void _throwIfFailed(
    Response<dynamic> response, {
    bool preserveRetryAfter = false,
  }) {
    final statusCode = response.statusCode ?? 0;
    if (_isEdgeBlockPage(response)) throw _upstreamUnavailable(statusCode);
    if (statusCode < 200 || statusCode >= 300) {
      throw ApiError.fromResponse(
        statusCode,
        response.data,
        retryAfterSeconds: preserveRetryAfter
            ? int.tryParse(response.headers.value('retry-after') ?? '')
            : null,
      );
    }
  }

  int? get _login => switch (_bearerSource) {
    final LoginSession source => source.loginSession,
    _ => null,
  };

  static const _loginChanged = ApiError(
    status: 401,
    code: 'AUTH_REQUIRED',
    message: '登入狀態已變更，這次的請求沒有送出。',
  );

  /// 只有還是 [login] 那次登入時才重送；換了人就不能用新身分重送前一個人的請求。
  Future<retry.RetryDecision> _retryDecision(
    Response<dynamic> response, {
    required int? login,
    required bool useBearer,
    required bool retryableMethod,
    required bool isRetryAttempt,
    CancelToken? cancelToken,
  }) async {
    final decision = retry.decideRetry(
      statusCode: response.statusCode ?? 0,
      retryAfterHeader: response.headers.value('retry-after'),
      isEdgeBlockPage: _isEdgeBlockPage(response),
      useBearer: useBearer,
      retryableMethod: retryableMethod,
      isRetryAttempt: isRetryAttempt,
    );
    switch (decision) {
      case retry.RetryAfterWait(:final seconds):
        await _waitForRetry(seconds, cancelToken);
        return login == _login ? decision : const retry.NoRetry();
      case retry.RetryAfterRefresh():
        final source = _bearerSource;
        return source != null &&
                login == _login &&
                await source.refresh() &&
                login == _login
            ? decision
            : const retry.NoRetry();
      case retry.NoRetry():
        return decision;
    }
  }

  static Future<void> _waitForRetry(
    int seconds,
    CancelToken? cancelToken,
  ) async {
    final initialError = cancelToken?.cancelError;
    if (initialError != null) throw initialError;
    if (seconds <= 0) return;
    final delay = Future<void>.delayed(Duration(seconds: seconds));
    if (cancelToken == null) return delay;
    await Future.any<void>([delay, cancelToken.whenCancel.then<void>((_) {})]);
    final cancelError = cancelToken.cancelError;
    if (cancelError != null) throw cancelError;
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    CancelToken? cancelToken,
    bool isRetryAttempt = false,
    bool resend = true,
    CacheReadPolicy policy = CacheReadPolicy.cached,
    bool evictMutationCache = true,
  }) async {
    path = _offline?.currentPath(path) ?? path;
    final generation = _cacheStore?.generation;
    final login = _login;
    final auth = await _authHeadersFor(method, path);
    if (login != _login) throw _loginChanged;

    final Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        path,
        queryParameters: query,
        data: body,
        options: Options(method: method, headers: auth.headers),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      // 連線層失敗(離線/逾時):GET 嘗試回退本機快取(getStream 的網路 leg 關閉此回退)
      final store = _cacheStore;
      if (policy.readsCache &&
          method == 'GET' &&
          store != null &&
          isOfflineError(e) &&
          await CacheOwner.isConfirmed(store)) {
        final cached = await store.readResponse(
          cacheKeyFor('GET', path, query),
        );
        if (cached != null) return cached.data;
      }
      rethrow;
    }

    if (!isRetryAttempt &&
        auth.useDpop &&
        _adoptServerClock(response) &&
        resend &&
        login == _login) {
      return _send(
        method,
        path,
        query: query,
        body: body,
        cancelToken: cancelToken,
        isRetryAttempt: true,
        policy: policy,
        evictMutationCache: evictMutationCache,
      );
    }
    final decision = await _retryDecision(
      response,
      login: login,
      useBearer: auth.useBearer,
      retryableMethod: method == 'GET' || method == 'HEAD',
      isRetryAttempt: isRetryAttempt,
      cancelToken: cancelToken,
    );
    if (decision is! retry.NoRetry && resend) {
      return _send(
        method,
        path,
        query: query,
        body: body,
        cancelToken: cancelToken,
        isRetryAttempt: true,
        policy: policy,
        evictMutationCache: evictMutationCache,
      );
    }
    // 不會再重送的失敗保留 Retry-After（註冊等 429 要告訴使用者等多久）。
    _throwIfFailed(response, preserveRetryAfter: true);
    final statusCode = response.statusCode ?? 0;
    if (statusCode == 204) {
      if (evictMutationCache) {
        await _evictForMutation(method, path, body, generation);
      }
      return null;
    }
    final responseData = response.data;
    final isEmpty =
        responseData == null ||
        (responseData is String && responseData.isEmpty);
    if (method == 'GET') {
      if (policy.writesCache && !isEmpty) {
        final store = _cacheStore;
        if (store != null && store.generation == generation) {
          await store.writeResponse(
            cacheKeyFor('GET', path, query),
            responseData,
          );
          // 高基數 GET(POI 搜尋、路線)沒有 mutation 會 evict 它們,只增不減 →
          // 每次寫入後就地修剪,不讓它無界成長。
          final capacity = _capacityFor(path);
          if (capacity != null) {
            await store.enforceCapacity('GET ${capacity.key}', capacity.value);
          }
        }
      }
    } else {
      if (evictMutationCache) {
        await _evictForMutation(method, path, body, generation);
      }
    }
    return isEmpty ? null : responseData;
  }

  Stream<String> _getTextStream(
    String path, {
    Map<String, dynamic>? query,
    Map<String, String>? extraHeaders,
    CancelToken? cancelToken,
    bool isRetryAttempt = false,
  }) async* {
    final login = _login;
    final auth = await _authHeadersFor('GET', path);
    if (login != _login) throw _loginChanged;
    final response = await _dio.request<ResponseBody>(
      path,
      queryParameters: query,
      options: Options(
        method: 'GET',
        responseType: ResponseType.stream,
        headers: {
          ...?extraHeaders,
          ...auth.headers,
          Headers.acceptHeader: 'text/event-stream',
        },
      ),
      cancelToken: cancelToken,
    );

    // 等待 Retry-After 前先釋放非事件流的回應，避免連線佔住最長 30 秒。
    var drained = false;
    if (!isRetryAttempt &&
        ((response.statusCode ?? 0) == 429 || _isEdgeBlockPage(response))) {
      await response.data?.stream.drain<void>();
      drained = true;
    }
    final decision = await _retryDecision(
      response,
      login: login,
      useBearer: auth.useBearer,
      retryableMethod: true,
      isRetryAttempt: isRetryAttempt,
      cancelToken: cancelToken,
    );
    if (decision is! retry.NoRetry) {
      if (!drained) await response.data?.stream.drain<void>();
      if (login != _login) throw _loginChanged;
      yield* _getTextStream(
        path,
        query: query,
        extraHeaders: extraHeaders,
        cancelToken: cancelToken,
        isRetryAttempt: true,
      );
      return;
    }
    final statusCode = response.statusCode ?? 0;
    if (statusCode < 200 || statusCode >= 300) {
      final body = await _decodeStreamBody(response.data);
      throw ApiError.fromResponse(statusCode, body);
    }
    if (_isEdgeBlockPage(response)) {
      await response.data?.stream.drain<void>();
      throw _upstreamUnavailable(statusCode);
    }

    final body = response.data;
    if (body == null) return;
    yield* body.stream.cast<List<int>>().transform(utf8.decoder);
  }

  Future<Object?> _decodeStreamBody(ResponseBody? body) async {
    final text =
        await body?.stream.cast<List<int>>().transform(utf8.decoder).join() ??
        '';
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  /// 命中 [_cacheCapacityByPathPrefix] 的 path → 回傳該前綴的快取上限。
  MapEntry<String, int>? _capacityFor(String path) {
    for (final entry in _cacheCapacityByPathPrefix.entries) {
      if (path.startsWith(entry.key)) return entry;
    }
    return null;
  }

  /// 有 access token 就帶 `Authorization`,沒有就不帶任何認證(ADR-0014 取代
  /// cookie 與 `Origin`)。token 綁定金鑰時用 `DPoP` scheme 並**每個請求重新簽**
  /// proof（ADR-0015）；`useBearer` 在兩種 scheme 下都表示「有帶 token」。
  Future<({Map<String, dynamic> headers, bool useBearer, bool useDpop})>
  _authHeadersFor(String method, String path) async {
    final requestHeaders = <String, dynamic>{};
    final token = await _bearerSource?.accessToken();
    final hasToken = token != null && token.isNotEmpty;
    if (!hasToken) {
      return (headers: requestHeaders, useBearer: false, useDpop: false);
    }
    final Object? source = _bearerSource;
    final key = source is DpopKeyProvider ? await source.proofKey() : null;
    if (key == null) {
      requestHeaders['Authorization'] = 'Bearer $token';
      return (headers: requestHeaders, useBearer: true, useDpop: false);
    }
    requestHeaders['Authorization'] = 'DPoP $token';
    requestHeaders['DPoP'] = await buildDpopProof(
      key: key,
      method: method,
      url: Uri.parse('${_dio.options.baseUrl}$path'),
      accessToken: token,
      now: _clock.now(),
    );
    return (headers: requestHeaders, useBearer: true, useDpop: true);
  }

  /// 400 `invalid_dpop_proof` 且回應有可解析的 `Date`：記下伺服器與手機的時差，
  /// 回 true 表示可以用校正後的時間重簽重送。沒有 `Date` 就無從校正，回 false。
  bool _adoptServerClock(Response<dynamic> response) {
    if (response.statusCode != 400) return false;
    if (ApiError.fromResponse(400, response.data).code !=
        'invalid_dpop_proof') {
      return false;
    }
    return _clock.adoptServerDate(response.headers.value('date'));
  }

  /// mutation 成功後,依失效表移除受影響的 GET 快取(body 供 add-to-trip 取 tripId)。
  Future<void> _evictForMutation(
    String method,
    String path,
    Object? body,
    int? generation,
  ) async {
    final store = _cacheStore;
    if (store == null || store.generation != generation) return;
    for (final prefix in evictionPrefixesFor(method, path, body)) {
      await store.evictByPrefix(prefix);
    }
  }
}
