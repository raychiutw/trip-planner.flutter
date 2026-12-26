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
class CacheOwner {
  /// 擁有者和資料存在同一個 [CacheStore]。
  const CacheOwner(this._cache);

  final CacheStore _cache;

  static const _key = '__cache_owner__';

  /// 改由 [user] 使用：和上次的擁有者不同就清掉快取與佇列，同一帳號則保留。
  Future<void> claim(UserInfo user) async {
    final owner = '${user.id}|${user.email}';
    final previous = (await _cache.readResponse(_key))?.data;
    if (previous != null && previous != owner) await _cache.clear();
    await _cache.writeResponse(_key, owner);
  }
}
