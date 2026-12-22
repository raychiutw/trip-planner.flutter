import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/features/map/map_location.dart';
import 'package:tripline/features/offline/offline_status_banner.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/features/share/public_share_screen.dart';
import 'package:tripline/features/trip_detail/trip_pdf_service.dart';
import 'package:tripline/features/trip_detail/trip_print_data.dart';
import 'package:tripline/features/trip_detail/trip_print_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/models/share.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_glass_surface.dart';

class _MockTripRepository extends Mock implements TripRepository {}

class _MockAccountRepository extends Mock implements AccountRepository {}

class _SignedInAuth extends AuthNotifier {
  @override
  Future<UserInfo?> build() async =>
      const UserInfo(id: 'user-1', email: 'ray@example.com');
}

class _FakePicker implements TripImportFilePicker {
  @override
  Future<TripImportFile?> pick() async => const TripImportFile(
    name: 'trip.json',
    length: 31,
    content: '{"schemaVersion":1,"meta":{}}',
  );
}

class _PendingPrintActions implements TripPrintActions {
  @override
  Future<bool> print(TripPrintData data) => Completer<bool>().future;

  @override
  Future<bool> sharePdf(TripPrintData data) => Completer<bool>().future;
}

class _SyncingController extends OfflineSyncController {
  @override
  AsyncValue<void> build() => const AsyncLoading();
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      final scene = '${platform.name}-${brightness.name}';
      final variant = TargetPlatformVariant.only(platform);

      for (final (name, background, reduceTransparency, highContrast) in [
        ('白色圖磚', Colors.white, false, false),
        ('黑色圖磚', Colors.black, false, false),
        ('降低透明度', Colors.white, true, false),
        ('提高對比', Colors.white, false, true),
      ]) {
        testWidgets('$scene-$name：定位鈕的忙碌進度圈達 3:1', (tester) async {
          await _expectIndicatorReadable(
            tester,
            '$scene-$name-定位',
            brightness: brightness,
            child: MediaQuery(
              data: MediaQueryData(highContrast: highContrast),
              child: AppAccessibilityScope(
                reduceTransparency: reduceTransparency,
                child: TpMediaBackdropScope(
                  onMedia: true,
                  child: ColoredBox(
                    color: background,
                    child: Center(
                      child: TripMapLocateButton(
                        locating: true,
                        onPressed: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }, variant: variant);
      }

      testWidgets('$scene：離線橫幅同步中的進度圈達 3:1', (tester) async {
        await _expectIndicatorReadable(
          tester,
          '$scene-離線橫幅',
          brightness: brightness,
          overrides: [
            offlinePendingCountProvider.overrideWith((ref) => Stream.value(1)),
            syncConflictRecordsProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            offlineSyncControllerProvider.overrideWith(_SyncingController.new),
          ],
          child: const Scaffold(body: OfflineStatusBanner()),
        );
      }, variant: variant);

      for (final (name, button, busyLabel) in [
        ('列印', '列印', '正在送出列印'),
        ('匯出 PDF', '更多', '正在建立 PDF'),
      ]) {
        testWidgets('$scene：$name的進度圈達 3:1 且讀屏宣告進度', (tester) async {
          final semantics = tester.ensureSemantics();
          final trips = _MockTripRepository();
          when(
            () => trips.fetchNotes(any()),
          ).thenAnswer((_) async => const TripNotes());
          await _expectIndicatorReadable(
            tester,
            '$scene-$name',
            brightness: brightness,
            overrides: [
              tripRepositoryProvider.overrideWithValue(trips),
              tripPrintDataProvider.overrideWith(
                (ref, tripId) => const TripPrintData(
                  trip: Trip(id: 'trip-1', name: 'okinawa', title: '沖繩'),
                  days: [],
                  notes: TripNotes(),
                ),
              ),
              tripPrintActionsProvider.overrideWithValue(
                _PendingPrintActions(),
              ),
            ],
            child: const TripPrintScreen(tripId: 'trip-1'),
            act: () async {
              if (name == '列印') {
                await tester.tap(find.byKey(const ValueKey('trip-print-do')));
                return;
              }
              await tester.tap(find.byKey(const ValueKey('trip-print-more')));
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(const ValueKey('trip-print-pdf')));
            },
          );
          final progress = tester
              .getSemantics(find.bySemanticsLabel(RegExp(busyLabel)))
              .getSemanticsData();
          expect(progress.flagsCollection.isLiveRegion, isTrue);
          final trigger = tester
              .getSemantics(find.bySemanticsLabel(RegExp('^$button(\n|\$)')))
              .getSemanticsData();
          expect(trigger.flagsCollection.isButton, isTrue);
          expect(trigger.flagsCollection.isEnabled, ui.Tristate.isFalse);
          semantics.dispose();
        }, variant: variant);
      }

      for (final (name, key) in [
        ('列印', 'public-share-print'),
        ('匯出 PDF', 'public-share-pdf'),
        ('複製行程', 'public-share-clone'),
      ]) {
        testWidgets('$scene：公開分享頁$name的進度圈達 3:1', (tester) async {
          final trips = _MockTripRepository();
          when(() => trips.fetchPublicTripShare(any())).thenAnswer(
            (_) async => const PublicTripShare(
              name: 'okinawa',
              title: '沖繩',
              sharedBy: 'Ray',
              destinations: ['那霸'],
              days: [],
              notes: TripNotes(),
            ),
          );
          final account = _MockAccountRepository();
          when(
            () => account.clonePublicTripShare(any()),
          ).thenAnswer((_) => Completer<String>().future);
          await _expectIndicatorReadable(
            tester,
            '$scene-公開分享頁$name',
            brightness: brightness,
            overrides: [
              tripRepositoryProvider.overrideWithValue(trips),
              accountRepositoryProvider.overrideWithValue(account),
              authStateProvider.overrideWith(_SignedInAuth.new),
              tripPrintActionsProvider.overrideWithValue(
                _PendingPrintActions(),
              ),
            ],
            child: const PublicShareScreen(token: 's1'),
            act: () => tester.tap(find.byKey(ValueKey(key))),
          );
        }, variant: variant);
      }

      testWidgets('$scene：匯入行程中的進度圈達 3:1', (tester) async {
        final trips = _MockTripRepository();
        when(
          () => trips.importTripJson(any()),
        ).thenAnswer((_) => Completer<String>().future);
        await _expectIndicatorReadable(
          tester,
          '$scene-匯入行程',
          brightness: brightness,
          overrides: [
            tripRepositoryProvider.overrideWithValue(trips),
            tripImportFilePickerProvider.overrideWithValue(_FakePicker()),
            myTripsProvider.overrideWith(
              (ref) => Stream.value(const [
                TripSummary(tripId: 'trip-1', name: 'okinawa', title: '沖繩'),
              ]),
            ),
          ],
          child: const TripsListScreen(),
          act: () async {
            await tester.tap(find.byKey(const ValueKey('trips-sort-button')));
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('trips-list-import-trigger')),
            );
          },
        );
      }, variant: variant);
    }
  }
}

Future<void> _expectIndicatorReadable(
  WidgetTester tester,
  String scene, {
  required Brightness brightness,
  required Widget child,
  List<Override> overrides = const [],
  Future<void> Function()? act,
}) async {
  await tester.binding.setSurfaceSize(const Size(393, 852));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final boundary = GlobalKey();
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => child)],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          routerConfig: router,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  if (act != null) await act();
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }

  final indicator = find.byType(CircularProgressIndicator);
  expect(indicator, findsOneWidget);
  const scale = 3.0;
  final rect = tester.getRect(indicator);
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final ratio = (await tester.runAsync(() async {
    final image = await render.toImage(pixelRatio: scale);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final width = image.width;
    image.dispose();
    final counts = <Color, int>{};
    for (var y = (rect.top * scale).ceil(); y < rect.bottom * scale; y++) {
      for (var x = (rect.left * scale).ceil(); x < rect.right * scale; x++) {
        final offset = (y * width + x) * 4;
        final color = Color.fromARGB(
          bytes.getUint8(offset + 3),
          bytes.getUint8(offset),
          bytes.getUint8(offset + 1),
          bytes.getUint8(offset + 2),
        );
        counts.update(color, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final backing = counts.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key
        .computeLuminance();
    final ratios = [
      for (final MapEntry(key: color, value: count) in counts.entries)
        for (var i = 0; i < count; i++)
          switch (color.computeLuminance()) {
            final l when l > backing => (l + .05) / (backing + .05),
            final l => (backing + .05) / (l + .05),
          },
    ]..sort((a, b) => b.compareTo(a));
    return ratios.take(10).reduce((a, b) => a + b) / 10;
  }))!;
  if (const bool.fromEnvironment('PRINT_CONTRAST')) {
    debugPrint('CONTRAST $scene ${ratio.toStringAsFixed(2)}');
  }
  expect(ratio, greaterThanOrEqualTo(3), reason: '$scene 的進度圈對比不足 3:1');
}
