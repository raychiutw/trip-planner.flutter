import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/flush_policy.dart';

void main() {
  ApiError err(int status, [String code = 'X']) =>
      ApiError(status: status, code: code, message: 'm');

  test(
    'classifyFlushError:STALE 且可 rebase → rebase;不可 rebase 的 STALE → drop',
    () {
      expect(
        classifyFlushError(err(409, 'STALE_ENTRY'), rebasable: true),
        FlushErrorAction.rebase,
      );
      expect(
        classifyFlushError(err(409, 'STALE_ENTRY'), rebasable: false),
        FlushErrorAction.drop,
      );
    },
  );

  test(
    'classifyFlushError:5xx / 不明的 403 / 429 → retryLater;401 → stop;其他 4xx → drop',
    () {
      for (final status in [500, 502, 503, 403, 429]) {
        expect(
          classifyFlushError(err(status), rebasable: true),
          FlushErrorAction.retryLater,
          reason: '$status',
        );
      }
      expect(
        classifyFlushError(err(401), rebasable: true),
        FlushErrorAction.stop,
      );
      expect(
        classifyFlushError(err(403, 'PERM_DENIED'), rebasable: true),
        FlushErrorAction.drop,
      );
      for (final status in [400, 404, 409, 422]) {
        expect(
          classifyFlushError(err(status), rebasable: true),
          FlushErrorAction.drop,
          reason: '$status',
        );
      }
    },
  );

  test('classifyFlushError:系統暫時失敗的代碼不管狀態碼都 → retryLater', () {
    expect(
      classifyFlushError(err(200, 'SYS_UPSTREAM_UNAVAILABLE'), rebasable: true),
      FlushErrorAction.retryLater,
    );
  });

  test('classifyFlushError:刪除時已經不在 → 視為刪除成功', () {
    expect(
      classifyFlushError(err(404), rebasable: false, deleting: true),
      FlushErrorAction.synced,
    );
  });
}
