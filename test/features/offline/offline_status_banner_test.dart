import '../../helpers/semantics_flags.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/cache/cache_keys.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_providers.dart';
import 'package:tripline/features/offline/offline_status_banner.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_action_item.dart';
import 'package:tripline/ui/tp_more_menu.dart';

QueuedMutation _mut(String id) => QueuedMutation(
  id: id,
  method: 'POST',
  path: '/trips/t/days/1/entries',
  body: const {'title': 'x'},
  type: 'entry.add',
  cacheKey: cacheKeyFor('GET', '/trips/t/days', {'all': '1'}),
  args: const {'dayNum': 1},
  createdAt: 't',
);

ConflictRecord _conflict(String id) => ConflictRecord(
  id: id,
  type: 'entry.update',
  path: '/trips/t/entries/7',
  body: const {'title': '我的標題'},
  args: const {'entryId': 7, 'title': '我的標題'},
  cacheKey: cacheKeyFor('GET', '/trips/t/days', {'all': '1'}),
  ours: const {'title': '我的標題'},
  theirs: const {'title': '對方標題'},
  newVersion: 5,
  conflictFields: const ['title'],
  createdAt: 't',
);

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late InMemoryCacheStore cache;
  late ProviderContainer container;

  setUp(() {
    dio = Dio(BaseOptions())..options.validateStatus = (_) => true;
    adapter = DioAdapter(dio: dio);
    cache = InMemoryCacheStore();
    container = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(
          ApiClient(dio: dio, cacheStore: cache),
        ),
        expenseCurrenciesProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> pump(WidgetTester tester, {Widget? above}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: Align(alignment: Alignment.bottomRight, child: above),
                ),
                const OfflineStatusBanner(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('無待同步、無衝突 → 不顯示', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('offline-pending-banner')), findsNothing);
    expect(find.byKey(const ValueKey('offline-conflict-banner')), findsNothing);
  });

  testWidgets('裝置離線且無待同步 → 顯示純離線橫幅，連線後消失', (tester) async {
    await pump(tester);
    container.read(deviceOnlineProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('offline-network-banner')),
      findsOneWidget,
    );
    expect(find.text('目前離線，變更會在連線後同步'), findsOneWidget);

    container.read(deviceOnlineProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-network-banner')), findsNothing);
  });

  testWidgets('純離線橫幅文字是 liveRegion', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    container.read(deviceOnlineProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(tester.isLiveRegionOf(find.text('目前離線，變更會在連線後同步')), isTrue);
    handle.dispose();
  });

  testWidgets('離線且有待同步 → 仍顯示待同步橫幅而非純離線橫幅', (tester) async {
    await cache.appendMutation(_mut('1'));
    await pump(tester);
    container.read(deviceOnlineProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('offline-pending-banner')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('offline-network-banner')), findsNothing);
  });

  testWidgets('handleNetworkAvailability 會同步 deviceOnlineProvider', (
    tester,
  ) async {
    container
        .read(offlineSyncControllerProvider.notifier)
        .handleNetworkAvailability(false);
    expect(container.read(deviceOnlineProvider), isFalse);
  });

  testWidgets('離線橫幅文字是 liveRegion', (tester) async {
    final handle = tester.ensureSemantics();
    await cache.appendMutation(_mut('1'));
    await pump(tester);
    expect(tester.isLiveRegionOf(find.text('1 筆變更待同步')), isTrue);
    handle.dispose();
  });

  testWidgets('有待同步 → 顯示筆數 + 立即重試', (tester) async {
    await cache.appendMutation(_mut('1'));
    await cache.appendMutation(_mut('2'));
    await pump(tester);
    expect(
      find.byKey(const ValueKey('offline-pending-banner')),
      findsOneWidget,
    );
    expect(find.text('2 筆變更待同步'), findsOneWidget);
    expect(find.text('立即重試'), findsOneWidget);
  });

  testWidgets('點立即重試 → flush 後排空、橫幅消失', (tester) async {
    await cache.appendMutation(_mut('1'));
    adapter.onPost(
      '/trips/t/days/1/entries',
      (s) => s.reply(200, {'ok': true}),
      data: Matchers.any,
    );
    await pump(tester);
    expect(find.text('1 筆變更待同步'), findsOneWidget);

    await tester.tap(find.text('立即重試'));
    await tester.pump();
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        if ((await cache.readQueue()).isEmpty &&
            !container.read(offlineSyncControllerProvider).isLoading) {
          return;
        }
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pumpAndSettle();

    expect(container.read(offlineSyncControllerProvider).isLoading, isFalse);
    expect(await cache.readQueue(), isEmpty);
    expect(find.byKey(const ValueKey('offline-pending-banner')), findsNothing);
  });

  testWidgets('banner 顯示 conflict store 衝突數', (tester) async {
    await cache.appendConflict(_conflict('c1'));
    await pump(tester);

    expect(
      find.byKey(const ValueKey('offline-conflict-banner')),
      findsOneWidget,
    );
    expect(find.text('1 筆同步衝突'), findsOneWidget);
    expect(find.text('檢視'), findsOneWidget);
  });

  testWidgets('按著「⋯」時才出現衝突提示：放開後選單照樣打開', (tester) async {
    await pump(
      tester,
      above: TpMoreMenuButton<String>(
        plain: true,
        items: const [TpActionItem(value: 'move', label: '移動')],
        onSelected: (_) {},
      ),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.byType(TpMoreMenuButton<String>)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await cache.appendConflict(_conflict('c1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 筆同步衝突'), findsOneWidget);
    await press.up();
    await tester.pumpAndSettle();
    expect(find.text('移動'), findsOneWidget);
  });

  testWidgets('按著「檢視」時衝突筆數改變：放開後照樣打開', (tester) async {
    await cache.appendConflict(_conflict('c1'));
    await pump(tester);
    final press = await tester.startGesture(tester.getCenter(find.text('檢視')));
    await tester.pump(const Duration(milliseconds: 100));
    await cache.appendConflict(_conflict('c2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('2 筆同步衝突'), findsOneWidget);
    await press.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conflict-card-c1')), findsOneWidget);
  });

  testWidgets('點檢視 → 開視窗,逐筆二選一(用對方的)', (tester) async {
    await cache.appendConflict(_conflict('c1'));
    await pump(tester);

    await tester.tap(find.text('檢視'));
    await tester.pumpAndSettle();

    // 視窗出現:每筆一組,列出你的與對方的值。
    expect(find.byKey(const ValueKey('conflict-card-c1')), findsOneWidget);
    expect(find.text('對方的：對方標題'), findsOneWidget);
    expect(find.textContaining(' · 標題'), findsOneWidget); // 欄位人話標籤
    expect(find.byKey(const ValueKey('conflict-keep-ours-c1')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('conflict-keep-theirs-c1')),
      findsOneWidget,
    );

    // 選「用對方的」只更新 pending choice，不直接呼叫 API。
    await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-c1')));
    await tester.pump();
    expect(await cache.readConflicts(), isNotEmpty);

    await tester.tap(find.byKey(const ValueKey('conflict-apply')));
    await tester.pumpAndSettle();

    expect(await cache.readConflicts(), isEmpty);
    // 清單空 → sheet 自動關閉,banner 也消失。
    expect(find.byKey(const ValueKey('conflict-card-c1')), findsNothing);
    expect(find.byKey(const ValueKey('offline-conflict-banner')), findsNothing);
  });
}
