/// 錯誤訊息呈現的共用判斷式。
///
/// 全 app 的錯誤訊息走同一條三層 fallback:
/// **server 回繁中就直接用 → 否則查 code 對照表 → 再不然通用訊息**。
/// 第一層的判斷式（「這串字是不是已經是給人看的在地化文案」）原本在登入、帳號流程、
/// 異動紀錄、行程健檢四個畫面各抄了一份,抽到這裡共用。
library;

import '../api/api_error.dart';

/// CJK 統一表意文字區(U+4E00–U+9FFF);pattern 只編譯一次。
final _cjkPattern = RegExp(r'[一-鿿]');

/// `value` 是否含中日韓文字。
///
/// 後端對已知情境會直接回繁中 message,而且往往比 client 的 code 對照表更精準
/// （帶上具體欄位、數量或秒數）。因此**只要是繁中就優先採用**,對照表與通用訊息
/// 都只是後端沒給人話時的備援 —— 這是三層 fallback 的第一層。
bool hasCjk(String value) => _cjkPattern.hasMatch(value);

/// 把任何錯誤轉成可直接給使用者看的繁中訊息。
///
/// 順序:`byCode` 對照表 → 地圖額度錯誤交給 [mapsQuotaMessage] → 後端已給的繁中
/// `message` → 依 HTTP status 的通用訊息 → `fallback`。**絕不回傳 `ApiError.detail`**:那是除錯用的後端原文,可能含
/// SQL、欄位名或內部路徑。
String userFacingApiError(
  Object error, {
  required String fallback,
  Map<String, String> byCode = const {},
}) {
  if (error is! ApiError) return fallback;
  final mapped = byCode[error.code];
  if (mapped != null) return mapped;
  final mapsQuota = mapsQuotaMessage(error);
  if (mapsQuota != null) return mapsQuota;
  if (hasCjk(error.message)) return error.message;
  return switch (error.status) {
    401 => '登入已過期，請重新登入',
    403 => '你沒有權限執行這個操作',
    404 => '找不到相關資料，可能已被移除',
    429 => '操作太頻繁，請稍後再試',
    >= 500 && < 600 => '伺服器暫時無法處理，請稍後再試',
    _ => fallback,
  };
}

/// 密碼試太多次被限流：後端有給 Retry-After 就說明要等多久（滿 60 秒換成分鐘，進位）。
String rateLimitMessage(Object error) {
  final seconds = error is ApiError ? error.retryAfterSeconds : null;
  if (seconds == null || seconds <= 0) return '嘗試次數過多，請稍後再試';
  final wait = seconds < 60 ? '$seconds 秒' : '${(seconds / 60).ceil()} 分鐘';
  return '嘗試次數過多，請在 $wait後再試';
}

/// 地圖查詢額度用完（`MAPS_QUOTA_EXHAUSTED`）或暫停（`MAPS_LOCKED`）時給使用者的訊息；
/// 其他錯誤回 null。
///
/// 後端已給繁中 `message` 就直接採用，沒有才用通用文案；每月額度用完
/// （`reason` 為 `monthly_limit`）且有 `resumeDate` 時再接「M 月 D 日恢復」。
String? mapsQuotaMessage(Object error) {
  if (error is! ApiError) return null;
  String serverOr(String fallback) =>
      hasCjk(error.message) ? error.message : fallback;
  if (error.code == 'MAPS_LOCKED') return serverOr('地圖查詢暫停中，請稍後再試');
  if (error.code != 'MAPS_QUOTA_EXHAUSTED') return null;
  final errorField = error.payload?['error'];
  final details = errorField is Map ? errorField : const {};
  if (details['reason'] != 'monthly_limit') {
    return serverOr('查詢額度暫時用完，請稍後再試');
  }
  final message = serverOr('本月查詢額度已用完');
  final resumeDate = DateTime.tryParse(details['resumeDate']?.toString() ?? '');
  if (resumeDate == null) return message;
  return '$message，${resumeDate.month} 月 ${resumeDate.day} 日恢復';
}

/// 新建行程（建立、匯入）被行程數上限或限流擋下時給使用者的原因；其他錯誤回 null，
/// 由呼叫端沿用原本的訊息。
///
/// 上限錯誤的 code 是泛用的 `DATA_VALIDATION`（message 只有「資料格式不正確」），
/// 真正原因只在 detail。這裡只在 detail 以「行程數已達上限」開頭時例外採用它，
/// 不放寬 [userFacingApiError]「絕不回傳 detail」的規則。
String? tripLimitMessage(Object error) {
  if (error is! ApiError) return null;
  final detail = error.detail;
  if (error.code == 'DATA_VALIDATION' &&
      detail != null &&
      detail.startsWith('行程數已達上限')) {
    return detail;
  }
  if (error.status == 429) {
    return userFacingApiError(error, fallback: '操作太頻繁，請稍後再試');
  }
  return null;
}
