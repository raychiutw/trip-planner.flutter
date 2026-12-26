/// 把 OAuthTokenStore + OAuthRepository 接成 ApiClient 用的 BearerTokenSource:
/// 提供當前 access token,過期時用 refresh token 換新並寫回。
/// 安全要點:只有「真的失效(token 端 400/401)」才清空登入;暫時性(網路/寫入)
/// 保留 token 稍後再試,避免 rotating refresh token 因一次失敗就鎖死。並發 refresh
/// single-flight,避免同一輪過期觸發多次 refresh 把 rotating token 燒掉。
library;

import 'dart:async';

import '../../models/oauth_tokens.dart';
import '../api_client.dart'
    show BearerTokenSource, DpopKeyProvider, LoginSession;
import '../api_error.dart';
import '../dpop/proof_key.dart';
import '../dpop/proof_key_store.dart';
import 'id_token.dart';
import 'oauth_repository.dart';
import 'oauth_token_store.dart';

/// 憑證被清掉的原因：伺服器拒絕 refresh，或 DPoP 金鑰已不存在（生物特徵變更）。
enum InvalidReason { rejected, keyLost }

class StoredBearerTokenSource
    implements BearerTokenSource, DpopKeyProvider, LoginSession {
  /// [beforeAdopt] 在新登入的 token 可用之前執行。
  StoredBearerTokenSource({
    required OAuthTokenStore store,
    required OAuthRepository repository,
    required String clientId,
    ProofKeyStore? proofKeys,
    Future<void> Function(OAuthTokens tokens)? beforeAdopt,
  }) : _beforeAdopt = beforeAdopt,
       _store = store,
       _repo = repository,
       _clientId = clientId,
       _proofKeys = proofKeys;

  final OAuthTokenStore _store;
  final OAuthRepository _repo;
  final String _clientId;
  final ProofKeyStore? _proofKeys;
  final Future<void> Function(OAuthTokens tokens)? _beforeAdopt;

  Future<OAuthTokens?>? _inFlight;

  int _loginSession = 0;

  @override
  int get loginSession => _loginSession;

  /// 登入身分從這裡換掉：之前的請求與 refresh 都不再有效。
  void _changeLogin() {
    _loginSession++;
    _inFlight = null;
  }

  /// access token 只活在記憶體;store 只留 refresh token(ADR-0014)。
  OAuthTokens? _memory;

  /// 登出後密封期間（ADR-0020）：不碰 store，免得登出狀態下的 API 呼叫跳出生物辨識。
  bool _sealed = false;

  final _signedOut = StreamController<void>.broadcast();

  /// refresh token 被後端拒絕(撤銷、過期、重放)而清掉憑證時通知,
  /// 認證狀態據此回到未登入。
  Stream<void> get signedOut => _signedOut.stream;

  /// 登入完成後交給來源:access token 進記憶體,其餘落地。
  ///
  /// 手機上還留著憑證（開啟者登出後保留、或生物辨識取消後改用 web 登入，ADR-0020）：
  /// 同一帳號直接換成新的；不同帳號先清掉前一個人的憑證（DPoP 金鑰已由這次登入換新），
  /// 新帳號不沿用前一個人的生物辨識登入。
  Future<void> adopt(OAuthTokens tokens) async {
    await _beforeAdopt?.call(tokens);
    _changeLogin();
    _sealed = false;
    _memory = tokens;
    if (!await _holdsSameAccount(tokens)) await _store.clearWithoutPrompt();
    await _store.write(tokens);
  }

  /// 手機上沒有憑證、或是同一帳號（id_token 的 sub 相同）。認不出來一律當成不同帳號。
  Future<bool> _holdsSameAccount(OAuthTokens tokens) async {
    final OAuthTokens? previous;
    try {
      previous = await _store.peek();
    } catch (_) {
      return false;
    }
    if (previous == null) return true;
    final before = _subject(previous);
    return before != null && before == _subject(tokens);
  }

  static String? _subject(OAuthTokens tokens) {
    final idToken = tokens.idToken;
    if (idToken == null) return null;
    final sub = decodeIdTokenClaims(idToken)['sub'];
    return sub is String && sub.isNotEmpty ? sub : null;
  }

  /// 登出但保留憑證與 DPoP 金鑰（兩者一起留）：丟掉記憶體中的 access token 並密封，
  /// 直到 [unseal]（生物辨識解鎖成功）或重新登入（[adopt]）。
  Future<void> seal() async {
    _changeLogin();
    _sealed = true;
    _memory = null;
    await _store.lock();
  }

  /// 受保護的憑證已讀出來：恢復正常取用。
  void unseal() => _sealed = false;

  Future<bool> _stillHolds(String refreshToken) async {
    try {
      return (await _store.read())?.refreshToken == refreshToken;
    } on TokenStoreLockedException {
      return false;
    }
  }

  /// 憑證已不在（例如生物辨識失效時由儲存層自行清掉）卻可能還留著金鑰：刪掉。
  Future<void> discardProofKey() async => _proofKeys?.delete();

  /// 目前的 access token 是綁定金鑰的才回金鑰，ApiClient 據此用 DPoP scheme。
  @override
  Future<ProofKey?> proofKey() async {
    if (!(_memory?.isDpop ?? false)) return null;
    try {
      return await _proofKeys?.load();
    } on ProofKeyLockedException {
      return null; // 這個請求會因此以 Bearer 送出而被拒，不影響憑證
    }
  }

  /// 清掉本機登入憑證、記憶體中的 access token 與 DPoP 金鑰（登出、帳號刪除）。
  Future<void> clear() async {
    _changeLogin();
    _sealed = false;
    _memory = null;
    try {
      await _store.clear();
    } finally {
      await _proofKeys?.delete();
    }
  }

  /// 同 [clear]，但保證不跳出驗證（見 [OAuthTokenStore.clearWithoutPrompt]）。
  Future<void> clearWithoutPrompt() async {
    _changeLogin();
    _sealed = false;
    _memory = null;
    try {
      await _store.clearWithoutPrompt();
    } finally {
      await _proofKeys?.delete();
    }
  }

  InvalidReason? _lastInvalid;

  /// 立刻取一次 access token（必要時 refresh），回傳憑證是否因此被判失效並清掉；
  /// 暫時性錯誤（網路）不算失效。
  Future<InvalidReason?> verify() async {
    _lastInvalid = null;
    await accessToken();
    return _lastInvalid;
  }

  /// refresh 被拒或金鑰遺失：憑證與金鑰一併清掉，並通知回到未登入。
  Future<void> _invalidate(InvalidReason reason) async {
    _lastInvalid = reason;
    await clear();
    _signedOut.add(null);
  }

  @override
  Future<String?> accessToken() async {
    if (_sealed) return null;
    final session = _loginSession;
    final OAuthTokens? stored;
    try {
      stored = await _store.read();
    } on TokenStoreLockedException {
      // 受保護的憑證還沒解鎖:這時沒有可用的登入憑證,但憑證本身還在。
      return null;
    }
    if (session != _loginSession) return null;
    if (stored == null) {
      // 已登出(store 被清掉):記憶體裡的 access token 也不能再用。
      _memory = null;
      return null;
    }
    final memory = _memory;
    if (memory != null && !memory.isExpired()) return memory.accessToken;
    return (await _refreshShared())?.accessToken;
  }

  @override
  Future<bool> refresh() async => (await _refreshShared()) != null;

  /// single-flight:同一時間只跑一次 refresh,並發呼叫共用同一個 Future。
  Future<OAuthTokens?> _refreshShared() => _inFlight ??= _startRefresh();

  Future<OAuthTokens?> _startRefresh() {
    late final Future<OAuthTokens?> refreshing;
    return refreshing = _doRefresh().whenComplete(() {
      if (identical(_inFlight, refreshing)) _inFlight = null;
    });
  }

  Future<OAuthTokens?> _doRefresh() async {
    if (_sealed) return null;
    final session = _loginSession;
    final OAuthTokens? old;
    try {
      old = await _store.read();
    } on TokenStoreLockedException {
      return null;
    }
    final rt = old?.refreshToken;
    if (rt == null || rt.isEmpty) return null;

    // 綁定的 refresh token 必須用原本那把金鑰簽；金鑰沒了就不可能換成功，
    // 不必打網路，直接回登入頁（ADR-0015）。
    ProofKey? key;
    if (old!.isDpop) {
      try {
        key = await _proofKeys?.load();
      } on ProofKeyLockedException {
        return null; // 鎖屏等暫時讀不到：保留憑證，稍後再試，不能當成金鑰遺失
      }
      if (session != _loginSession) return null;
      if (key == null) {
        await _invalidate(InvalidReason.keyLost);
        return null;
      }
    }

    final OAuthTokens fresh;
    try {
      fresh = await _repo.refresh(
        refreshToken: rt,
        clientId: _clientId,
        proofKey: key,
      );
    } on ApiError catch (e) {
      // 400/401 = refresh token 真的失效(撤銷/過期)→ 視為登出。
      // 回應回來前使用者可能已登出又重新登入：憑證已換人就別清掉新的。
      if ((e.status == 400 || e.status == 401) &&
          await _stillHolds(rt) &&
          session == _loginSession) {
        await _invalidate(InvalidReason.rejected);
      }
      return null;
    } on Exception {
      // 網路等暫時性錯誤 → 保留 token,稍後再試(不清空)。
      return null;
    }

    // 登出或換人登入（憑證已被清掉、密封或換掉）發生在 refresh 進行中：不能把憑證寫回去。
    if (!await _stillHolds(rt) || session != _loginSession) return null;

    // refresh 回應常不含新 id_token → 沿用舊的,身分不丟；
    // 沒有輪替（回應不含新 refresh token）時沿用舊的，否則下次就沒得換了。
    final merged = fresh.copyWith(
      idToken: fresh.idToken ?? old.idToken,
      refreshToken: fresh.refreshToken ?? rt,
    );
    _memory = merged;
    try {
      await _store.write(merged);
    } on Exception {
      // 寫入失敗:仍回傳 merged(本輪可用),不清空(下次再試寫)。
    }
    return merged;
  }
}
