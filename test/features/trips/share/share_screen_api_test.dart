// 分享連結頁走真實 ShareRepository + ApiClient，餵 api 實際回傳的 wire 格式。
// 清單端點 GET /trips/:id/shares 的 visibleSections 是 JSON 字串（DB 欄位原樣），
// 與建立回應的陣列不同；mock repository 測不到這層解析。
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/share_repository.dart';
import 'package:tripline/features/trips/share/share_screen.dart';
import 'package:tripline/theme/app_theme.dart';

/// trip-planner-api `main` 對有寫入權限的旅伴（member）實際回傳的清單（擷取自整合測試）。
const _memberListBody = {
  'shares': [
    {
      'id': 2,
      'label': '朋友',
      'visibleSections': '["flights","lodgings","pretrip"]',
      'expiresAt': 1797083592236,
      'viewCount': 0,
      'anonymous': 1,
      'createdBy': 'test-user-owner',
      'createdAt': '2026-12-11 13:53:12',
      'revokedAt': null,
    },
    {
      'id': 1,
      'label': '給家人',
      'visibleSections': '["flights","lodgings","pretrip"]',
      'expiresAt': null,
      'viewCount': 0,
      'anonymous': 0,
      'createdBy': 'test-user-owner',
      'createdAt': '2026-12-11 13:53:12',
      'revokedAt': null,
    },
  ],
};

void main() {
  Future<void> pumpShareScreen(
    WidgetTester tester,
    int status,
    Object body,
  ) async {
    final dio = Dio();
    DioAdapter(
      dio: dio,
    ).onGet('/trips/t/shares', (server) => server.reply(status, body));
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          shareRepositoryProvider.overrideWithValue(
            ShareRepository(client: ApiClient(dio: dio)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const ShareScreen(tripId: 't'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('已有連結（visibleSections 為 JSON 字串）→ 離開骨架並列出連結', (tester) async {
    await pumpShareScreen(tester, 200, _memberListBody);

    expect(find.byKey(const ValueKey('share-loading')), findsNothing);
    expect(find.text('朋友'), findsOneWidget);
    expect(find.text('給家人'), findsOneWidget);
  });

  testWidgets('viewer 收到 403 → 顯示無權管理說明，不停在骨架', (tester) async {
    await pumpShareScreen(tester, 403, {
      'error': {'code': 'PERM_DENIED', 'message': '你沒有此操作的權限'},
    });

    expect(find.byKey(const ValueKey('share-loading')), findsNothing);
    expect(find.text('只有可編輯此行程的人能管理分享連結。'), findsOneWidget);
  });
}
