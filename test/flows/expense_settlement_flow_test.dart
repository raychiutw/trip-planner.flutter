import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/adaptive.dart' show AppKeyboardDismissRegion;
import 'package:tripline/features/expense/expense_screen.dart';
import 'package:tripline/features/expense/expense_settlement_screen.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

import '../api/fake_ledger_server.dart';

Map<String, dynamic> _member(String id, String name) => {
  'id': id,
  'name': name,
  'userId': null,
  'defaultIncluded': true,
  'defaultShares': 1,
  'sortOrder': 0,
  'version': 1,
};

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  late FakeLedgerServer server;
  late ProviderContainer container;

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    server =
        FakeLedgerServer(members: [_member('m-a', '阿明'), _member('m-b', '小美')])
          ..settlementCurrency = 'TWD'
          ..rates = {'JPY': '0.2'};
    final cache = InMemoryCacheStore();
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        apiClientProvider.overrideWithValue(
          ApiClient(dio: Dio()..httpClientAdapter = server, cacheStore: cache),
        ),
        myTripsProvider.overrideWith(
          (ref) => Stream.value(const [
            TripSummary(tripId: 't', name: 't', title: '沖繩旅行', role: 'owner'),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/expense?tripId=t',
      routes: [
        GoRoute(
          path: '/expense',
          builder: (context, state) =>
              ExpenseScreen(initialTripId: state.uri.queryParameters['tripId']),
          routes: [
            GoRoute(
              path: ':tripId/settlement',
              builder: (context, state) => ExpenseSettlementScreen(
                tripId: state.pathParameters['tripId']!,
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          builder: (context, child) => AppKeyboardDismissRegion(child: child!),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> addExpense(
    WidgetTester tester, {
    required String amount,
    required String title,
    String? currencyLabel,
  }) async {
    await tester.tap(find.byKey(const ValueKey('expense-add')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('expense-amount-field')),
      amount,
    );
    await tester.enterText(
      find.byKey(const ValueKey('expense-title-field')),
      title,
    );
    // 讓「加入」的啟用狀態先重繪。
    await tester.pump();
    if (currencyLabel != null) {
      await tester.tap(find.byKey(const ValueKey('expense-currency-button')));
      await settle(tester);
      await tester.tap(find.text(currencyLabel).last);
      await settle(tester);
    }
    await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
    await settle(tester);
  }

  Finder inPosition(String text) => find.descendant(
    of: find.byKey(const ValueKey('expense-hero')),
    matching: find.textContaining(text),
  );

  testWidgets('記支出、離線記帳後同步、看分開與合併結算、記還款', (tester) async {
    await pumpApp(tester);

    await addExpense(tester, amount: '3000', title: '晚餐');
    expect(server.expenses.single['title'], '晚餐');
    expect(inPosition('應收 ¥1,500'), findsOneWidget);
    expect(find.text('小美付給你'), findsOneWidget);

    server.online = false;
    await addExpense(
      tester,
      amount: '600',
      title: '計程車',
      currencyLabel: '新台幣 TWD',
    );
    expect(server.expenses, hasLength(1));
    expect(find.text('計程車'), findsOneWidget);
    expect(inPosition('應收 NT\$300'), findsOneWidget);
    expect(inPosition('各幣別分開計算 · 合併約應收 NT\$600'), findsOneWidget);

    server.online = true;
    unawaited(container.read(offlineSyncControllerProvider.notifier).sync());
    await settle(tester);
    expect(server.expenses.map((e) => e['title']), ['晚餐', '計程車']);
    expect(inPosition('應收 NT\$300'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('expense-more')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('expense-menu-settle')));
    await settle(tester);

    final combined = find.byKey(const ValueKey('settle-card-combined'));
    expect(
      find.descendant(of: combined, matching: find.text('應收 600')),
      findsOneWidget,
    );
    final transfers = find.byKey(const ValueKey('settle-transfers'));
    expect(
      find.descendant(of: transfers, matching: find.text('小美 → 阿明（你）')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: transfers, matching: find.text('NT\$600')),
      findsOneWidget,
    );

    await tester.tap(find.text('分開'));
    await settle(tester);
    expect(find.byKey(const ValueKey('settle-card-JPY')), findsOneWidget);
    expect(find.byKey(const ValueKey('settle-card-TWD')), findsOneWidget);

    final repay = find.byKey(
      const ValueKey('expense-transfer-repay-JPY-m-b-m-a'),
    );
    await tester.scrollUntilVisible(
      repay,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ExpenseSettlementScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await settle(tester);
    await tester.tap(repay);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('repayment-form-submit')));
    await settle(tester);

    expect(server.repayments.single['amount'], 1500);
    expect(server.repayments.single['fromId'], 'm-b');
    expect(repay, findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settle-card-JPY')),
        matching: find.text('0'),
      ),
      findsNWidgets(2),
    );
    expect(find.text('還款紀錄'), findsOneWidget);
  });
}
