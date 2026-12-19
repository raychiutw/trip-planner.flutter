import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_screen.dart';
import 'package:tripline/features/trips/current_trip_provider.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../helpers/fake_oauth.dart';

const _okinawa = TripSummary(
  tripId: 'okinawa',
  name: 'okinawa',
  title: '沖繩旅行',
  role: 'owner',
);
const _tokyo = TripSummary(
  tripId: 'tokyo',
  name: 'tokyo',
  title: '東京週末',
  role: 'viewer',
);

void main() {
  late ProviderContainer container;
  late GoRouter router;

  Future<void> pumpExpense(
    WidgetTester tester, {
    List<TripSummary> trips = const [_okinawa, _tokyo],
    String initialLocation = '/expense?tripId=okinawa',
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tripsStream = StreamController<List<TripSummary>>();
    addTearDown(tripsStream.close);
    tripsStream.add(trips);
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
        unstubbedApiClientOverride,
        cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
        myTripsProvider.overrideWith((ref) => tripsStream.stream),
      ],
    );
    addTearDown(container.dispose);
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/expense',
          builder: (context, state) =>
              ExpenseScreen(initialTripId: state.uri.queryParameters['tripId']),
        ),
        GoRoute(
          path: '/new-trip',
          builder: (context, state) => const Text('new-trip'),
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
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String location() =>
      router.routerDelegate.currentConfiguration.uri.toString();

  testWidgets('標題是目前行程，從標題換行程後網址與目前行程一起換', (tester) async {
    await pumpExpense(tester);

    final title = find.byKey(const ValueKey('trip-title-button'));
    expect(
      find.descendant(of: title, matching: find.text('沖繩旅行')),
      findsOneWidget,
    );

    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-picker-item-tokyo')));
    await tester.pumpAndSettle();

    expect(container.read(currentTripIdProvider).value, 'tokyo');
    expect(location(), '/expense?tripId=tokyo');
    expect(
      find.descendant(of: title, matching: find.text('東京週末')),
      findsOneWidget,
    );
  });

  testWidgets('成員看到「我的收支」與還沒有支出的說明', (tester) async {
    await pumpExpense(tester);

    expect(find.text('我的收支'), findsOneWidget);
    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('記下第一筆支出後，這裡會顯示你目前應收或應付的金額。'), findsOneWidget);
    expect(find.text('這趟總花費'), findsNothing);
  });

  testWidgets('viewer 看到「這趟總花費」與唯讀說明', (tester) async {
    await pumpExpense(tester, initialLocation: '/expense?tripId=tokyo');

    expect(find.text('這趟總花費'), findsOneWidget);
    expect(find.text('還沒有支出'), findsOneWidget);
    expect(find.text('你可以查看這趟的花費與建議轉帳，但不能記帳。'), findsOneWidget);
    expect(find.text('我的收支'), findsNothing);
  });

  testWidgets('沒有行程時引導建立行程', (tester) async {
    await pumpExpense(tester, trips: const [], initialLocation: '/expense');

    expect(find.text('新增第一個行程後，就能在這裡記下旅伴先墊的錢，最後算出誰該付誰多少。'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '新增行程'));
    await tester.pumpAndSettle();
    expect(find.text('new-trip'), findsOneWidget);
  });
}
