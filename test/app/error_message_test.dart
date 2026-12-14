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

  group('地圖查詢額度', () {
    test('每月額度用完 → 告知哪天恢復', () {
      final error = ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '本月查詢額度已用完',
          'reason': 'monthly_limit',
          'resumeAt': '2027-01-01T08:00:00.000Z',
          'resumeDate': '2027-01-01',
        },
      });
      expect(
        userFacingApiError(error, fallback: '搜尋失敗，請稍後再試'),
        '本月查詢額度已用完，1 月 1 日恢復',
      );
    });

    test('暫時性額度用完 → 請稍後再試，不給日期', () {
      final error = ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': 'quota exceeded',
          'reason': 'upstream_rate_limit',
          'resumeAt': '2026-12-13T08:01:00.000Z',
          'resumeDate': '2026-12-13',
        },
      });
      expect(
        userFacingApiError(error, fallback: '搜尋失敗，請稍後再試'),
        '查詢額度暫時用完，請稍後再試',
      );
    });

    test('每月額度用完但沒有恢復日期 → 只說本月額度已用完', () {
      final error = ApiError.fromResponse(503, {
        'error': {'code': 'MAPS_QUOTA_EXHAUSTED', 'reason': 'monthly_limit'},
      });
      expect(userFacingApiError(error, fallback: 'f'), '本月查詢額度已用完');
    });

    test('地圖查詢手動停用 → 暫停中', () {
      final error = ApiError.fromResponse(503, {
        'error': {'code': 'MAPS_LOCKED', 'message': 'maps locked'},
      });
      expect(userFacingApiError(error, fallback: 'f'), '地圖查詢暫停中，請稍後再試');
    });
  });

  group('mapsQuotaMessage', () {
    test('server 給繁中 message 時直接採用，每月額度再接恢復日', () {
      final error = ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '本月地點搜尋額度已用完',
          'reason': 'monthly_limit',
          'resumeDate': '2027-02-01',
        },
      });
      expect(mapsQuotaMessage(error), '本月地點搜尋額度已用完，2 月 1 日恢復');
    });

    test('暫時性額度用完且 server 給繁中 → 用 server message、不接日期', () {
      final error = ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '查詢太頻繁，請一分鐘後再試',
          'reason': 'upstream_rate_limit',
          'resumeDate': '2026-12-13',
        },
      });
      expect(mapsQuotaMessage(error), '查詢太頻繁，請一分鐘後再試');
    });

    test('地圖查詢暫停且 server 給繁中 → 用 server message', () {
      final error = ApiError.fromResponse(503, {
        'error': {'code': 'MAPS_LOCKED', 'message': '地圖查詢已由管理員暫停'},
      });
      expect(mapsQuotaMessage(error), '地圖查詢已由管理員暫停');
    });

    test('非地圖額度錯誤回 null', () {
      const other = ApiError(status: 503, code: 'X', message: '維護中');
      expect(mapsQuotaMessage(other), isNull);
      expect(mapsQuotaMessage(Exception('x')), isNull);
    });
  });

  group('userFacingApiError 遇到地圖額度錯誤', () {
    test('code 對照表仍優先', () {
      final error = ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '本月查詢額度已用完',
          'reason': 'monthly_limit',
          'resumeDate': '2027-01-01',
        },
      });
      expect(
        userFacingApiError(
          error,
          fallback: 'f',
          byCode: {'MAPS_QUOTA_EXHAUSTED': '對照表'},
        ),
        '對照表',
      );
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
