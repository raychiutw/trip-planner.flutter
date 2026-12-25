/// flush 時的純決策:單筆失敗該怎麼辦。
/// 不碰 store 也不碰網路,直接 unit test。
library;

import '../api_error.dart';

enum FlushErrorAction {
  /// 409 STALE_ENTRY 且型別可 rebase → 重抓 server 真相三方 merge。
  rebase,

  /// 5xx 與 429 暫時失敗、401/403 認證未就緒(如 session 過期、冷啟動 sync 早於重新登入)
  /// → 中止保留佇列、待重試,避免永久遺失離線編輯。
  retryLater,

  /// 要刪的那筆已經不在 → 視為刪除成功。
  synced,

  /// 其他 4xx(409 非 STALE / 400 / 404 等永久無效)→ 上報並移除。
  drop,
}

/// 依錯誤決定單筆的下一步；[rebasable] 是可三方比對的類型，[deleting] 是刪除。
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
