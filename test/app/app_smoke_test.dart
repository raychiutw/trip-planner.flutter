/// App smoke test：已登入狀態 pump TriplineApp，顯示 5-tab Liquid Glass root bar。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/settings_store.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/account/settings/theme_mode_controller.dart';
import 'package:tripline/main.dart';
import 'package:tripline/models/user.dart';

/// 固定回傳已登入使用者的假 AuthNotifier（不打 API）。
class _FakeAuthNotifier extends AuthNotifier {
  @override
  Future<UserInfo?> build() async => const UserInfo(
    id: 'user-1',
    email: 'traveler@example.com',
    emailVerified: true,
    displayName: 'Ray',
  );
}

class _MockTripRepository extends Mock implements TripRepository {}

void main() {
  testWidgets('已登入時顯示 5-tab Liquid Glass root bar 與 Account 入口', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final mockTripRepository = _MockTripRepository();
    when(mockTripRepository.watchMyTrips).thenAnswer((_) => Stream.value([]));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          tripRepositoryProvider.overrideWithValue(mockTripRepository),
          appNetworkAvailabilityProvider.overrideWithValue(
            const Stream.empty(),
          ),
        ],
        child: const TriplineApp(),
      ),
    );
    await tester.pumpAndSettle();

    final rootBar = find.byKey(const ValueKey('apple-root-tab-bar'));
    expect(rootBar, findsOneWidget);
    for (final tabLabel in ['行程', '地圖', '收藏', 'Bot']) {
      expect(
        find.descendant(of: rootBar, matching: find.text(tabLabel)),
        findsAtLeast(1),
        reason: 'Root tab bar 應包含「$tabLabel」tab',
      );
    }
    expect(
      find.descendant(of: rootBar, matching: find.text('帳號')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('account-avatar-button')), findsOneWidget);
  });

  testWidgets('App 回到前景時重新讀取伺服器資料（別處改的不用重開 App）', (tester) async {
    final mockTripRepository = _MockTripRepository();
    when(mockTripRepository.watchMyTrips).thenAnswer((_) => Stream.value([]));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          tripRepositoryProvider.overrideWithValue(mockTripRepository),
          appNetworkAvailabilityProvider.overrideWithValue(
            const Stream.empty(),
          ),
        ],
        child: const TriplineApp(),
      ),
    );
    await tester.pumpAndSettle();
    final before = verify(mockTripRepository.watchMyTrips).callCount;
    expect(before, greaterThan(0));

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    verify(mockTripRepository.watchMyTrips).called(1);
  });

  testWidgets('外觀模式切換會立即套用到 App 根節點與已登入內容', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final mockTripRepository = _MockTripRepository();
    when(mockTripRepository.watchMyTrips).thenAnswer((_) => Stream.value([]));
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_FakeAuthNotifier.new),
        tripRepositoryProvider.overrideWithValue(mockTripRepository),
        settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
        appNetworkAvailabilityProvider.overrideWithValue(const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TriplineApp(),
      ),
    );
    await tester.pumpAndSettle();

    await container.read(themeModeProvider.notifier).setMode(ThemeMode.dark);
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(
      Theme.of(
        tester.element(find.byKey(const ValueKey('apple-root-tab-bar'))),
      ).brightness,
      Brightness.dark,
    );
  });
}
