/// flush 時的純決策:單筆失敗該怎麼辦、衝突裡哪些欄位會自動合併。
/// 不碰 store 也不碰網路,直接 unit test。
library;

import '../api_error.dart';
import 'cache_store.dart';
import 'rebase_merge.dart';

enum FlushErrorAction {
  /// 409 STALE_ENTRY 且型別可 rebase → 重抓 server 真相三方 merge。
  rebase,

  /// 5xx 與 429 暫時失敗、401/403 認證未就緒(如 session 過期、冷啟動 sync 早於重新登入)
  /// → 中止保留佇列、待重試,避免永久遺失離線編輯。
  retryLater,

  synced,

  /// 其他 4xx(409 非 STALE / 400 / 404 等永久無效)→ 上報並移除。
  drop,
}

FlushErrorAction classifyFlushError(
  ApiError e, {
  required bool rebasable,
  bool deleting = false,
}) {
  if (e.status == 409 && e.code == 'STALE_ENTRY' && rebasable) {
    return FlushErrorAction.rebase;
  }
  if (e.status >= 500 ||
      e.status == 401 ||
      e.status == 403 ||
      e.status == 429 ||
      e.code.startsWith('SYS_')) {
    return FlushErrorAction.retryLater;
  }
  if (deleting && e.status == 404) return FlushErrorAction.synced;
  return FlushErrorAction.drop;
}

/// 衝突裡只有我改到、對方沒動的欄位；沒有 base 時分不出來，視為沒有。
List<String> autoMergedFields(ConflictRecord c) => c.base == null
    ? const []
    : [
        for (final field in dirtyFields(c.base, c.ours))
          if (!c.conflictFields.contains(field)) field,
      ];
