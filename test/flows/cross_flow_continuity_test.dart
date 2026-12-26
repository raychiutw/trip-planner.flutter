/// #387：跨畫面流程的狀態連續性驗證（iPad resize、地圖往返、離線衝突）。
///
/// 全部走正式 `TriplineApp` 與正式 router／provider 鏈，只替換網路與平台邊界
/// （`AppFlowFixture`）。這些是 host runner 上的 widget test，不是真機也不是原生地圖。
library;

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/cache/cache_keys.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/router.dart';
import 'package:tripline/features/favorites/add_to_trip/add_to_trip_screen.dart';
import 'package:tripline/features/favorites/explore/explore_screen.dart';
import 'package:tripline/features/favorites/favorites_screen.dart';
import 'package:tripline/features/shell/apple_root_tab_bar.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/ui/tp_segmented_control.dart';

import '../support/app_flow_fixture.dart';

const _compact = Size(390, 844);
const _regular = Size(1024, 768);
const _padPortrait = Size(834, 1194);
const _padLandscape = Size(1194, 834);

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

AppFlowFixture _signedInFixture() {
  final fixture = AppFlowFixture.loggedOut();
  fixture.session.signedIn = true;
  addTearDown(fixture.dispose);
  return fixture;
}

void _expectDaySelected(int dayNum, {required int of}) {
  final day = find.semantics.byLabel('第 $dayNum 天，共 $of 天');
  expect(day, findsOne, reason: 'Day $dayNum 的 pill 要存在且唯一');
  expect(
    day.evaluate().single.getSemanticsData().flagsCollection.isSelected,
    Tristate.isTrue,
    reason: 'Day $dayNum 要是選取態',
  );
}

Future<void> _openOkinawaDay2(WidgetTester tester) async {
  await tester.tap(find.text('沖繩家族之旅').first);
  await tester.pumpAndSettle();
  expect(find.text('那霸機場'), findsOneWidget);
  await tester.ensureVisible(find.byKey(const ValueKey('day-pill-2')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('day-pill-2')));
  await tester.pumpAndSettle();
  expect(find.text('首里城'), findsOneWidget);
  _expectDaySelected(2, of: 2);
}

Future<void> _pumpApp(WidgetTester tester, AppFlowFixture fixture) async {
  await tester.pumpWidget(fixture.app);
  await tester.pumpAndSettle();
  expect(find.byType(TripsListScreen), findsOneWidget);
}

GoRouter _routerOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Scaffold).first),
).read(appRouterProvider);

void _expectSidebarSelected(WidgetTester tester, String tripId) {
  expect(
    tester
        .getSemantics(find.byKey(ValueKey('trip-sidebar-item-$tripId')))
        .getSemanticsData()
        .flagsCollection
        .isSelected,
    Tristate.isTrue,
    reason: 'regular 側欄要標出目前行程 $tripId',
  );
}

void _stubExplore(AppFlowFixture fixture) {
  when(
    fixture.favorites.fetchFavorites,
  ).thenAnswer((_) async => releaseSmokeFavorites);
  when(
    () => fixture.apiClient.get(
      '/poi-search',
      query: any(named: 'query'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer((_) async => <String, dynamic>{'results': const <dynamic>[]});
}

Future<void> _openEntryEdit(WidgetTester tester, int entryId) async {
  final more = find.byKey(ValueKey('entry-more-$entryId'));
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('entry-edit-$entryId')));
  await tester.pumpAndSettle();
}

final _pane = find.byKey(const ValueKey('app-right-pane'));
final _discardPrompt = find.text('捨棄未儲存的變更？');
final _paneCancel = find.descendant(of: _pane, matching: find.byTooltip('取消'));
final _discardMenu = find.text('捨棄變更');
final _draftField = find.byKey(const ValueKey('entry-edit-desc'));

Future<void> _typeDraft(WidgetTester tester, String text) async {
  await tester.enterText(_draftField, text);
  await tester.pump();
}

Future<void> _keepEditing(WidgetTester tester) async {
  expect(_discardPrompt, findsOneWidget);
  await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
  await tester.pumpAndSettle();
}

Future<void> _discard(WidgetTester tester) async {
  expect(_discardPrompt, findsOneWidget);
  await tester.tap(find.widgetWithText(CupertinoDialogAction, '捨棄'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('流程5-a iPad resize：Trip／Day 選擇與導覽堆疊不重置', (tester) async {
    _setView(tester, _compact);
    final semantics = tester.ensureSemantics();
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    final router = _routerOf(tester);
    final location = router.state.uri.toString();
    expect(location, contains('okinawa'));

    tester.view.physicalSize = _regular;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-sidebar')),
      findsOneWidget,
      reason: '1024 以上固定顯示側欄',
    );
    expect(router.state.uri.toString(), location);
    expect(find.text('首里城'), findsOneWidget);
    _expectDaySelected(2, of: 2);
    _expectSidebarSelected(tester, 'okinawa');

    tester.view.physicalSize = _compact;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-sidebar')), findsNothing);
    expect(router.state.uri.toString(), location);
    expect(find.text('首里城'), findsOneWidget);
    _expectDaySelected(2, of: 2);

    // 導覽堆疊沒被重置：返回仍回到行程列表。
    await tester.tap(find.byKey(const ValueKey('trip-timeline-back')));
    await tester.pumpAndSettle();
    expect(find.byType(TripsListScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('流程5-b iPad resize：停留點編輯 sheet 的未送出草稿不重置', (tester) async {
    _setView(tester, _compact);
    final fixture = _signedInFixture();
    final entryChanges = StreamController<TimelineEntry>.broadcast();
    addTearDown(entryChanges.close);
    when(
      () => fixture.trips.watchEntry(tripId: 'okinawa', entryId: 21),
    ).thenAnswer((_) => entryChanges.stream);
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);

    await tester.tap(find.byKey(const ValueKey('entry-more-21')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('entry-edit-21')));
    await tester.pumpAndSettle();
    entryChanges.add(releaseSmokeDays[1].timeline.single);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('entry-edit-desc')),
      '跨尺寸草稿',
    );
    await tester.pump();
    final router = _routerOf(tester);
    final location = router.state.uri.toString();

    for (final size in [_regular, _compact, _regular, _compact]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), location, reason: '$size');
      expect(
        find.widgetWithText(TextField, '跨尺寸草稿'),
        findsOneWidget,
        reason: '$size 草稿要保留',
      );
    }
  });

  for (final size in [_padLandscape, _padPortrait]) {
    testWidgets('iPad 編輯停留點開在右欄，時間軸仍看得到也操作得到 $size', (tester) async {
      _setView(tester, size);
      final semantics = tester.ensureSemantics();
      final fixture = _signedInFixture();
      await _pumpApp(tester, fixture);
      await _openOkinawaDay2(tester);
      await _openEntryEdit(tester, 21);
      _expectDaySelected(2, of: 2);

      final pane = tester.getRect(_pane);
      final day = tester.getRect(find.byKey(const ValueKey('entry-21')));
      expect(pane.right, size.width);
      expect(day.right, lessThanOrEqualTo(pane.left));
      expect(day.width, greaterThan(300));

      await tester.tap(find.byKey(const ValueKey('day-pill-1')));
      await tester.pumpAndSettle();
      expect(_pane, findsOneWidget);
      expect(_draftField, findsOneWidget);

      await tester.tap(_paneCancel);
      await tester.pumpAndSettle();
      expect(_pane, findsNothing, reason: '沒有改動就直接關閉');
      semantics.dispose();
    });
  }

  testWidgets('右欄有草稿時，縮放、旋轉與換主分頁都保留內容', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    final longDays = [
      releaseSmokeDays.first,
      TripDay(
        id: 2,
        dayNum: 2,
        title: '首里散策',
        version: 0,
        timeline: [
          releaseSmokeDays[1].timeline.single,
          for (var i = 1; i < 25; i++)
            TimelineEntry(
              id: 200 + i,
              sortOrder: i,
              version: 0,
              title: '景點 $i',
              master: EntryPoiInfo(poiId: 2000 + i, name: '景點 $i'),
            ),
        ],
      ),
    ];
    when(
      () => fixture.trips.watchDays('okinawa'),
    ).thenAnswer((_) => Stream.value(longDays));
    when(
      () => fixture.trips.fetchDays('okinawa'),
    ).thenAnswer((_) async => longDays);
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '右欄草稿');

    double scrollOffset() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('trip-timeline-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    final offset = scrollOffset();
    expect(offset, greaterThan(0));
    for (final size in [_padPortrait, _compact, _padPortrait, _padLandscape]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(TextField, '右欄草稿'),
        findsOneWidget,
        reason: '$size',
      );
      expect(tester.takeException(), isNull, reason: '$size');
    }
    expect(scrollOffset(), closeTo(offset, 0.1));

    await tester.tap(find.byKey(const ValueKey('sidebar-tab-Bot')));
    await tester.pumpAndSettle();
    expect(_discardPrompt, findsNothing);
    expect(_draftField, findsNothing);
    await tester.tap(find.byKey(const ValueKey('sidebar-tab-行程')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '右欄草稿'), findsOneWidget);
  });

  testWidgets('縮成手機寬度時右欄蓋滿畫面，關閉後回到時間軸', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    tester.view.physicalSize = _compact;
    await tester.pumpAndSettle();
    expect(tester.getSize(_pane).width, _compact.width);

    await tester.tap(_paneCancel);
    await tester.pumpAndSettle();
    expect(_pane, findsNothing);
    expect(find.text('首里城'), findsOneWidget);
  });

  testWidgets('右欄有草稿時，換停留點、換行程、回清單與 Esc 都先確認', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '不能不見');
    final router = _routerOf(tester);
    final location = router.state.uri.toString();

    Future<void> tapKey(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    final leaving = <String, Future<void> Function()>{
      '換停留點': () => _openEntryEdit(tester, 11),
      '換行程': () => tapKey('trip-sidebar-item-tokyo'),
      '再按目前分頁': () => tapKey('sidebar-tab-行程'),
    };
    for (final MapEntry(key: name, value: leave) in leaving.entries) {
      await leave();
      expect(_discardPrompt, findsOneWidget, reason: name);
      await _keepEditing(tester);
      expect(
        find.widgetWithText(TextField, '不能不見'),
        findsOneWidget,
        reason: name,
      );
      expect(router.state.uri.toString(), location, reason: name);
    }

    final closing = <String, Future<void> Function()>{
      '關閉': () async {
        await tester.tap(_paneCancel);
        await tester.pumpAndSettle();
      },
      'Esc': () async {
        await tester.tap(_draftField);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      },
      '系統返回': () async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      },
    };
    for (final MapEntry(key: name, value: close) in closing.entries) {
      await close();
      expect(_discardMenu, findsOneWidget, reason: name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_discardMenu, findsNothing, reason: name);
      expect(
        find.widgetWithText(TextField, '不能不見'),
        findsOneWidget,
        reason: name,
      );
      expect(router.state.uri.toString(), location, reason: name);
    }

    await tapKey('trip-sidebar-item-tokyo');
    await _discard(tester);
    expect(_pane, findsNothing);
    expect(router.state.uri.path, '/trips/tokyo');
  });

  testWidgets('右欄有草稿時在地圖換了行程，回來先確認，留下就停在原行程', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '跨分頁草稿');

    await tester.tap(find.byKey(const ValueKey('sidebar-tab-地圖')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-title-button')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-picker-item-tokyo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sidebar-tab-行程')));
    await tester.pumpAndSettle();
    await _keepEditing(tester);
    expect(find.widgetWithText(TextField, '跨分頁草稿'), findsOneWidget);
    expect(_routerOf(tester).state.uri.path, '/trips/okinawa');
    expect(_discardPrompt, findsNothing);
  });

  testWidgets('管理地點與換景點在右欄內推入，返回後草稿還在', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    when(
      () => fixture.trips.watchEntry(tripId: 'okinawa', entryId: 21),
    ).thenAnswer((_) => Stream.value(releaseSmokeDays[1].timeline.single));
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '底層草稿');

    final manage = find.byKey(const ValueKey('entry-edit-manage-pois'));
    await tester.ensureVisible(manage);
    await tester.pumpAndSettle();
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _pane, matching: find.text('管理地點')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('entry-21')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-alternate')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _pane, matching: find.text('加入備選')),
      findsOneWidget,
    );

    expect(find.byKey(const ValueKey('app-large-sheet-close')), findsNothing);
    await _openEntryEdit(tester, 11);
    await _keepEditing(tester);

    for (final (title, tooltip) in [('加入備選', '取消'), ('管理地點', '返回')]) {
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }
    expect(find.widgetWithText(TextField, '底層草稿'), findsOneWidget);
  });

  for (final size in [_compact, _padLandscape]) {
    testWidgets('選單的「換景點」直接開換景點，關閉就回時間軸 $size', (tester) async {
      _setView(tester, size);
      final fixture = _signedInFixture();
      when(
        () => fixture.trips.watchEntry(tripId: 'okinawa', entryId: 21),
      ).thenAnswer((_) => Stream.value(releaseSmokeDays[1].timeline.single));
      await _pumpApp(tester, fixture);
      await _openOkinawaDay2(tester);
      await tester.tap(find.byKey(const ValueKey('entry-more-21')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('entry-change-poi-21')));
      await tester.pumpAndSettle();
      expect(find.text('目前'), findsOneWidget);
      expect(_pane, size == _compact ? findsNothing : findsOneWidget);

      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('目前'), findsNothing);
      expect(find.byKey(const ValueKey('entry-21')), findsOneWidget);
    });
  }

  testWidgets('移動、複製、分享連結與異動紀錄在 iPad 都開在右欄', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    when(
      () => fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => const []);
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);

    Future<void> choose(String menu, String item) async {
      await tester.ensureVisible(find.byKey(ValueKey(menu)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(menu)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
    }

    for (final (menu, item, title) in [
      ('entry-more-21', 'entry-move-21', '移動停留點'),
      ('entry-more-21', 'entry-copy-21', '複製停留點'),
      ('trip-actions-menu', 'trip-action-share', '分享連結'),
      ('trip-actions-menu', 'trip-action-audit', '異動紀錄'),
    ]) {
      await choose(menu, item);
      expect(
        find.descendant(of: _pane, matching: find.text(title)),
        findsOneWidget,
        reason: title,
      );
      expect(find.byKey(const ValueKey('entry-21')), findsOneWidget);
      expect(
        find.descendant(
          of: _pane,
          matching: find.byKey(const ValueKey('tp-app-bar-back')),
        ),
        findsNothing,
        reason: '$title 是第一層，不該有返回',
      );
    }
    await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
    await tester.pumpAndSettle();
    expect(_pane, findsNothing);
  });

  for (final size in [_padLandscape, _padPortrait]) {
    testWidgets('停留點與分享的直接連結開在右欄，底下是同一個行程 $size', (tester) async {
      _setView(tester, size);
      final fixture = _signedInFixture();
      await _pumpApp(tester, fixture);
      final router = _routerOf(tester);

      for (final (link, title) in [
        ('/trips/okinawa/entries/21/edit', '編輯停留點'),
        ('/trips/okinawa/entries/21/pois', '管理地點'),
        ('/trips/okinawa/entries/21/move', '移動停留點'),
        ('/trips/okinawa/entries/21/copy', '複製停留點'),
        ('/share-trip/okinawa', '分享連結'),
        ('/trip/okinawa/stop/21/edit', '編輯停留點'),
        ('/trips/okinawa/entries/21/edit', '編輯停留點'),
      ]) {
        router.go(link);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: _pane, matching: find.text(title)),
          findsOneWidget,
          reason: link,
        );
        expect(router.state.uri.path, '/trips/okinawa', reason: link);
        expect(router.state.uri.queryParameters['pane'], isNull);
        expect(find.byKey(const ValueKey('entry-21')), findsOneWidget);
      }

      await tester.tap(_paneCancel);
      await tester.pumpAndSettle();
      expect(_pane, findsNothing);
      router.go('/trips/okinawa/entries/21/edit');
      await tester.pumpAndSettle();
      expect(_pane, findsOneWidget, reason: '關閉後同一條連結要能再開');
    });
  }

  testWidgets('直接連結在手機寬度維持整頁，無效的停留點仍是失效畫面', (tester) async {
    _setView(tester, _compact);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    final router = _routerOf(tester);
    router.go('/trips/okinawa/entries/21/move');
    await tester.pumpAndSettle();
    expect(_pane, findsNothing);
    expect(find.text('移動停留點'), findsOneWidget);
    expect(router.state.uri.path, '/trips/okinawa/entries/21/move');

    router.go('/trips');
    await tester.pumpAndSettle();
    tester.view.physicalSize = _padLandscape;
    await tester.pumpAndSettle();
    router.go('/trips/okinawa/entries/abc/edit');
    await tester.pumpAndSettle();
    expect(_pane, findsNothing);
    expect(router.state.uri.path, '/trips/okinawa/entries/abc/edit');
  });

  testWidgets('網址指定右欄但版面放不下時開整頁，不會來回轉址', (tester) async {
    _setView(tester, _padLandscape);
    await tester.binding.setSurfaceSize(_compact);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    final router = _routerOf(tester);
    router.go('/trips/okinawa/entries/21/move');
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('移動停留點'), findsOneWidget);
    expect(_pane, findsNothing);

    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/trips/okinawa');
  });

  testWidgets('從行程清單開分享連結，進到那個行程的右欄', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await tester.tap(find.byKey(const ValueKey('trip-card-more-tokyo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-menu-share-tokyo')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _pane, matching: find.text('分享連結')),
      findsOneWidget,
    );
    expect(_routerOf(tester).state.uri.path, '/trips/tokyo');
  });

  testWidgets('從行程卡選調整順序，開啟那個行程並直接進入排序', (tester) async {
    _setView(tester, _compact);
    await _pumpApp(tester, _signedInFixture());
    await tester.tap(find.byKey(const ValueKey('trip-card-more-okinawa')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-menu-reorder-okinawa')));
    await tester.pumpAndSettle();

    final done = find.byKey(const ValueKey('tp-root-header-primary-action'));
    expect(done, findsOneWidget);
    expect(find.byKey(const ValueKey('entry-drag-11')), findsOneWidget);
    expect(_routerOf(tester).state.uri.toString(), '/trips/okinawa');

    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-drag-11')), findsNothing);
    expect(find.byKey(const ValueKey('entry-more-11')), findsOneWidget);
  });

  testWidgets('右欄有草稿時，別的直接連結先確認', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '連結前的草稿');
    _routerOf(tester).go('/share-trip/okinawa');
    await tester.pumpAndSettle();
    await _keepEditing(tester);
    expect(find.widgetWithText(TextField, '連結前的草稿'), findsOneWidget);
    expect(_discardPrompt, findsNothing);
  });

  testWidgets('iPad 從側欄開探索沒有 ‹，標題與內容左緣對齊；從收藏推入才有 ‹', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    _stubExplore(fixture);
    await _pumpApp(tester, fixture);
    final back = find.byKey(const ValueKey('tp-app-bar-back'));

    await tester.tap(find.byKey(const ValueKey('sidebar-explore')));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreScreen), findsOneWidget);
    expect(back, findsNothing);
    expect(
      tester
          .getTopLeft(
            find.descendant(
              of: find.byKey(const ValueKey('tp-app-bar-title')),
              matching: find.text('探索'),
            ),
          )
          .dx,
      closeTo(
        tester
            .getTopLeft(find.byKey(const ValueKey('explore-search-field')))
            .dx,
        1,
      ),
    );

    _routerOf(tester).go('/favorites');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorites-add-action')));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreScreen), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(FavoritesScreen), findsOneWidget);
    expect(find.byType(ExploreScreen), findsNothing);
  });

  for (final size in [_compact, _padLandscape]) {
    testWidgets('從探索加入行程，完成或取消後都回到探索 $size', (tester) async {
      _setView(tester, size);
      final fixture = _signedInFixture();
      _stubExplore(fixture);
      when(
        () => fixture.apiClient.get(
          '/poi-search',
          query: any(named: 'query'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => <String, dynamic>{
          'results': [
            {
              'place_id': 'p1',
              'name': '首里城',
              'address': '沖繩縣那霸市',
              'lat': 26.21,
              'lng': 127.71,
              'category': 'tourist_attraction',
            },
          ],
        },
      );
      when(
        () => fixture.apiClient.get(
          '/places/resolve',
          query: any(named: 'query'),
        ),
      ).thenThrow(Exception('offline'));
      when(
        () => fixture.trips.addEntryToDay(
          tripId: any(named: 'tripId'),
          dayNum: any(named: 'dayNum'),
          title: any(named: 'title'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          source: any(named: 'source'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => fixture.trips.recomputeTravel(
          tripId: any(named: 'tripId'),
          day: any(named: 'day'),
        ),
      ).thenThrow(Exception('offline'));
      await _pumpApp(tester, fixture);
      _routerOf(tester).go('/favorites/explore');
      await tester.pumpAndSettle();

      Future<void> open() async {
        await tester.tap(find.byTooltip('加入行程'));
        await tester.pumpAndSettle();
        expect(find.byType(AddToTripScreen), findsOneWidget);
      }

      await open();
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(AddToTripScreen), findsNothing);
      expect(find.byType(ExploreScreen), findsOneWidget);

      await open();
      await tester.tap(find.byTooltip('加入'));
      await tester.pumpAndSettle();
      expect(find.byType(AddToTripScreen), findsNothing);
      expect(find.byType(ExploreScreen), findsOneWidget);
      expect(find.text('首里城'), findsOneWidget);
    });
  }

  testWidgets('手機多選收藏時分頁列讓位給移除列，完成後回來', (tester) async {
    _setView(tester, _compact);
    final fixture = _signedInFixture();
    _stubExplore(fixture);
    await _pumpApp(tester, fixture);
    _routerOf(tester).go('/favorites');
    await tester.pumpAndSettle();
    fixture.favoritesStream.add(releaseSmokeFavorites);
    await tester.pumpAndSettle();
    expect(find.byType(AppleRootTabBar), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('favorites-sort-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorites-select-action')));
    await tester.pumpAndSettle();
    expect(find.byType(AppleRootTabBar), findsNothing);
    await tester.tap(find.byKey(const ValueKey('favorites-select-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('favorites-delete-selected')).hitTestable(),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('favorites-select-done')));
    await tester.pumpAndSettle();
    expect(find.byType(AppleRootTabBar), findsOneWidget);
  });

  testWidgets('側欄的探索與收藏各自標示選中，互相切換都到得了', (tester) async {
    _setView(tester, _padLandscape);
    final semantics = tester.ensureSemantics();
    final fixture = _signedInFixture();
    _stubExplore(fixture);
    await _pumpApp(tester, fixture);
    final router = _routerOf(tester);
    void expectSelected(String key, {required bool selected}) => expect(
      tester
          .getSemantics(find.byKey(ValueKey(key)))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      selected ? Tristate.isTrue : Tristate.isFalse,
      reason: key,
    );
    double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    expect(top('sidebar-explore'), greaterThan(top('sidebar-tab-收藏')));
    expect(top('sidebar-explore'), lessThan(top('sidebar-tab-Bot')));

    Future<void> choose(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    await choose('sidebar-explore');
    expect(router.state.uri.path, '/favorites/explore');
    expectSelected('sidebar-explore', selected: true);
    expectSelected('sidebar-tab-收藏', selected: false);

    await choose('sidebar-tab-行程');
    expectSelected('sidebar-explore', selected: false);
    await choose('sidebar-tab-收藏');
    expect(router.state.uri.path, '/favorites');
    expectSelected('sidebar-tab-收藏', selected: true);
    expectSelected('sidebar-explore', selected: false);

    tester.view.physicalSize = _compact;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sidebar-explore')), findsNothing);
    expect(find.byKey(const ValueKey('root-tab-探索')), findsNothing);
    semantics.dispose();
  });

  testWidgets('收起側欄時，子頁不用先返回就能叫出側欄', (tester) async {
    _setView(tester, _padPortrait);
    final fixture = _signedInFixture();
    _stubExplore(fixture);
    when(
      () => fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => const []);
    await _pumpApp(tester, fixture);
    final router = _routerOf(tester);
    final open = find.byKey(const ValueKey('app-sidebar-open'));
    for (final path in [
      '/trips/okinawa/notes',
      '/trips/okinawa/print',
      '/trips/okinawa/audit',
      '/favorites/explore',
      '/expense/okinawa/members',
    ]) {
      router.go(
        path,
        extra: path == '/favorites/explore' ? exploreFromFavorites : null,
      );
      await tester.pumpAndSettle();
      final back = find.byKey(const ValueKey('tp-app-bar-back'));
      expect(back, findsOneWidget, reason: path);
      expect(
        tester.getRect(open).right,
        lessThanOrEqualTo(tester.getRect(back).left),
        reason: path,
      );
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('app-sidebar-drawer')),
        findsOneWidget,
        reason: path,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, path);
    }

    tester.view.physicalSize = _compact;
    await tester.pumpAndSettle();
    expect(open, findsNothing);
    tester.view.physicalSize = _padLandscape;
    await tester.pumpAndSettle();
    expect(open, findsNothing);
    expect(find.byKey(const ValueKey('app-sidebar')), findsOneWidget);
  });

  group('分帳的明細與結算', () {
    setUpAll(
      () => registerFallbackValue(
        const LedgerOp.delete(LedgerCollection.expenses, 'x', 0),
      ),
    );

    void stubExpense(AppFlowFixture fixture) {
      when(() => fixture.expense.watchLedger('okinawa')).thenAnswer(
        (_) => Stream.value(
          fixtureLedger(
            'okinawa',
            expenses: const [
              {
                'id': 'e-1',
                'currency': 'JPY',
                'amount': 4800,
                'payerId': 'm-mei',
                'splitMethod': 'equal',
                'splits': [
                  {'memberId': 'm-ray'},
                  {'memberId': 'm-mei'},
                ],
                'title': '一蘭拉麵',
                'date': '2027-03-12',
                'version': 1,
              },
            ],
          ),
        ),
      );
    }

    final row = find.byKey(const ValueKey('expense-row-e-1'));
    final detail = find.byKey(const ValueKey('expense-detail-content'));
    final settlement = find.byKey(const ValueKey('settle-hero'));
    Finder inPane(Finder finder) =>
        find.descendant(of: _pane, matching: finder);

    testWidgets('iPad 開在右欄，帳本仍看得到，網址不變', (tester) async {
      _setView(tester, _padLandscape);
      final fixture = _signedInFixture();
      stubExpense(fixture);
      await _pumpApp(tester, fixture);
      final router = _routerOf(tester);
      router.go('/expense?tripId=okinawa');
      await tester.pumpAndSettle();

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(inPane(detail), findsOneWidget);
      expect(row, findsOneWidget);
      expect(router.state.uri.path, '/expense');

      await tester.tap(find.byKey(const ValueKey('expense-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-menu-settle')));
      await tester.pumpAndSettle();
      expect(inPane(settlement), findsOneWidget);
      expect(detail, findsNothing);

      await tester.tap(
        inPane(find.byKey(const ValueKey('app-large-sheet-close'))),
      );
      await tester.pumpAndSettle();
      expect(_pane, findsNothing);
      expect(row, findsOneWidget);
    });

    testWidgets('在右欄刪除支出後關閉右欄，留在帳本', (tester) async {
      _setView(tester, _padLandscape);
      final fixture = _signedInFixture();
      stubExpense(fixture);
      when(() => fixture.expense.submit(any(), any())).thenAnswer((_) async {});
      await _pumpApp(tester, fixture);
      final router = _routerOf(tester);
      router.go('/expense?tripId=okinawa');
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      final delete = find.byKey(const ValueKey('expense-detail-delete'));
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除支出').last);
      await tester.pumpAndSettle();
      expect(_pane, findsNothing);
      expect(router.state.uri.path, '/expense');
    });

    testWidgets('直接連結在 iPad 開在右欄，關閉後可以再開；手機維持整頁', (tester) async {
      _setView(tester, _padPortrait);
      final fixture = _signedInFixture();
      stubExpense(fixture);
      await _pumpApp(tester, fixture);
      final router = _routerOf(tester);
      for (final (link, content) in [
        ('/expense/okinawa/settlement', settlement),
        ('/expense/okinawa/expenses/e-1', detail),
        ('/expense/okinawa/settlement', settlement),
      ]) {
        router.go(link);
        await tester.pumpAndSettle();
        expect(inPane(content), findsOneWidget, reason: link);
        expect(router.state.uri.toString(), '/expense?tripId=okinawa');
      }
      await tester.tap(
        inPane(find.byKey(const ValueKey('app-large-sheet-close'))),
      );
      await tester.pumpAndSettle();
      router.go('/expense/okinawa/settlement');
      await tester.pumpAndSettle();
      expect(inPane(settlement), findsOneWidget);

      await tester.tap(
        inPane(find.byKey(const ValueKey('app-large-sheet-close'))),
      );
      tester.view.physicalSize = _compact;
      await tester.pumpAndSettle();
      router.go('/expense/okinawa/settlement');
      await tester.pumpAndSettle();
      expect(_pane, findsNothing);
      expect(settlement, findsOneWidget);
      expect(router.state.uri.path, '/expense/okinawa/settlement');
    });

    testWidgets('行程右欄有草稿時去分帳開明細，草稿還在行程的右欄', (tester) async {
      _setView(tester, _padLandscape);
      final fixture = _signedInFixture();
      stubExpense(fixture);
      await _pumpApp(tester, fixture);
      await _openOkinawaDay2(tester);
      await _openEntryEdit(tester, 21);
      await _typeDraft(tester, '右欄草稿');

      await tester.tap(find.byKey(const ValueKey('sidebar-tab-分帳')));
      await tester.pumpAndSettle();
      expect(_pane, findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(inPane(detail), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('sidebar-tab-行程')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '右欄草稿'), findsOneWidget);
    });
  });

  testWidgets('地圖停留點在 iPad 是約 300 寬、可左右滑的卡片，手機維持整列', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    final days = [
      TripDay(
        id: 1,
        dayNum: 1,
        version: 0,
        timeline: [
          for (var i = 0; i < 6; i++)
            TimelineEntry(
              id: 300 + i,
              sortOrder: i,
              version: 0,
              title: '景點 $i',
              master: EntryPoiInfo(
                poiId: 3000 + i,
                name: '景點 $i',
                lat: 26.2 + i / 100,
                lng: 127.6,
              ),
            ),
        ],
      ),
    ];
    when(
      () => fixture.trips.watchDays('okinawa'),
    ).thenAnswer((_) => Stream.value(days));
    when(
      () => fixture.trips.fetchDays('okinawa'),
    ).thenAnswer((_) async => days);
    await _pumpApp(tester, fixture);
    _routerOf(tester).go('/map?tripId=okinawa&day=1');
    await tester.pumpAndSettle();

    final first = find.byKey(const ValueKey('entry-card-300'));
    final second = find.byKey(const ValueKey('entry-card-301'));
    expect(tester.getSize(first).width, inInclusiveRange(270, 300));
    expect(
      tester.getTopLeft(second).dx - tester.getTopLeft(first).dx,
      closeTo(310, 1),
    );
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-entry-card-301')), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('trip-map-stop-cards')),
      const Offset(-1500, 0),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('entry-card-305'))).right,
      lessThanOrEqualTo(_padLandscape.width),
    );

    tester.view.physicalSize = _compact;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-map-stop-cards')), findsNothing);
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(1, 0.01),
      reason: '縮放後停在選中的停留點',
    );
    expect(find.byKey(const ValueKey('active-entry-card-301')), findsOneWidget);
  });

  testWidgets('右欄的停留點改到一半，換成異動紀錄前先確認', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    when(
      () => fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => const []);
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    await _openEntryEdit(tester, 21);
    await _typeDraft(tester, '填到一半');

    Future<void> choose(String item) async {
      await tester.tap(find.byKey(const ValueKey('trip-actions-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
    }

    await choose('trip-action-audit');
    await _keepEditing(tester);
    expect(find.widgetWithText(TextField, '填到一半'), findsOneWidget);

    await choose('trip-action-audit');
    await _discard(tester);
    expect(find.widgetWithText(TextField, '填到一半'), findsNothing);
    expect(find.text('異動紀錄'), findsOneWidget);
  });

  testWidgets('最寬的版面沒開右欄時顯示那天的地圖，窄一級時主區滿版', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    final map = find.byKey(const ValueKey('app-right-pane-idle'));
    expect(map, findsOneWidget);
    expect(
      find.descendant(
        of: map,
        matching: find.byKey(const ValueKey('trip-map-day-selector')),
      ),
      findsNothing,
    );
    _expectDaySelected(2, of: 2);

    tester.view.physicalSize = _padPortrait;
    await tester.pumpAndSettle();
    expect(map, findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('app-main-pane'))).width,
      _padPortrait.width,
    );
  });

  for (final size in [_padPortrait, _padLandscape]) {
    testWidgets('iPad 的行程搜尋在側欄頂部，清單跟著過濾並可清除 $size', (tester) async {
      _setView(tester, size);
      final fixture = _signedInFixture();
      await _pumpApp(tester, fixture);
      final field = find.byKey(const ValueKey('trips-search-field'));
      final openSidebar = find.byKey(const ValueKey('app-sidebar-open'));
      final collapsed = openSidebar.evaluate().isNotEmpty;
      expect(
        find.widgetWithText(TpSegmentedControl<TripFilter>, '全部'),
        findsOneWidget,
      );
      if (collapsed) {
        expect(field, findsNothing);
        await tester.tap(openSidebar);
        await tester.pumpAndSettle();
      }

      expect(field, findsOneWidget);
      expect(
        tester.getRect(field).bottom,
        lessThan(
          tester.getRect(find.byKey(const ValueKey('sidebar-tab-行程'))).top,
        ),
      );

      await tester.enterText(field, '東京');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('trip-sidebar-item-okinawa')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('trip-sidebar-item-tokyo')),
        findsOneWidget,
      );
      if (collapsed) {
        await tester.tapAt(Offset(size.width - 20, size.height / 2));
        await tester.pumpAndSettle();
        expect(field, findsNothing);
      }

      expect(find.text('沖繩家族之旅'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('trips-search-condition')));
      await tester.pumpAndSettle();
      expect(find.text('沖繩家族之旅'), findsWidgets);
      expect(
        find.byKey(const ValueKey('trips-search-condition')),
        findsNothing,
      );
    });
  }

  testWidgets('側欄搜尋找不到行程時說明，✕ 恢復完整清單', (tester) async {
    _setView(tester, _padLandscape);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await tester.enterText(
      find.byKey(const ValueKey('trips-search-field')),
      '火星',
    );
    await tester.pumpAndSettle();
    final sidebar = find.byKey(const ValueKey('app-sidebar'));
    expect(
      find.descendant(of: sidebar, matching: find.text('找不到行程')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('結束搜尋'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('trip-sidebar-item-okinawa')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sidebar, matching: find.text('找不到行程')),
      findsNothing,
    );
  });

  testWidgets('手機的行程搜尋留在內容裡，縮放時保留搜尋文字', (tester) async {
    _setView(tester, _compact);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    final field = find.byKey(const ValueKey('trips-search-field'));
    await tester.enterText(field, '東京');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trips-search-condition')), findsNothing);

    tester.view.physicalSize = _padLandscape;
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('app-sidebar')),
        matching: field,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: field, matching: find.text('東京')),
      findsOneWidget,
    );
    expect(find.text('沖繩家族之旅'), findsNothing);
  });

  testWidgets('流程5-c iPad resize：停在 Bot 頁不跳回其他分頁', (tester) async {
    _setView(tester, _compact);
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('root-tab-Bot'))),
    );
    await tester.pumpAndSettle();

    for (final size in [_regular, _compact]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bot-connect-new')),
        findsOneWidget,
        reason: '$size',
      );
    }
  });

  testWidgets('流程3 地圖往返：Day 與選取狀態在行程↔地圖之間保留（假地圖畫布）', (tester) async {
    _setView(tester, _compact);
    final semantics = tester.ensureSemantics();
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('root-tab-地圖'))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fake-trip-map-canvas')), findsOneWidget);
    _expectDaySelected(2, of: 2); // 時間軸選的 Day 2 帶進地圖

    // 點地圖上的 Google POI → accessory；關閉後 Day 仍是 2。
    tester
        .widget<GestureDetector>(
          find.byKey(const ValueKey('fake-google-poi-trigger')),
        )
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('google-poi-accessory')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('google-poi-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('google-poi-accessory')), findsNothing);
    _expectDaySelected(2, of: 2);

    // 地圖改選 Day 1 → 回行程，時間軸跟著是 Day 1。
    await tester.tap(find.byKey(const ValueKey('trip-map-day-1')));
    await tester.pumpAndSettle();
    _expectDaySelected(1, of: 2);
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('root-tab-行程'))),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('trip-timeline-view-day-selector')),
      findsOneWidget,
    );
    expect(find.text('那霸機場'), findsOneWidget);
    _expectDaySelected(1, of: 2);

    // 再回地圖：仍在同一行程同一天。
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('root-tab-地圖'))),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('global-trip-map-okinawa')),
      findsOneWidget,
    );
    _expectDaySelected(1, of: 2);
    semantics.dispose();
  });

  testWidgets('流程2-離線 離線寫入重送撞 409 → 衝突橫幅與解決 sheet，保留我的版本後仍在原行程原日', (
    tester,
  ) async {
    _setView(tester, _compact);
    final semantics = tester.ensureSemantics();
    final fixture = _signedInFixture();
    final patchedVersions = <int>[];
    final cache = InMemoryCacheStore();
    final dio = Dio(BaseOptions())..options.validateStatus = (_) => true;
    final adapter = DioAdapter(dio: dio);
    // DioAdapter 的 reply 回呼在註冊時就執行，不能拿來計次；改記錄實際送出的請求。
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'PATCH') {
            patchedVersions.add(
              (options.data as Map)['expectedVersion']! as int,
            );
          }
          handler.next(options);
        },
      ),
    );
    final client = ApiClient(dio: dio, cacheStore: cache);
    fixture
      ..realCacheStore = cache
      ..realApiClient = client;
    const entryPath = '/trips/okinawa/entries/21';
    adapter
      ..onPatch(
        entryPath,
        (server) => server.reply(409, {
          'error': {'code': 'STALE_ENTRY', 'message': 'stale'},
        }),
        data: {'description': '我的離線備註', 'expectedVersion': 0},
      )
      ..onGet(
        '/trips/okinawa/days',
        (server) => server.reply(200, [
          {
            'dayNum': 2,
            'timeline': [
              {'id': 21, 'version': 1, 'description': '協作者備註'},
            ],
          },
        ]),
        queryParameters: {'all': '1'},
      )
      ..onPatch(
        entryPath,
        (server) => server.reply(200, {'ok': true}),
        data: {'description': '我的離線備註', 'expectedVersion': 1},
      );

    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);

    // 離線時排進佇列的編輯；連線後重送撞上協作者較新的版本。
    await cache.appendMutation(
      QueuedMutation(
        id: 'q1',
        method: 'PATCH',
        path: entryPath,
        body: const {
          'description': '我的離線備註',
          'start_time': null,
          'end_time': null,
          'expectedVersion': 0,
        },
        type: 'entry.update',
        cacheKey: cacheKeyFor('GET', '/trips/okinawa/days', {'all': '1'}),
        args: const {
          'entryId': 21,
          'description': '我的離線備註',
          'startTime': null,
          'endTime': null,
        },
        createdAt: 't',
        base: const {'description': null, 'startTime': null, 'endTime': null},
      ),
    );
    final flushed = await tester.runAsync(client.flushQueue);
    await tester.pumpAndSettle();
    expect(flushed!.conflicts, hasLength(1));
    expect(await cache.readQueue(), isEmpty);
    expect(
      find.byKey(const ValueKey('offline-conflict-banner')),
      findsOneWidget,
    );
    expect(find.text('1 筆同步衝突'), findsOneWidget);

    await tester.tap(find.text('檢視'));
    await tester.pumpAndSettle();
    expect(find.text('對方的：協作者備註'), findsOneWidget);
    expect(find.text('你的：我的離線備註'), findsOneWidget);
    final keepOurs = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('conflict-keep-ours-');
    });
    await tester.tap(keepOurs);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('conflict-apply')));
    // dio mock adapter 的回應走真實非同步；輪詢到衝突清掉為止（最多約 2 秒）。
    for (var i = 0; i < 20 && (await cache.readConflicts()).isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(patchedVersions, [0, 1], reason: '先以舊版本撞 409，解決時以新版本重送一次');
    expect(await cache.readConflicts(), isEmpty);
    expect(find.byKey(const ValueKey('conflict-apply')), findsNothing);
    expect(find.byKey(const ValueKey('offline-conflict-banner')), findsNothing);
    expect(find.text('首里城'), findsOneWidget);
    _expectDaySelected(2, of: 2);
    semantics.dispose();
  });

  testWidgets('流程1-尾端 進入 Account 設定子頁再返回：行程與 Day 選擇保留', (tester) async {
    _setView(tester, _compact);
    final semantics = tester.ensureSemantics();
    final fixture = _signedInFixture();
    await _pumpApp(tester, fixture);
    await _openOkinawaDay2(tester);
    final router = _routerOf(tester);
    final location = router.state.uri.toString();

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();
    final accountScroll = find.descendant(
      of: find.byKey(const ValueKey('account-sheet-content')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-appearance')),
      -200,
      scrollable: accountScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-appearance')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('appearance-page')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-sheet-content')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app-large-sheet')), findsNothing);
    expect(router.state.uri.toString(), location);
    expect(find.text('首里城'), findsOneWidget);
    _expectDaySelected(2, of: 2);
    semantics.dispose();
  });
}
