/// 離線快取與待送佇列屬於哪個帳號；換人時先清掉，前一個人的資料才不會外洩或用新帳號送出。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/user.dart';
import 'cache_store.dart';

/// 離線快取 store。預設記憶體版;app 於 main() override 成 DriftCacheStore。
final cacheStoreProvider = Provider<CacheStore>((ref) => InMemoryCacheStore());

/// [cacheStoreProvider] 的擁有者。
final cacheOwnerProvider = Provider<CacheOwner>(
  (ref) => CacheOwner(ref.watch(cacheStoreProvider)),
);

/// 記在 [CacheStore] 裡的擁有者標記；隨 clear 一起清、登入後重建。
///
/// 登入後認不出是誰時標記成「擁有者未確認」，查到帳號前待送內容不送出，離線也不回退
/// 快取。標記存下來，重開 App 仍有效。
class CacheOwner {
  /// 擁有者和資料存在同一個 [CacheStore]。
  CacheOwner(this._cache);

  final CacheStore _cache;
  Future<void> _tail = Future.value();
  int _login = 0;

  static const _key = '__cache_owner__';
  static const _unconfirmedKey = '__cache_owner_unconfirmed__';

  /// 每次登入都不同；查詢帳號前先記下，[confirm] 據此認出查到的是不是前一次登入。
  int get login => _login;

  /// [cache] 的內容是否確定屬於目前登入的帳號。
  static Future<bool> isConfirmed(CacheStore cache) async =>
      (await cache.readResponse(_unconfirmedKey))?.data != true;

  /// 新的登入開始使用前呼叫；認不出是誰（[user] 為 null）時標記成未確認。
  Future<void> enter(UserInfo? user) {
    _login++;
    return _inOrder(
      () => user == null
          ? _cache.writeResponse(_unconfirmedKey, true)
          : _claim(user),
    );
  }

  /// 查到 [login] 那次登入的帳號是 [user]；之後又換了登入就不算。
  Future<void> confirm(UserInfo user, {required int login}) =>
      _inOrder(() async {
        if (login == _login) await _claim(user);
      });

  /// 改由 [user] 使用：和上次的擁有者不同就清掉快取與佇列，同一帳號則保留。
  Future<void> _claim(UserInfo user) async {
    final owner = '${user.id}|${user.email}';
    final previous = (await _cache.readResponse(_key))?.data;
    if (previous != null && previous != owner) await _cache.clear();
    await _cache.writeResponse(_key, owner);
    if (!await isConfirmed(_cache)) {
      await _cache.writeResponse(_unconfirmedKey, false);
    }
  }

  Future<void> _inOrder(Future<void> Function() action) {
    final done = _tail.then((_) => action());
    _tail = done.then((_) {}, onError: (_) {});
    return done;
  }
}
