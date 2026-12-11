import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/error_message.dart';

void main() {
  // 三層 fallback 的第一層守門:判錯的後果是 server 已經給的人話被吞掉,
  // 使用者只拿到一句通用訊息 —— 比不做翻譯還少資訊。
  group('userFacingApiError', () {
    test('絕不回傳後端 detail 原文', () {
      const error = ApiError(
        status: 400,
        code: 'INTERNAL',
        message: 'boom',
        detail: 'SQLITE_ERROR: no such column foo',
      );
      expect(userFacingApiError(error, fallback: '操作失敗，請稍後再試'), '操作失敗，請稍後再試');
    });

    test('code 對照表優先，其次繁中 message，再其次依 status，最後 fallback', () {
      const mapped = ApiError(status: 400, code: 'X', message: '中文訊息');
      expect(
        userFacingApiError(mapped, fallback: 'f', byCode: {'X': '對照表'}),
        '對照表',
      );
      expect(userFacingApiError(mapped, fallback: 'f'), '中文訊息');
      const rate = ApiError(status: 429, code: 'R', message: 'slow');
      expect(userFacingApiError(rate, fallback: 'f'), '操作太頻繁，請稍後再試');
      const other = ApiError(status: 418, code: 'T', message: 'teapot');
      expect(userFacingApiError(other, fallback: 'f'), 'f');
    });

    test('非 ApiError 一律 fallback', () {
      expect(userFacingApiError(Exception('x'), fallback: 'f'), 'f');
    });

    // 行程數上限的 detail 只由 tripLimitMessage 例外採用；共用函式維持不回 detail，
    // 其他畫面遇到同一個錯誤時行為不變（#657）。
    test('行程數上限錯誤仍只回 message，不回 detail', () {
      expect(userFacingApiError(_tripCap, fallback: 'f'), '資料格式不正確');
    });
  });

  group('tripLimitMessage', () {
    test('行程數已達上限 → 回後端 detail', () {
      expect(tripLimitMessage(_tripCap), '行程數已達上限（1000）');
    });

    test('429 → 可理解的限流訊息', () {
      const zh = ApiError(
        status: 429,
        code: 'SYS_RATE_LIMIT',
        message: '操作太頻繁，請稍等',
      );
      expect(tripLimitMessage(zh), '操作太頻繁，請稍等');
      const en = ApiError(status: 429, code: 'HTTP_429', message: 'HTTP 429');
      expect(tripLimitMessage(en), '操作太頻繁，請稍後再試');
    });

    test('其他錯誤回 null，交給呼叫端原本的訊息', () {
      // 同為 DATA_VALIDATION 但不是上限：detail 是除錯原文，不可外露。
      const otherValidation = ApiError(
        status: 400,
        code: 'DATA_VALIDATION',
        message: '資料格式不正確',
        detail: 'endDate must be after startDate',
      );
      expect(tripLimitMessage(otherValidation), isNull);
      const conflict = ApiError(
        status: 409,
        code: 'DATA_CONFLICT',
        message: 'x',
      );
      expect(tripLimitMessage(conflict), isNull);
      expect(tripLimitMessage(Exception('offline')), isNull);
    });
  });

  group('hasCjk', () {
    test('繁中訊息回 true', () {
      expect(hasCjk('請求過於頻繁，請於 60 秒後再試'), isTrue);
      expect(hasCjk('你沒有這個行程的編輯權限'), isTrue);
      // 中英夾雜也算人話（後端常把欄位名留英文）
      expect(hasCjk('欄位 displayName 不可為空'), isTrue);
    });

    test('純英文與機器碼回 false', () {
      expect(hasCjk('ai generation rejected by upstream'), isFalse);
      expect(hasCjk('NOTES_AI_INVALID_OUTPUT'), isFalse);
      expect(hasCjk('HTTP 500'), isFalse);
      expect(hasCjk(''), isFalse);
    });

    test('全形標點與數字本身不算人話,只有漢字才算', () {
      // 只有標點的訊息不該被當成繁中而蓋掉 code 對照表的翻譯。
      expect(hasCjk('，。！？'), isFalse);
      expect(hasCjk('429'), isFalse);
    });
  });
}

const _tripCap = ApiError(
  status: 400,
  code: 'DATA_VALIDATION',
  message: '資料格式不正確',
  detail: '行程數已達上限（1000）',
);
