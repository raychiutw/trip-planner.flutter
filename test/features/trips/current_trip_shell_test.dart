import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/trips/current_trip_provider.dart';
import 'package:tripline/features/trips/current_trip_shell.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

import '../../helpers/fake_oauth.dart';

const _trips = [
  TripSummary(tripId: 'okinawa', name: 'okinawa', title: '沖繩旅行'),
  TripSummary(tripId: 'tokyo', name: 'tokyo', title: '東京週末'),
];

void main() {
  late StreamController<List<TripSummary>> tripsStream;
  late ProviderContainer container;
  late ValueNotifier<bool> active;
  late ValueNotifier<int> parentRebuilds;
  late GoRouter router;

  Future<void> pumpShell(
    WidgetTester tester, {
    List<TripSummary> trips = _trips,
    String initialLocation = '/shell',
  }) async {
    tripsStream = StreamController<List<TripSummary>>();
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
    active = ValueNotifier(true);
    addTearDown(active.dispose);
    parentRebuilds = ValueNotifier(0);
    addTearDown(parentRebuilds.dispose);
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/shell',
          builder: (context, state) => ListenableBuilder(
            listenable: Listenable.merge([active, parentRebuilds]),
            builder: (context, _) => TickerMode(
              enabled: active.value,
              child: CurrentTripShell(
                initialTripId: state.uri.queryParameters['tripId'],
                title: '測試頁',
                emptyIcon: CupertinoIcons.map,
                emptyBody: '建立行程後就能在這裡查看。',
                locationFor: (tripId) =>
                    '/shell?tripId=${Uri.encodeQueryComponent(tripId)}',
                builder: (context, trip) => Text('trip:${trip.tripId}'),
              ),
            ),
          ),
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

  testWidgets('沒有行程時顯示空狀態與新增行程動作，不建內容', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpShell(tester, trips: const []);

    expect(find.text('尚無行程'), findsOneWidget);
    expect(find.text('測試頁'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('測試頁')),
      matchesSemantics(label: '測試頁', isHeader: true),
    );
    semantics.dispose();
    expect(find.text('建立行程後就能在這裡查看。'), findsOneWidget);
    expect(find.textContaining('trip:'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '新增行程'));
    await tester.pumpAndSettle();
    expect(find.text('new-trip'), findsOneWidget);
  });

  testWidgets('深連結帶行程 id 時切換目前行程', (tester) async {
    await pumpShell(tester, initialLocation: '/shell?tripId=tokyo');

    expect(find.text('trip:tokyo'), findsOneWidget);
    expect(container.read(currentTripIdProvider).value, 'tokyo');
  });

  testWidgets('背景 tab 不改寫網址也不換行程，回到前景才同步', (tester) async {
    await pumpShell(tester, initialLocation: '/shell?tripId=okinawa');
    expect(find.text('trip:okinawa'), findsOneWidget);

    active.value = false;
    await tester.pumpAndSettle();
    await container.read(currentTripIdProvider.notifier).select('tokyo');
    tripsStream.add(List.of(_trips));
    parentRebuilds.value++;
    await tester.pumpAndSettle();

    expect(location(), '/shell?tripId=okinawa');
    expect(find.text('trip:okinawa'), findsOneWidget);

    active.value = true;
    await tester.pumpAndSettle();

    expect(location(), '/shell?tripId=tokyo');
    expect(find.text('trip:tokyo'), findsOneWidget);
  });
}
