import '../../helpers/note_link_channels.dart';
import '../../support/menu_probe.dart';
import '../../support/picker_map.dart';
import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_form.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/favorites_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/features/trip_detail/entry_poi_screen.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/models/recompute_travel.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/theme/tokens.dart';

class _MockTripRepository extends Mock implements TripRepository {}

class _MockPoiRepository extends Mock implements PoiRepository {}

class _MockFavoritesRepository extends Mock implements FavoritesRepository {}

const _entry = TimelineEntry(
  id: 11,
  sortOrder: 0,
  title: '首里城',
  version: 2,
  entryPoisVersion: '4',
  master: EntryPoiInfo(
    poiId: 501,
    name: '首里城公園',
    type: 'attraction',
    rating: 4.4,
    note: '世界遺產',
  ),
  alternates: [
    EntryPoiInfo(
      poiId: 502,
      name: '玉陵',
      type: 'restaurant',
      lat: 35.6812,
      lng: 139.7671,
      sortOrder: 2,
      reservation: '已訂位 18:00',
      reservationUrl: 'https://book.example/abc',
    ),
    EntryPoiInfo(poiId: 503, name: '識名園', type: 'attraction', sortOrder: 3),
  ],
);

const _sameDayWithOkinawaSibling = [
  TripDay(
    id: 1,
    dayNum: 1,
    version: 1,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        title: '首里城',
        version: 2,
        master: EntryPoiInfo(poiId: 501, name: '首里城公園'),
      ),
      TimelineEntry(
        id: 12,
        sortOrder: 1,
        title: '國際通',
        version: 1,
        master: EntryPoiInfo(
          poiId: 601,
          name: '國際通',
          lat: 26.2148,
          lng: 127.6792,
        ),
      ),
    ],
  ),
];

const _favorite = PoiFavorite(
  id: 7,
  userId: 'u1',
  poiId: 701,
  favoritedAt: '2026-07-09T00:00:00Z',
  poiName: '波上宮',
  poiAddress: '那霸市若狹',
  poiType: 'attraction',
);

Future<void> _pump(
  WidgetTester tester,
  _MockTripRepository repo, {
  _MockPoiRepository? poiRepo,
  _MockFavoritesRepository? favoritesRepo,
  TimelineEntry entry = _entry,
  List<TripDay> tripDays = const <TripDay>[],
  ReservationUrlLauncher reservationUrlLauncher = launchReservationUrl,
  Object? entryError,
  PickerMap? map,
  Stream<TimelineEntry> Function()? watchEntry,
  bool inSheet = false,
  bool readDays = false,
}) async {
  if (tester.view.physicalSize == const Size(2400, 1800)) {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    ProviderScope(
      retry: entryError != null || readDays ? (_, _) => null : null,
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        entryDetailProvider((tripId: 't1', entryId: 11)).overrideWith(
          (ref) => entryError != null
              ? Stream<TimelineEntry>.error(entryError)
              : watchEntry?.call() ?? Stream.value(entry),
        ),
        if (!readDays)
          tripDaysProvider('t1').overrideWith((ref) => Stream.value(tripDays)),
        tripMapCanvasBuilderProvider.overrideWithValue(
          (map ?? PickerMap()).build,
        ),
        if (poiRepo != null) poiRepositoryProvider.overrideWithValue(poiRepo),
        if (favoritesRepo != null)
          favoritesRepositoryProvider.overrideWithValue(favoritesRepo),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: inSheet
            ? Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppTaskSheet<void>(
                    context,
                    builder: (_) =>
                        const EntryPoiScreen(tripId: 't1', entryId: 11),
                  ),
                  child: const Text('開啟'),
                ),
              )
            : EntryPoiScreen(
                tripId: 't1',
                entryId: 11,
                reservationUrlLauncher: reservationUrlLauncher,
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _swipeDown(WidgetTester tester) => tester.timedDragFrom(
  const Offset(195, 20),
  const Offset(0, 700),
  const Duration(milliseconds: 800),
);

Future<void> _openMore(WidgetTester tester, int poiId) async {
  final more = find.byKey(ValueKey('alt-more-$poiId'));
  await tester.ensureVisible(more);
  await tester.tap(more);
  await tester.pumpAndSettle();
}

final _pickerSubmit = find.byKey(const ValueKey('place-picker-submit'));

bool _canSubmit(WidgetTester tester) =>
    tester.widget<TpToolbarConfirmButton>(_pickerSubmit).onPressed != null;

Future<void> _openAlternateDelete(WidgetTester tester, int poiId) async {
  final dismissKey = ValueKey('alt-swipe-$poiId');
  await tester.drag(find.byKey(dismissKey), const Offset(-240, 0));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(ValueKey<Object>(('swipe-delete-action', dismissKey))),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(
    () => registerFallbackValue(const PoiSearchResult(placeId: 'x', name: 'x')),
  );

  testWidgets('顯示正選 + 備選 + 新增備選鈕', (tester) async {
    await _pump(tester, _MockTripRepository());
    expect(find.text('首里城公園'), findsOneWidget);
    expect(find.text('玉陵'), findsOneWidget);
    expect(find.text('識名園'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-alternate')), findsOneWidget);
  });

  testWidgets('單獨讀取正選 POI 名稱時可辨識正選角色', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pump(tester, _MockTripRepository());

      expect(
        tester.getSemantics(find.text('首里城公園')).label,
        startsWith('正選地點，首里城公園'),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('訂位資訊有連結時可外開 reservationUrl', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      _MockTripRepository(),
      reservationUrlLauncher: (url) async => opened.add(url),
    );

    expect(find.text('訂位：已訂位 18:00'), findsOneWidget);

    final link = find.byKey(const ValueKey('poi-reservation-link-502'));
    expect(link, findsOneWidget);
    expect(
      tester.getSize(link).shortestSide,
      greaterThanOrEqualTo(TpSpacing.tapMin),
    );

    await tester.tap(link);
    await tester.pump();

    expect(opened.single.toString(), 'https://book.example/abc');
  });

  testWidgets('窄版最大字級仍可開啟完整長訂位連結', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    const url =
        'https://book.example/reservations/very-long-reference-'
        '0123456789abcdefghijklmnopqrstuvwxyz0123456789';
    final opened = <Uri>[];
    await _pump(
      tester,
      _MockTripRepository(),
      entry: const TimelineEntry(
        id: 11,
        sortOrder: 0,
        title: '首里城',
        version: 2,
        master: EntryPoiInfo(poiId: 501, name: '首里城公園'),
        alternates: [
          EntryPoiInfo(
            poiId: 502,
            name: '玉陵',
            reservation: '已訂位 18:00，確認碼 ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789',
            reservationUrl: url,
          ),
        ],
      ),
      reservationUrlLauncher: (value) async => opened.add(value),
    );

    final link = find.byKey(const ValueKey('poi-reservation-link-502'));
    await tester.scrollUntilVisible(link, 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(link);
    await tester.pump();
    expect(opened.single.toString(), url);
    final setMaster = find.byKey(const ValueKey('alt-setmaster-502'));
    await tester.ensureVisible(setMaster);
    await tester.pumpAndSettle();
    await tester.tap(setMaster);
    await tester.pumpAndSettle();
    expect(find.text('設為正選？'), findsOneWidget);
  });

  testWidgets('訂位連結外開失敗持續顯示易懂錯誤且可重新開啟', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      _MockTripRepository(),
      reservationUrlLauncher: (url) async {
        opened.add(url);
        if (opened.length == 1) throw Exception('platform launch failed');
      },
    );

    final link = find.byKey(const ValueKey('poi-reservation-link-502'));
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));

    expect(find.text('無法開啟訂位連結'), findsOneWidget);
    expect(find.textContaining('platform launch failed'), findsNothing);
    expect(find.text('玉陵'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.widgetWithText(TextButton, '關閉'));
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(opened, [
      Uri.parse('https://book.example/abc'),
      Uri.parse('https://book.example/abc'),
    ]);
    expect(find.text('無法開啟訂位連結'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('設為正選 → 確認後 setEntryMaster(poiId, entryPoisVersion)', (
    tester,
  ) async {
    final repo = _MockTripRepository();
    when(
      () => repo.setEntryMaster(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recomputeTravel(
        tripId: any(named: 'tripId'),
        day: any(named: 'day'),
      ),
    ).thenAnswer((_) async => const RecomputeTravelStats());
    await _pump(
      tester,
      repo,
      tripDays: const [
        TripDay(id: 1, dayNum: 1, version: 1, timeline: [_entry]),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('alt-setmaster-502')));
    await tester.pumpAndSettle();

    expect(find.text('設為正選？'), findsOneWidget);
    expect(find.text('要將「玉陵」設為此停留點的正選嗎？'), findsOneWidget);
    verifyNever(
      () => repo.setEntryMaster(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    );

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '設為正選'));
    await tester.pumpAndSettle();

    verify(
      () => repo.setEntryMaster(
        tripId: 't1',
        entryId: 11,
        poiId: 502,
        entryPoisVersion: '4',
      ),
    ).called(1);
    verify(() => repo.recomputeTravel(tripId: 't1', day: '1')).called(1);
  });

  testWidgets('設為正選跨區域時顯示距離警示', (tester) async {
    await _pump(
      tester,
      _MockTripRepository(),
      tripDays: _sameDayWithOkinawaSibling,
    );

    await tester.tap(find.byKey(const ValueKey('alt-setmaster-502')));
    await tester.pumpAndSettle();

    expect(find.textContaining('新正選距離本日其他點約'), findsOneWidget);
    expect(find.textContaining('可能跨區，前後車程會誤算'), findsOneWidget);
  });

  testWidgets('左滑備選只揭露刪除，確認後才 removeEntryAlternate', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    await _pump(tester, repo);

    await _openAlternateDelete(tester, 502);
    expect(find.text('移除備選景點？'), findsOneWidget);
    verifyNever(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    );

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '刪除'));
    await tester.pumpAndSettle();

    verify(
      () => repo.removeEntryAlternate(
        tripId: 't1',
        entryId: 11,
        poiId: 502,
        entryPoisVersion: '4',
      ),
    ).called(1);
  });

  testWidgets('備選刪除確認取消不呼叫 repository', (tester) async {
    final repo = _MockTripRepository();
    await _pump(tester, repo);

    await _openAlternateDelete(tester, 502);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
    await tester.pumpAndSettle();

    verifyNever(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    );
  });

  testWidgets('備選刪除 pending 顯示進度、鎖定返回且不重複送出', (tester) async {
    final repo = _MockTripRepository();
    final pending = Completer<void>();
    when(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) => pending.future);
    await _pump(tester, repo);

    await _openAlternateDelete(tester, 502);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '刪除'));
    await tester.pump();

    expect(find.byKey(const ValueKey('delete-progress')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    verify(
      () => repo.removeEntryAlternate(
        tripId: 't1',
        entryId: 11,
        poiId: 502,
        entryPoisVersion: '4',
      ),
    ).called(1);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const ValueKey('delete-progress')), findsOneWidget);
    verifyNoMoreInteractions(repo);

    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('備選刪除失敗保留資料與持續錯誤，重試不需重新確認', (tester) async {
    final repo = _MockTripRepository();
    var attempts = 0;
    when(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) throw Exception('offline');
    });
    await _pump(tester, repo);

    await _openAlternateDelete(tester, 502);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '刪除'));
    await tester.pumpAndSettle();

    expect(find.text('玉陵'), findsOneWidget);
    expect(find.text('刪除失敗，原資料已保留'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    verify(
      () => repo.removeEntryAlternate(
        tripId: 't1',
        entryId: 11,
        poiId: 502,
        entryPoisVersion: '4',
      ),
    ).called(2);
    expect(find.text('刪除失敗，原資料已保留'), findsNothing);
  });

  testWidgets('操作未回來就離開管理地點 → 不得因 use-after-dispose 崩潰', (tester) async {
    // _run 的 `if (!context.mounted) return` 原本排在兩個 ref.invalidate 之後,
    // 只護住了 showAppNotice。await 期間使用者離開 → ref.invalidate 擲 StateError
    // (非 Exception,`on Exception` 攔不到)→ 未捕捉例外 → 崩潰。
    final repo = _MockTripRepository();
    final pending = Completer<void>();
    when(
      () => repo.removeEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) => pending.future);
    await _pump(tester, repo);

    await _openAlternateDelete(tester, 502);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '刪除'));
    await tester.pump();

    // 回應抵達前離開頁面。
    await tester.pumpWidget(const SizedBox.shrink());

    pending.complete();
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('下移備選 → reorderEntryAlternates', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderEntryAlternates(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        order: any(named: 'order'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    await _pump(tester, repo);

    await _openMore(tester, 502);
    expect(openMenuEntries(tester), [
      '編輯地點資訊',
      '｜',
      '×上移一格',
      '下移一格',
      '｜',
      '移除備選',
    ]);
    await tester.tap(find.text('下移一格'));
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderEntryAlternates(
        tripId: 't1',
        entryId: 11,
        order: [503, 502],
        entryPoisVersion: '4',
      ),
    ).called(1);
  });

  testWidgets('備選下移並重新載入後維持同一 POI 的語意節點', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final repo = _MockTripRepository();
      var currentEntry = _entry;
      when(
        () => repo.watchEntry(tripId: 't1', entryId: 11),
      ).thenAnswer((_) => Stream.value(currentEntry));
      when(
        () => repo.reorderEntryAlternates(
          tripId: 't1',
          entryId: 11,
          order: [503, 502],
          entryPoisVersion: '4',
        ),
      ).thenAnswer((_) async {
        currentEntry = TimelineEntry(
          id: 11,
          sortOrder: 0,
          title: '首里城',
          version: 2,
          entryPoisVersion: '5',
          master: _entry.master,
          alternates: [_entry.alternates[1], _entry.alternates[0]],
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tripRepositoryProvider.overrideWithValue(repo),
            tripDaysProvider('t1').overrideWith((ref) => Stream.value([])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const EntryPoiScreen(tripId: 't1', entryId: 11),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final nameNodeId = tester.getSemantics(find.text('玉陵')).id;
      final setMaster = find.byKey(const ValueKey('alt-setmaster-502'));
      final setMasterNode = tester.getSemantics(setMaster);
      expect(setMasterNode.label, '將玉陵設為正選');
      final setMasterNodeId = setMasterNode.id;

      await _openMore(tester, 502);
      await tester.tap(find.text('下移一格'));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('玉陵')).dy,
        greaterThan(tester.getTopLeft(find.text('識名園')).dy),
      );
      expect(tester.getSemantics(find.text('玉陵')).label, contains('備選地點，玉陵'));
      expect(tester.getSemantics(find.text('玉陵')).id, nameNodeId);
      expect(tester.getSemantics(setMaster).id, setMasterNodeId);
      expect(
        tester
            .getSemantics(setMaster)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('編輯資訊 → 改備註 → 儲存呼叫 updateEntryPoi', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateEntryPoi(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        reservation: any(named: 'reservation'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((_) async => null);
    await _pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('poi-note')), '記得拍照');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('poi-save')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateEntryPoi(
        tripId: 't1',
        entryId: 11,
        poiId: 501,
        note: '記得拍照',
        poiType: 'attraction',
        reservation: any(named: 'reservation'),
      ),
    ).called(1);
  });

  for (final (way, leave) in [
    ('往下滑', _swipeDown),
    ('系統返回', (tester) => tester.binding.handlePopRoute()),
    ('按 ✕', (tester) => tester.tap(find.byTooltip('取消'))),
  ]) {
    testWidgets('手機視窗裡管理地點有未儲存內容，$way先確認；捨棄後回管理地點', (tester) async {
      await _pump(tester, _MockTripRepository(), inSheet: true);
      await tester.tap(find.text('開啟'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('poi-note')), '還沒存');
      await tester.pumpAndSettle();

      await leave(tester);
      await tester.pumpAndSettle();
      expect(find.text('捨棄變更'), findsOneWidget);
      expect(find.text('還沒存'), findsOneWidget);

      await tester.tapAt(const Offset(195, 780));
      await tester.pumpAndSettle();
      expect(find.text('捨棄變更'), findsNothing);
      expect(find.text('還沒存').hitTestable(), findsOneWidget);

      await leave(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('捨棄變更'));
      await tester.pumpAndSettle();
      expect(find.text('管理地點'), findsOneWidget);
      expect(find.byKey(const ValueKey('poi-note')), findsNothing);
    });
  }

  testWidgets('窄版最大字級與鍵盤下長備註及訂位資訊仍可編輯並送出', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);

    final repo = _MockTripRepository();
    when(
      () => repo.updateEntryPoi(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        reservation: any(named: 'reservation'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((_) async => null);
    await _pump(tester, repo);
    expect(tester.takeException(), isNull);

    // 最大字級下「編輯」鈕可能落在視窗之外；往上捲到點得到為止（與真人操作一致）。
    final editMaster = find.byKey(const ValueKey('poi-edit-master'));
    for (
      var i = 0;
      i < 12 && editMaster.hitTestable().evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await tester.pump();
    }
    expect(
      editMaster.hitTestable(),
      findsOneWidget,
      reason: '捲動後仍點不到，不是測試機制的問題而是真的到不了',
    );
    await tester.tap(editMaster);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '編輯 sheet 初始版面');
    const note = '訂位備註包含多位旅伴與特殊需求，請櫃檯保留靠窗座位並確認抵達時間。';
    const reservation =
        'https://booking.example.com/reservations/very-long-booking-reference-1234567890';
    Future<void> reveal(String key) async {
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      position.jumpTo(0);
      await tester.pumpAndSettle();
      final target = find.byKey(ValueKey(key)).hitTestable();
      while (target.evaluate().isEmpty &&
          position.pixels < position.maxScrollExtent) {
        position.jumpTo(
          (position.pixels + 40).clamp(0, position.maxScrollExtent),
        );
        await tester.pumpAndSettle();
      }
      expect(target, findsOneWidget, reason: key);
    }

    await reveal('poi-reservation');
    await tester.enterText(
      find.byKey(const ValueKey('poi-reservation')),
      reservation,
    );
    await reveal('poi-note');
    await tester.enterText(find.byKey(const ValueKey('poi-note')), note);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final key in ['poi-type', 'poi-reservation', 'poi-note', 'poi-save']) {
      await reveal(key);
    }
    await tester.tap(find.byKey(const ValueKey('poi-save')));
    await tester.pumpAndSettle();

    verify(
      () => repo.updateEntryPoi(
        tripId: 't1',
        entryId: 11,
        poiId: 501,
        note: note,
        poiType: 'attraction',
        reservation: reservation,
      ),
    ).called(1);
  });

  testWidgets('編輯資訊在同一個視窗推入，pending 鎖定且失敗保留全部輸入', (tester) async {
    final repo = _MockTripRepository();
    final firstAttempt = Completer<int?>();
    var attempts = 0;
    when(
      () => repo.updateEntryPoi(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        note: any(named: 'note'),
        poiType: any(named: 'poiType'),
        reservation: any(named: 'reservation'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((_) {
      attempts++;
      return attempts == 1 ? firstAttempt.future : Future.value();
    });
    await _pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
    await tester.pumpAndSettle();
    expect(find.text('編輯地點資訊'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('poi-note')), '記得拍照');
    await tester.enterText(
      find.byKey(const ValueKey('poi-reservation')),
      'https://example.com/book',
    );
    await tester.tap(find.byKey(const ValueKey('poi-save')));
    await tester.pump();

    expect(find.bySemanticsLabel('儲存中'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('poi-note'))).enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('poi-reservation')))
          .enabled,
      isFalse,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('編輯地點資訊'), findsWidgets);
    expect(attempts, 1);

    firstAttempt.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('poi-save')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('poi-note')))
          .controller!
          .text,
      '記得拍照',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('poi-reservation')))
          .controller!
          .text,
      'https://example.com/book',
    );
    expect(find.text('儲存失敗，輸入內容已保留，請重試'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('poi-save')));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byKey(const ValueKey('poi-save')), findsNothing);
  });

  testWidgets('編輯資訊改後還原時 Save disabled，取消可直接關閉', (tester) async {
    final repo = _MockTripRepository();
    await _pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('poi-note')), '暫存內容');
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('poi-note')), '世界遺產');
    await tester.pump();

    expect(
      tester
          .widget<TpToolbarConfirmButton>(
            find.byKey(const ValueKey('poi-save')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poi-save')), findsNothing);
    expect(find.text('捨棄變更'), findsNothing);
  });

  testWidgets('清空備註會送出空字串，不是略過', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.updateEntryPoi(
        tripId: 't1',
        entryId: 11,
        poiId: 501,
        note: '',
        poiType: 'attraction',
        reservation: '',
      ),
    ).thenAnswer((_) async => null);
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('poi-note')), '');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('poi-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poi-save')), findsNothing);
    expect(find.text('已儲存'), findsOneWidget);
  });

  for (final (what, theirs, asks) in [
    ('同一則備註', '旅伴寫的', true),
    ('別的內容', '世界遺產', false),
  ]) {
    testWidgets('編輯資訊時旅伴改了$what：${asks ? '先問再覆蓋' : '合併後存好'}', (tester) async {
      final repo = _MockTripRepository();
      final sent = <(String?, String?, int?)>[];
      TimelineEntry entry(int version, {String? note, String? reservation}) =>
          TimelineEntry(
            id: 11,
            sortOrder: 0,
            title: '首里城',
            version: 1,
            master: EntryPoiInfo(
              poiId: 501,
              name: '首里城',
              type: 'attraction',
              note: note,
              reservation: reservation,
              version: version,
            ),
          );
      when(
        () => repo.fetchEntry(tripId: 't1', entryId: 11),
      ).thenAnswer((_) async => entry(8, note: theirs, reservation: '旅伴訂的'));
      when(
        () => repo.updateEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poiId: any(named: 'poiId'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          reservation: any(named: 'reservation'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenAnswer((call) async {
        final version = call.namedArguments[#expectedVersion] as int?;
        sent.add((
          call.namedArguments[#note] as String?,
          call.namedArguments[#reservation] as String?,
          version,
        ));
        if (version == 8) return 9;
        throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
      });
      await _pump(tester, repo, entry: entry(7, note: '世界遺產'));
      await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('poi-note')), '我寫的');
      await tester.pump();
      Future<void> save() async {
        await tester.tap(find.byKey(const ValueKey('poi-save')));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 400));
        }
      }

      await save();
      if (asks) {
        expect(sent, [('我寫的', '', 7)]);
        await tester.tap(find.text('繼續編輯'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextField, '我寫的'), findsOneWidget);
        await save();
        await tester.tap(find.text('保留我的版本'));
        await tester.pumpAndSettle();
      }
      await tester.pump();
      expect(sent.last, ('我寫的', '旅伴訂的', 8));
      expect(find.text('已儲存'), findsOneWidget);
    });
  }

  group('編輯資訊時地點因改分類換了識別碼', () {
    const seen = TimelineEntry(
      id: 11,
      sortOrder: 0,
      title: '首里城',
      version: 1,
      entryPoisVersion: '5',
      master: EntryPoiInfo(
        poiId: 501,
        name: '首里城',
        type: 'attraction',
        note: '世界遺產',
        version: 7,
      ),
      alternates: [
        EntryPoiInfo(
          poiId: 502,
          name: '花織そば',
          type: 'restaurant',
          note: '賣完就關',
          version: 3,
        ),
      ],
    );
    late TimelineEntry cloud;
    late List<(int, String?, String?, int?)> sent;
    late _MockTripRepository repo;

    TimelineEntry stop({
      EntryPoiInfo? master,
      List<EntryPoiInfo>? alternates,
      String structure = '5',
    }) => TimelineEntry(
      id: 11,
      sortOrder: 0,
      title: '首里城',
      version: 1,
      entryPoisVersion: structure,
      master: master ?? seen.master,
      alternates: alternates ?? seen.alternates,
    );

    EntryPoiInfo place(
      int poiId,
      String type, {
      String name = '首里城',
      String note = '世界遺產',
      int version = 8,
    }) => EntryPoiInfo(
      poiId: poiId,
      name: name,
      type: type,
      note: note,
      version: version,
    );

    setUp(() {
      cloud = seen;
      sent = [];
      repo = _MockTripRepository();
      when(
        () => repo.fetchEntry(tripId: 't1', entryId: 11),
      ).thenAnswer((_) async => cloud);
      when(
        () => repo.updateEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poiId: any(named: 'poiId'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          reservation: any(named: 'reservation'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenAnswer((call) async {
        final poiId = call.namedArguments[#poiId] as int;
        final version = call.namedArguments[#expectedVersion] as int?;
        sent.add((
          poiId,
          call.namedArguments[#note] as String?,
          call.namedArguments[#poiType] as String?,
          version,
        ));
        final row = [
          ?cloud.master,
          ...cloud.alternates,
        ].where((poi) => poi.poiId == poiId).firstOrNull;
        if (row == null) {
          throw const ApiError(
            status: 404,
            code: 'DATA_NOT_FOUND',
            message: 'x',
          );
        }
        if (row.version != version) {
          throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
        }
        return version! + 1;
      });
    });

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('poi-save')));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    Future<void> openMaster(WidgetTester tester) async {
      await _pump(tester, repo, entry: seen);
      await tester.tap(find.byKey(const ValueKey('poi-edit-master')));
      await tester.pumpAndSettle();
    }

    Future<void> typeNote(WidgetTester tester) async {
      await tester.enterText(find.byKey(const ValueKey('poi-note')), '我寫的');
      await tester.pump();
    }

    testWidgets('旅伴只改分類：備註存到同一個地點，分類留旅伴的', (tester) async {
      await openMaster(tester);
      await typeNote(tester);
      cloud = stop(master: place(901, 'shopping'));
      await save(tester);
      expect(sent.last, (901, '我寫的', 'shopping', 8));
      expect(find.text('已儲存'), findsOneWidget);
    });

    testWidgets('備選被改分類也一樣', (tester) async {
      await _pump(tester, repo, entry: seen);
      await _openMore(tester, 502);
      await tester.tap(find.text('編輯地點資訊').last);
      await tester.pumpAndSettle();
      await typeNote(tester);
      cloud = stop(
        alternates: [
          place(902, 'shopping', name: '花織そば', note: '賣完就關', version: 4),
        ],
      );
      await save(tester);
      expect(sent.last, (902, '我寫的', 'shopping', 4));
      expect(find.text('已儲存'), findsOneWidget);
    });

    testWidgets('旅伴改分類又改了同一則備註：先問', (tester) async {
      await openMaster(tester);
      await typeNote(tester);
      cloud = stop(master: place(901, 'shopping', note: '旅伴寫的'));
      await save(tester);
      expect(sent, hasLength(1));
      await tester.tap(find.text('保留我的版本'));
      await tester.pumpAndSettle();
      expect(sent.last, (901, '我寫的', 'shopping', 8));
    });

    testWidgets('我改分類的回應遺失，再按一次就完成，不重複寫入', (tester) async {
      await openMaster(tester);
      await tester.tap(find.byKey(const ValueKey('poi-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('購物').last);
      await tester.pumpAndSettle();
      await typeNote(tester);
      cloud = stop(master: place(901, 'shopping', note: '我寫的'));
      await save(tester);
      expect(sent, [(501, '我寫的', 'shopping', 7)]);
      expect(find.text('已儲存'), findsOneWidget);
      expect(find.byKey(const ValueKey('poi-save')), findsNothing);
    });

    for (final (what, changed) in [
      (
        '換成同名的另一家',
        stop(master: place(555, 'shopping', version: 9), structure: '6'),
      ),
      ('同一個位置是別的名稱', stop(master: place(555, 'shopping', name: '別的店'))),
      ('版本沒有增加', stop(master: place(555, 'shopping', version: 7))),
      (
        '原本就在清單裡的備選補上來',
        stop(
          master: place(502, 'restaurant', version: 9),
          alternates: const [],
        ),
      ),
    ]) {
      testWidgets('不能確定是同一個地點（$what）：不存，輸入還在', (tester) async {
        await openMaster(tester);
        await typeNote(tester);
        cloud = changed;
        await save(tester);
        expect(sent, hasLength(1));
        expect(find.text('儲存失敗，輸入內容已保留，請重試'), findsOneWidget);
        expect(find.widgetWithText(TextField, '我寫的'), findsOneWidget);
      });
    }
  });

  testWidgets('「…」可以編輯備選的地點資訊', (tester) async {
    await _pump(tester, _MockTripRepository());
    await _openMore(tester, 502);
    await tester.tap(find.text('編輯地點資訊').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '已訂位 18:00'), findsOneWidget);
    expect(find.text('餐廳'), findsOneWidget);
  });

  testWidgets('沒有地點時可以選擇地點，備選空白時說明怎麼加入', (tester) async {
    await _pump(
      tester,
      _MockTripRepository(),
      entry: const TimelineEntry(id: 11, sortOrder: 0, title: '待定', version: 1),
    );
    expect(find.text('選擇地點'), findsOneWidget);
    expect(find.text('編輯地點資訊'), findsNothing);
    expect(find.text('還沒有備選'), findsOneWidget);
    expect(find.textContaining('按右上角的 ＋ 加入'), findsOneWidget);
  });

  testWidgets('地點載入失敗顯示人話錯誤頁（liveRegion）與重試，不外洩例外字串', (tester) async {
    final repo = _MockTripRepository();
    await _pump(tester, repo, entryError: Exception('SECRET-internal-trace'));

    expect(find.textContaining('SECRET-internal-trace'), findsNothing);
    expect(find.text('無法載入地點，請稍後再試'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('entry-poi-load-error')))
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  });

  void stubSearch(
    _MockPoiRepository poiRepo,
    Future<List<PoiSearchResult>> Function() answer,
  ) => when(
    () => poiRepo.searchPois(
      q: any(named: 'q'),
      limit: any(named: 'limit'),
      region: any(named: 'region'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer((_) => answer());

  Future<void> openPicker(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.byKey(const ValueKey('entry-add-search-field')),
      query,
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(_pickerSubmit);
    await tester.pumpAndSettle();
  }

  Future<_MockPoiRepository> openPickerSearch(
    WidgetTester tester,
    Future<List<PoiSearchResult>> Function() answer,
  ) async {
    final poiRepo = _MockPoiRepository();
    stubSearch(poiRepo, answer);
    await _pump(tester, _MockTripRepository(), poiRepo: poiRepo);
    await openPicker(tester, 'add-alternate');
    await search(tester, '拉麵');
    return poiRepo;
  }

  Finder liveMessage(String message) => find.ancestor(
    of: find.text(message),
    matching: find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.liveRegion == true,
    ),
  );

  testWidgets('地點搜尋失敗顯示人話文案與重試，重試成功後出現結果', (tester) async {
    var calls = 0;
    await openPickerSearch(tester, () async {
      calls++;
      if (calls == 1) throw Exception('SECRET-search');
      return const [PoiSearchResult(placeId: 'p9', name: '通堂拉麵')];
    });

    expect(find.textContaining('SECRET-search'), findsNothing);
    expect(liveMessage('搜尋失敗，請稍後再試'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('place-list-retry')));
    await tester.pumpAndSettle();
    expect(find.text('搜尋失敗，請稍後再試'), findsNothing);
    expect(find.text('通堂拉麵'), findsOneWidget);
  });

  testWidgets('地點搜尋遇地圖查詢額度暫時用完時請使用者稍後再試', (tester) async {
    await openPickerSearch(
      tester,
      () async => throw ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '查詢額度暫時用完，請稍後再試',
          'reason': 'upstream_rate_limit',
          'resumeAt': '2026-12-13T08:01:00.000Z',
          'resumeDate': '2026-12-13',
        },
      }),
    );

    expect(find.text('查詢額度暫時用完，請稍後再試'), findsOneWidget);
    expect(find.text('搜尋失敗，請稍後再試'), findsNothing);
    expect(find.byKey(const ValueKey('place-list-retry')), findsOneWidget);
  });

  testWidgets('地點搜尋查無結果顯示空狀態文案', (tester) async {
    await openPickerSearch(tester, () async => const <PoiSearchResult>[]);
    expect(find.text('找不到符合的地點，可以改用「自訂」。'), findsOneWidget);
  });

  testWidgets('收藏載入失敗顯示重試，重試成功後出現收藏', (tester) async {
    final favoritesRepo = _MockFavoritesRepository();
    var calls = 0;
    when(favoritesRepo.fetchFavorites).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('SECRET-fav');
      return const [_favorite];
    });
    await _pump(tester, _MockTripRepository(), favoritesRepo: favoritesRepo);
    await openPicker(tester, 'add-alternate');
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();

    expect(liveMessage('載入收藏失敗，請稍後再試'), findsWidgets);
    expect(find.textContaining('SECRET-fav'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('place-list-retry')));
    await tester.pumpAndSettle();
    expect(find.text('波上宮'), findsOneWidget);
  });

  testWidgets('加入備選：點選只是選取，按 ✓ 才加入', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    when(
      () => repo.addEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poi: any(named: 'poi'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    stubSearch(
      poiRepo,
      () async => const [
        PoiSearchResult(placeId: 'p8', name: '首里そば'),
        PoiSearchResult(placeId: 'p9', name: '通堂拉麵'),
      ],
    );
    await _pump(tester, repo, poiRepo: poiRepo);
    await openPicker(tester, 'add-alternate');
    expect(find.text('加入備選'), findsOneWidget);
    expect(find.text('目前'), findsNothing);
    expect(_canSubmit(tester), isFalse);

    await search(tester, '拉麵');
    await tester.tap(find.text('首里そば'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('通堂拉麵'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final row in tester.widgetList<TpFormChoiceRow>(
          find.byType(TpFormChoiceRow),
        ))
          row.selected,
      ],
      [false, true],
    );
    expect(find.byKey(const ValueKey('entry-add-poi-type-p9')), findsNothing);
    verifyZeroInteractions(repo);
    expect(_canSubmit(tester), isTrue);

    await submit(tester);
    final poi =
        verify(
              () => repo.addEntryAlternate(
                tripId: 't1',
                entryId: 11,
                poi: captureAny(named: 'poi'),
                entryPoisVersion: '4',
              ),
            ).captured.single
            as PoiSearchResult;
    expect(poi.placeId, 'p9');
    expect(find.text('管理地點'), findsOneWidget);
    expect(_pickerSubmit, findsNothing);
  });

  testWidgets('送出中鎖定離開與重複提交，失敗保留搜尋與選取供重試', (tester) async {
    final repo = _MockTripRepository();
    final poiRepo = _MockPoiRepository();
    final firstAttempt = Completer<int?>();
    var attempts = 0;
    when(
      () => repo.addEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poi: any(named: 'poi'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) {
      attempts++;
      return attempts == 1 ? firstAttempt.future : Future.value();
    });
    stubSearch(
      poiRepo,
      () async => const [PoiSearchResult(placeId: 'p9', name: '通堂拉麵')],
    );
    await _pump(tester, repo, poiRepo: poiRepo);
    await openPicker(tester, 'add-alternate');
    await search(tester, '拉麵');
    await tester.tap(find.text('通堂拉麵'));
    await tester.pumpAndSettle();
    await tester.tap(_pickerSubmit);
    await tester.pump();

    expect(tester.widget<TpToolbarConfirmButton>(_pickerSubmit).busy, isTrue);
    expect(
      tester.widget<TpFormChoiceRow>(find.byType(TpFormChoiceRow)).onSelected,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_pickerSubmit, findsOneWidget);
    expect(attempts, 1);

    firstAttempt.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('加入備選失敗，請稍後再試。你的選擇還在。'), findsOneWidget);
    expect(find.text('拉麵'), findsOneWidget);
    expect(
      tester.widget<TpFormChoiceRow>(find.byType(TpFormChoiceRow)).selected,
      isTrue,
    );

    await submit(tester);
    expect(attempts, 2);
    expect(_pickerSubmit, findsNothing);
  });

  testWidgets('加入備選可從收藏選', (tester) async {
    final repo = _MockTripRepository();
    final favoritesRepo = _MockFavoritesRepository();
    when(
      () => repo.addEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        poiId: any(named: 'poiId'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    when(
      favoritesRepo.fetchFavorites,
    ).thenAnswer((_) async => const [_favorite]);
    await _pump(tester, repo, favoritesRepo: favoritesRepo);
    await openPicker(tester, 'add-alternate');
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('波上宮'));
    await tester.pumpAndSettle();
    await submit(tester);

    verify(
      () => repo.addEntryAlternate(
        tripId: 't1',
        entryId: 11,
        poiId: 701,
        entryPoisVersion: '4',
      ),
    ).called(1);
  });

  testWidgets('自訂：這一天的地點讀取失敗時說明，重試後地圖移到那一天', (tester) async {
    final repo = _MockTripRepository();
    var reads = 0;
    when(() => repo.watchDays('t1')).thenAnswer(
      (_) => reads++ == 0
          ? Stream.error(Exception('days unavailable'))
          : Stream.value(_sameDayWithOkinawaSibling),
    );
    await _pump(tester, repo, poiRepo: _MockPoiRepository(), readDays: true);
    await tester.ensureVisible(find.byKey(const ValueKey('add-alternate')));
    await tester.tap(find.byKey(const ValueKey('add-alternate')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自訂'));
    await tester.pumpAndSettle();
    expect(find.text('這一天的地點讀取失敗，請自行移動地圖。'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('place-list-retry')));
    await tester.pumpAndSettle();
    expect(find.text('這一天的地點讀取失敗，請自行移動地圖。'), findsNothing);
    expect(reads, 2);
  });

  testWidgets('自訂在地圖上選位置，不填經緯度，也不問時間與備註', (tester) async {
    final repo = _MockTripRepository();
    final map = PickerMap();
    when(
      () => repo.addEntryAlternate(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
        customPoi: any(named: 'customPoi'),
        entryPoisVersion: any(named: 'entryPoisVersion'),
      ),
    ).thenAnswer((_) async {});
    await _pump(tester, repo, map: map, tripDays: _sameDayWithOkinawaSibling);
    await openPicker(tester, 'add-alternate');
    await tester.tap(find.text('自訂'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNWidgets(2), reason: '只有名稱與地址');
    expect(find.textContaining('時間（選填）'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('custom-stop-name')),
      '秘密觀景台',
    );
    await tester.pump();
    expect(find.text('自訂地點還沒填完：缺位置。'), findsOneWidget);
    expect(_canSubmit(tester), isFalse);

    await map.drag(tester, 26.2, 127.6);
    expect(_canSubmit(tester), isTrue);
    await submit(tester);

    final customPoi =
        verify(
              () => repo.addEntryAlternate(
                tripId: 't1',
                entryId: 11,
                customPoi: captureAny(named: 'customPoi'),
                entryPoisVersion: '4',
              ),
            ).captured.single
            as CustomEntryPoi;
    expect(customPoi.name, '秘密觀景台');
    expect(customPoi.lat, 26.2);
    expect(customPoi.lng, 127.6);
    expect(customPoi.poiType, 'attraction');
  });

  testWidgets('選了地點還沒按 ✓ 就離開會先確認捨棄，沒選直接關閉', (tester) async {
    final poiRepo = _MockPoiRepository();
    stubSearch(
      poiRepo,
      () async => const [PoiSearchResult(placeId: 'p9', name: '通堂拉麵')],
    );
    await _pump(tester, _MockTripRepository(), poiRepo: poiRepo);
    await openPicker(tester, 'change-master');
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(_pickerSubmit, findsNothing);

    await openPicker(tester, 'change-master');
    await search(tester, '拉麵');
    await tester.tap(find.text('通堂拉麵'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(_pickerSubmit, findsOneWidget);
    await tester.tap(find.text('捨棄變更'));
    await tester.pumpAndSettle();
    expect(_pickerSubmit, findsNothing);
  });

  group('換景點', () {
    late _MockTripRepository repo;
    late _MockPoiRepository poiRepo;
    const timed = TimelineEntry(
      id: 11,
      sortOrder: 0,
      startTime: '11:30',
      endTime: '13:00',
      title: '首里城',
      version: 2,
      entryPoisVersion: '4',
      master: EntryPoiInfo(poiId: 501, name: '首里城公園'),
    );
    const days = [
      TripDay(id: 1, dayNum: 1, version: 1, timeline: [timed]),
    ];

    setUp(() {
      repo = _MockTripRepository();
      poiRepo = _MockPoiRepository();
      stubSearch(
        poiRepo,
        () async => const [PoiSearchResult(placeId: 'p8', name: '波上宮')],
      );
      when(
        () => repo.recomputeTravel(tripId: 't1', day: '1'),
      ).thenAnswer((_) async => const RecomputeTravelStats());
    });

    Future<void> choose(WidgetTester tester) async {
      await openPicker(tester, 'change-master');
      await search(tester, '波上');
      await tester.tap(find.text('波上宮'));
      await tester.pumpAndSettle();
    }

    testWidgets('列出目前的地點與時間，按 ✓ 才換並重算當天', (tester) async {
      when(
        () => repo.changeEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poi: any(named: 'poi'),
          entryPoisVersion: any(named: 'entryPoisVersion'),
        ),
      ).thenAnswer((_) async => 701);
      await _pump(tester, repo, poiRepo: poiRepo, entry: timed, tripDays: days);
      await choose(tester);
      expect(find.text('11:30–13:00 · 時間不變'), findsOneWidget);
      verifyZeroInteractions(repo);

      await submit(tester);
      verify(
        () => repo.changeEntryPoi(
          tripId: 't1',
          entryId: 11,
          poi: any(named: 'poi'),
          entryPoisVersion: '4',
        ),
      ).called(1);
      verify(() => repo.recomputeTravel(tripId: 't1', day: '1')).called(1);
      expect(find.text('已換景點'), findsOneWidget);
      expect(_pickerSubmit, findsNothing);
    });

    testWidgets('版本衝突時重新載入並保留選擇，再按一次用新版本送出', (tester) async {
      final versions = <String?>[];
      when(
        () => repo.changeEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poi: any(named: 'poi'),
          entryPoisVersion: any(named: 'entryPoisVersion'),
        ),
      ).thenAnswer((invocation) async {
        versions.add(invocation.namedArguments[#entryPoisVersion] as String?);
        if (versions.length == 1) {
          throw const ApiError(
            status: 409,
            code: 'STALE_ENTRY',
            message: 'stale',
          );
        }
        return 701;
      });
      await _pump(
        tester,
        repo,
        poiRepo: poiRepo,
        tripDays: days,
        watchEntry: () => Stream.value(
          TimelineEntry(
            id: 11,
            sortOrder: 0,
            title: '首里城',
            version: 2,
            entryPoisVersion: versions.isEmpty ? '4' : '5',
            master: _entry.master,
          ),
        ),
      );
      await choose(tester);
      await submit(tester);
      expect(find.textContaining('剛被更新，已重新載入'), findsOneWidget);
      expect(find.text('波上宮'), findsOneWidget);

      await submit(tester);
      expect(versions, ['4', '5']);
      expect(_pickerSubmit, findsNothing);
    });

    testWidgets('已經有的地點請使用者選別的', (tester) async {
      when(
        () => repo.changeEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poi: any(named: 'poi'),
          entryPoisVersion: any(named: 'entryPoisVersion'),
        ),
      ).thenThrow(
        const ApiError(status: 409, code: 'DUPLICATE_POI', message: 'dup'),
      );
      await _pump(tester, repo, poiRepo: poiRepo, tripDays: days);
      await choose(tester);
      await submit(tester);
      expect(find.text('這個地點已經在這個停留點裡了，請選別的地點。'), findsOneWidget);
    });
  });

  group('POI 備註網址與選取（#683）', () {
    const url = 'https://shuri.example/info';
    const linkEntry = TimelineEntry(
      id: 11,
      sortOrder: 0,
      title: '首里城',
      version: 2,
      entryPoisVersion: '4',
      master: EntryPoiInfo(poiId: 501, name: '首里城公園'),
      alternates: [
        EntryPoiInfo(
          poiId: 502,
          name: '玉陵',
          type: 'attraction',
          sortOrder: 2,
          note: '門票見 $url ，週三休',
        ),
      ],
    );

    FinderBase<SemanticsNode> linkNode() => find.semantics.byPredicate(
      (node) =>
          node.label == url &&
          node.flagsCollection.isLink &&
          node.getSemanticsData().hasAction(SemanticsAction.tap),
    );

    testWidgets('備選卡備註網址可由讀屏辨識並以外部瀏覽器開啟', (tester) async {
      final semantics = tester.ensureSemantics();
      final calls = mockUrlLauncher(tester);
      await _pump(tester, _MockTripRepository(), entry: linkEntry);

      expect(linkNode(), findsOne);
      tester.semantics.tap(linkNode());
      await tester.pumpAndSettle();

      expect(calls.single['url'], url);
      expect(calls.single['useSafariVC'], isFalse);
      semantics.dispose();
    });

    testWidgets('長按備註可全選複製，不會揭露左滑刪除', (tester) async {
      final copied = mockClipboard(tester);
      await _pump(tester, _MockTripRepository(), entry: linkEntry);

      await selectAllAndCopy(tester, find.textContaining('週三休'));

      expect(copied(), '門票見 $url ，週三休');
      expect(
        find.byKey(
          const ValueKey<Object>((
            'swipe-delete-action',
            ValueKey('alt-swipe-502'),
          )),
        ),
        findsNothing,
      );
    });
  });
}
