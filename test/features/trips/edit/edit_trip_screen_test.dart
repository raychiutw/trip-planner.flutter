import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/api/cache_read_policy.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/features/expense/expense_providers.dart'
    show expenseLedgerProvider;
import 'package:tripline/features/favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/features/trips/edit/edit_trip_controller.dart';
import 'package:tripline/features/trips/edit/edit_trip_screen.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/destination_input.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_more_menu.dart';
import 'package:tripline/ui/tp_picker_field.dart';
import 'package:tripline/ui/tp_form.dart';

class _MockTripRepo extends Mock implements TripRepository {}

class _MockPoiRepo extends Mock implements PoiRepository {}

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

const _currencies = [
  CurrencyOption(code: 'TWD', name: '新台幣', decimals: 0, countries: ['TW']),
  CurrencyOption(code: 'JPY', name: '日圓', decimals: 0, countries: ['JP']),
  CurrencyOption(code: 'EUR', name: '歐元', decimals: 2, countries: ['FR']),
  CurrencyOption(code: 'USD', name: '美元', decimals: 2, countries: ['US']),
];

ExpenseSettings _settings({
  List<String> travel = const ['JPY', 'EUR'],
  String? settlement,
  int version = 3,
}) => ExpenseSettings(
  tripId: 'okinawa',
  homeCurrency: 'TWD',
  travelCurrencies: travel,
  settlementCurrency: settlement,
  rates: const {},
  version: version,
);

const _trip = Trip(
  id: 'okinawa',
  name: 'Okinawa',
  title: '原標題',
  description: '原描述',
  lang: 'zh-TW',
  published: true,
  dayCount: 5,
  startDate: '2026-04-23',
  endDate: '2026-04-27',
  destinations: [TripDestination(name: '那霸', lat: 26.2, lng: 127.6)],
);

const _days = [
  TripDay(
    id: 11,
    dayNum: 1,
    date: '2026-04-23',
    dayOfWeek: '四',
    title: '抵達那霸',
    version: 1,
  ),
  TripDay(
    id: 12,
    dayNum: 2,
    date: '2026-04-24',
    dayOfWeek: '五',
    title: '北部景點',
    version: 1,
  ),
];

void main() {
  setUpAll(() {
    registerFallbackValue(<DestinationInput>[]);
    registerFallbackValue(<String, Object?>{});
  });

  late _MockTripRepo tripRepo;
  late _MockPoiRepo poiRepo;
  late _MockExpenseRepo expenseRepo;

  setUp(() {
    tripRepo = _MockTripRepo();
    poiRepo = _MockPoiRepo();
    expenseRepo = _MockExpenseRepo();
    when(
      () => expenseRepo.fetchCurrencies(),
    ).thenAnswer((_) async => _currencies);
    when(
      () => expenseRepo.fetchSettings(any()),
    ).thenAnswer((_) async => _settings());
    when(() => tripRepo.fetchTrip(any())).thenAnswer((_) async => _trip);
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => _days);
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async => _days);
    when(
      () => tripRepo.updateTrip(
        any(),
        name: any(named: 'name'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) async {});
  });

  Widget buildApp({String role = 'member', bool? ledgerCanWrite}) {
    final router = GoRouter(
      initialLocation: '/edit-trip/okinawa',
      routes: [
        GoRoute(
          path: '/edit-trip/:tripId',
          builder: (_, s) =>
              EditTripScreen(tripId: s.pathParameters['tripId']!),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(tripRepo),
        poiRepositoryProvider.overrideWithValue(poiRepo),
        expenseRepositoryProvider.overrideWithValue(expenseRepo),
        expenseLedgerProvider.overrideWith(
          (ref, tripId) => Stream.value(
            ExpenseLedger.fromJson({
              'tripId': tripId,
              'settings': {'tripId': tripId, 'homeCurrency': 'TWD'},
              'canWrite': ledgerCanWrite ?? role != 'viewer',
            }),
          ),
        ),
        myTripsProvider.overrideWith(
          (ref) => Stream.value([
            TripSummary(tripId: 'okinawa', name: 'Okinawa', role: role),
          ]),
        ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
        builder: (_, child) => AppKeyboardDismissRegion(child: child!),
      ),
    );
  }

  Future<void> openStep(WidgetTester tester, String key) async {
    final row = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Widget buildSheetApp() => ProviderScope(
    overrides: [
      tripRepositoryProvider.overrideWithValue(tripRepo),
      poiRepositoryProvider.overrideWithValue(poiRepo),
      expenseRepositoryProvider.overrideWithValue(expenseRepo),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () => showAppTaskSheet<void>(
              context,
              builder: (_) => const EditTripScreen(tripId: 'okinawa'),
            ),
            child: const Text('開啟編輯'),
          ),
        ),
      ),
    ),
  );

  testWidgets('帶入初值，標題列只有「完成」，沒有「取消」與「儲存」', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('原標題'), findsOneWidget);
    expect(find.text('那霸'), findsWidgets);
    expect(find.text('取消'), findsNothing);
    expect(find.text('儲存'), findsNothing);
    expect(find.byKey(const ValueKey('tp-app-bar-cancel')), findsNothing);
    expect(find.byKey(const ValueKey('edit-done')), findsOneWidget);
    expect(find.bySemanticsLabel('完成'), findsOneWidget);
    expect(find.text('完成'), findsNothing);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
    expect(find.textContaining('需按「儲存」'), findsNothing);
    expect(find.textContaining('取消不會還原'), findsNothing);
  });

  group('發布（#754）', () {
    const publishNote = '公開後，任何知道網址的人都能看到完整行程，包含訂位資訊、備註與緊急聯絡人。';

    Future<Finder> openDraft(WidgetTester tester) async {
      when(() => tripRepo.fetchTrip(any())).thenAnswer(
        (_) async => const Trip(id: 'okinawa', name: 'Okinawa', title: '原標題'),
      );
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('edit-published'));
      await tester.scrollUntilVisible(
        toggle,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      return toggle;
    }

    bool isOn(WidgetTester tester, Finder toggle) =>
        tester.widget<SwitchListTile>(toggle).value;

    testWidgets('草稿也有開關；開啟前說明會公開什麼，確認後才送出', (tester) async {
      final toggle = await openDraft(tester);
      expect(isOn(tester, toggle), isFalse);
      expect(find.textContaining('目前只有旅伴看得到'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text(publishNote), findsOneWidget);
      expect(isOn(tester, toggle), isFalse);
      verifyNever(() => tripRepo.updateTrip('okinawa', published: 1));

      await tester.tap(find.widgetWithText(CupertinoDialogAction, '公開'));
      await tester.pumpAndSettle();
      verify(() => tripRepo.updateTrip('okinawa', published: 1)).called(1);
      expect(isOn(tester, toggle), isTrue);
    });

    testWidgets('在確認框取消後仍是草稿，什麼都沒送出', (tester) async {
      final toggle = await openDraft(tester);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
      await tester.pumpAndSettle();

      expect(isOn(tester, toggle), isFalse);
      verifyNever(() => tripRepo.updateTrip('okinawa', published: 1));
    });

    testWidgets('關閉發布不必確認', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('edit-published'));
      await tester.scrollUntilVisible(
        toggle,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(find.text('任何知道網址的人都能看到完整行程，包含訂位資訊、備註與緊急聯絡人。'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoDialogAction), findsNothing);
      verify(() => tripRepo.updateTrip('okinawa', published: 0)).called(1);
      expect(isOn(tester, toggle), isFalse);
    });
  });

  testWidgets('載入失敗顯示可重試錯誤頁，不渲染表單與完成鈕，重試成功後出現表單', (tester) async {
    var calls = 0;
    when(() => tripRepo.fetchTrip(any())).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('boom-internal');
      return _trip;
    });
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-trip-load-error')), findsOneWidget);
    expect(find.text('無法載入行程'), findsOneWidget);
    expect(find.textContaining('boom-internal'), findsNothing);
    expect(find.byKey(const ValueKey('edit-title')), findsNothing);
    expect(find.byKey(const ValueKey('edit-done')), findsNothing);
    final live = tester.getSemantics(
      find.byKey(const ValueKey('edit-trip-load-error')),
    );
    expect(live.flagsCollection.isLiveRegion, isTrue);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-trip-load-error')), findsNothing);
    expect(find.byKey(const ValueKey('edit-title')), findsOneWidget);
    expect(find.text('原標題'), findsOneWidget);
  });

  Future<void> blur(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(buildSheetApp());
    await tester.tap(find.text('開啟編輯'));
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder f, [double d = 150]) async {
    await tester.scrollUntilVisible(
      f,
      d,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  void verifyNoUpdate() => verifyNever(
    () => tripRepo.updateTrip(
      any(),
      name: any(named: 'name'),
      title: any(named: 'title'),
      description: any(named: 'description'),
      countries: any(named: 'countries'),
      destinationCountries: any(named: 'destinationCountries'),
      published: any(named: 'published'),
      dataSource: any(named: 'dataSource'),
      lang: any(named: 'lang'),
      destinations: any(named: 'destinations'),
    ),
  );

  testWidgets('行程標題欄位在目的地上方，讀屏念得出欄位名稱', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final titleTop = tester.getTopLeft(find.text('原標題')).dy;
    final destinationTop = tester.getTopLeft(find.text('目的地')).dy;

    expect(titleTop, lessThan(destinationTop));
    expect(find.bySemanticsLabel('行程名稱'), findsOneWidget);
  });

  testWidgets('標題打字中不送出，失焦才送出 updateTrip(title)', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('edit-title')), '新標題');
    await tester.pump();
    verifyNoUpdate();

    await blur(tester);
    verify(() => tripRepo.updateTrip('okinawa', title: '新標題')).called(1);
  });

  testWidgets('描述打字中不送出，失焦才送出 updateTrip(description)', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final desc = find.byKey(const ValueKey('edit-desc'));
    await scrollTo(tester, desc, 200);

    await tester.enterText(desc, '新描述');
    await tester.pump();
    verifyNoUpdate();

    await blur(tester);
    verify(() => tripRepo.updateTrip('okinawa', description: '新描述')).called(1);
  });

  testWidgets('標題輸入後直接按「完成」會送出並關閉整個 screen sheet', (tester) async {
    await openSheet(tester);

    await tester.enterText(find.byKey(const ValueKey('edit-title')), '新標題');
    await tester.pump();
    verifyNoUpdate();
    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();

    verify(() => tripRepo.updateTrip('okinawa', title: '新標題')).called(1);
    expect(find.byType(EditTripScreen), findsNothing);
    expect(find.byKey(const ValueKey('app-large-screen-sheet')), findsNothing);
    expect(find.text('開啟編輯'), findsOneWidget);
  });

  testWidgets('沒有變更時按「完成」直接關閉，不送出也不詢問', (tester) async {
    await openSheet(tester);

    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();

    verifyNoUpdate();
    expect(find.byType(EditTripScreen), findsNothing);
    expect(find.text('捨棄未儲存的變更？'), findsNothing);
  });

  testWidgets('改了標題但還沒送出時不會跳出「捨棄未儲存的變更」', (tester) async {
    await openSheet(tester);
    await tester.enterText(find.byKey(const ValueKey('edit-title')), '京都七日行');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();

    expect(find.text('捨棄未儲存的變更？'), findsNothing);
  });

  testWidgets('語言選擇後立即送出 updateTrip(lang)，不必失焦或按完成', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('edit-lang')));
    await tester.tap(find.byKey(const ValueKey('edit-lang')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    verify(() => tripRepo.updateTrip('okinawa', lang: 'en')).called(1);
  });

  testWidgets('發布狀態切換後立即送出 updateTrip(published)', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('edit-published')), 100);
    await tester.tap(find.byKey(const ValueKey('edit-published')));
    await tester.pump();

    verify(() => tripRepo.updateTrip('okinawa', published: 0)).called(1);
  });

  testWidgets('移除目的地後立即送出 updateTrip(destinations)', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await openStep(tester, 'edit-destinations');
    await tester.tap(find.byTooltip('移除那霸'));
    await tester.pumpAndSettle();

    verify(() => tripRepo.updateTrip('okinawa', destinations: [])).called(1);
  });

  testWidgets('送出中又輸入新標題：成功後保留較新輸入，之後失焦再送一次', (tester) async {
    final pending = Completer<void>();
    when(
      () => tripRepo.updateTrip('okinawa', title: '送出的標題'),
    ).thenAnswer((_) => pending.future);

    await openSheet(tester);
    await tester.enterText(find.byKey(const ValueKey('edit-title')), '送出的標題');
    await blur(tester);
    verify(() => tripRepo.updateTrip('okinawa', title: '送出的標題')).called(1);

    await tester.enterText(find.byKey(const ValueKey('edit-title')), '後來的標題');
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();

    expect(find.byType(EditTripScreen), findsOneWidget);
    expect(find.text('後來的標題'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();
    verify(() => tripRepo.updateTrip('okinawa', title: '後來的標題')).called(1);
    expect(find.byType(EditTripScreen), findsNothing);
  });

  testWidgets('送出進度可見且不重複送出', (tester) async {
    final pending = Completer<void>();
    when(
      () => tripRepo.updateTrip('okinawa', title: '保留這個標題'),
    ).thenAnswer((_) => pending.future);
    await openSheet(tester);
    await tester.enterText(find.byKey(const ValueKey('edit-title')), '保留這個標題');
    await blur(tester);

    expect(find.text('儲存中…'), findsOneWidget);
    await blur(tester);
    verify(() => tripRepo.updateTrip('okinawa', title: '保留這個標題')).called(1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('儲存中…'), findsNothing);
  });

  testWidgets('全螢幕編輯開啟鍵盤時儲存進度仍可見', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final pending = Completer<void>();
    when(
      () => tripRepo.updateTrip('okinawa', title: '鍵盤中的草稿'),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('edit-title')), '鍵盤中的草稿');
    await blur(tester);

    expect(tester.getBottomRight(find.text('儲存中…')).dy, lessThanOrEqualTo(544));
    await tester.pumpWidget(const SizedBox());
    pending.complete();
    await tester.pump();
  });

  group('失敗與驗證路徑', () {
    testWidgets('送出失敗保留輸入，在欄位旁就地顯示錯誤與重試，重試成功後錯誤消失', (tester) async {
      var requests = 0;
      when(() => tripRepo.updateTrip('okinawa', title: '保留這個標題')).thenAnswer((
        _,
      ) async {
        requests++;
        if (requests == 1) throw Exception('暫時無法連線');
      });
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('edit-title')),
        '保留這個標題',
      );
      await blur(tester);
      await tester.pumpAndSettle();

      expect(find.text('保留這個標題'), findsOneWidget);
      expect(find.text('儲存失敗，請稍後再試'), findsOneWidget);
      // 錯誤就在標題所在的卡片下方，而不是頁面最底。
      expect(
        tester.getTopLeft(find.text('儲存失敗，請稍後再試')).dy,
        lessThan(tester.getTopLeft(find.text('日期')).dy),
      );
      // 只有失敗的欄位有重試；描述沒有被送過，不顯示。
      expect(find.byKey(const ValueKey('edit-retry-title')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('edit-retry-description')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('edit-retry-title')));
      await tester.pumpAndSettle();

      expect(requests, 2);
      expect(find.text('儲存失敗，請稍後再試'), findsNothing);
      expect(find.byKey(const ValueKey('edit-retry-title')), findsNothing);
      expect(find.text('保留這個標題'), findsOneWidget);
    });

    testWidgets('兩個欄位都送出失敗：錯誤與重試只顯示一份（重試本來就送全部）', (tester) async {
      when(
        () => tripRepo.updateTrip(
          any(),
          title: any(named: 'title'),
          description: any(named: 'description'),
        ),
      ).thenAnswer((_) async => throw Exception('暫時無法連線'));
      tester.view.physicalSize = const Size(500, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '新標題');
      await blur(tester);
      await tester.pumpAndSettle();
      final desc = find.byKey(const ValueKey('edit-desc'));
      await scrollTo(tester, desc, 200);
      await tester.enterText(desc, '新描述');
      await blur(tester);
      await tester.pumpAndSettle();

      expect(find.text('儲存失敗，請稍後再試'), findsOneWidget);
      expect(find.text('重試'), findsOneWidget);
    });

    testWidgets('切換發布失敗：開關保留使用者的選擇並在旁邊顯示重試', (tester) async {
      when(
        () => tripRepo.updateTrip('okinawa', published: 0),
      ).thenThrow(Exception('boom'));
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('edit-published')), 100);
      await tester.tap(find.byKey(const ValueKey('edit-published')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('edit-published')),
            )
            .value,
        isFalse,
      );
      expect(
        find.byKey(const ValueKey('edit-retry-published')),
        findsOneWidget,
      );
    });

    testWidgets('有未送出成功的變更時按「完成」攔截，說出是哪個欄位；放棄後關閉', (tester) async {
      when(
        () => tripRepo.updateTrip('okinawa', title: '送不出去'),
      ).thenThrow(Exception('boom'));
      await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '送不出去');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();

      expect(find.text('有變更尚未送出'), findsOneWidget);
      expect(find.textContaining('行程名稱還沒有送出成功'), findsOneWidget);
      expect(find.byType(EditTripScreen), findsOneWidget);

      await tester.tap(find.widgetWithText(CupertinoDialogAction, '放棄變更'));
      await tester.pumpAndSettle();
      expect(find.byType(EditTripScreen), findsNothing);
    });

    testWidgets('攔截時選「重試」會再送一次，成功就關閉', (tester) async {
      var requests = 0;
      when(() => tripRepo.updateTrip('okinawa', title: '第二次才成功')).thenAnswer((
        _,
      ) async {
        requests++;
        if (requests == 1) throw Exception('boom');
      });
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('edit-title')),
        '第二次才成功',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();
      expect(find.text('有變更尚未送出'), findsOneWidget);

      await tester.tap(find.widgetWithText(CupertinoDialogAction, '重試'));
      await tester.pumpAndSettle();

      expect(requests, 2);
      expect(find.byType(EditTripScreen), findsNothing);
    });

    testWidgets('標題清空不送出，就地提示；補回文字後提示消失', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '');
      await blur(tester);

      verifyNoUpdate();
      expect(find.text('行程名稱不能是空白'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('edit-title')), '有字了');
      await tester.pump();
      expect(find.text('行程名稱不能是空白'), findsNothing);
    });

    testWidgets('標題只有空白也視為空白', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '   ');
      await blur(tester);

      verifyNoUpdate();
      expect(find.text('行程名稱不能是空白'), findsOneWidget);
    });

    testWidgets('標題清空時按「完成」：不送標題、直接關閉', (tester) async {
      await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();

      verifyNoUpdate();
      expect(find.byType(EditTripScreen), findsNothing);
    });

    testWidgets('標題清空時按「完成」遇到其他欄位送出失敗：欄位還原成上次成功的標題', (tester) async {
      when(
        () => tripRepo.updateTrip('okinawa', description: '新描述'),
      ).thenThrow(Exception('boom'));
      await openSheet(tester);
      await tester.enterText(find.byKey(const ValueKey('edit-title')), '');
      final desc = find.byKey(const ValueKey('edit-desc'));
      await scrollTo(tester, desc, 200);
      await tester.enterText(desc, '新描述');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();

      // 標題沒有被送出（baseline 仍是原標題），攔截框只提描述。
      verifyNever(
        () => tripRepo.updateTrip(
          any(),
          title: any(named: 'title', that: isNotNull),
          description: any(named: 'description'),
        ),
      );
      expect(find.text('有變更尚未送出'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EditTripScreen)),
      );
      expect(
        container.read(editTripControllerProvider('okinawa')).title,
        '原標題',
      );
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '放棄變更'));
      await tester.pumpAndSettle();
    });
  });

  Finder confirmDelete(int dayNum) =>
      find.widgetWithText(CupertinoDialogAction, '刪除 Day $dayNum');

  Future<void> askDeleteDay3(WidgetTester tester) async {
    final menu = find.byKey(const ValueKey('edit-day-menu-3'));
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-delete-day-3')));
    await tester.pumpAndSettle();
  }

  testWidgets('天數清單顯示名稱、日期、停留點數與距離；沒有距離就不寫', (tester) async {
    TimelineEntry stop(int id, {int? distanceM}) => TimelineEntry(
      id: id,
      sortOrder: id,
      title: '停留點',
      version: 1,
      travel: distanceM == null
          ? null
          : Travel(type: 'driving', distanceM: distanceM),
    );
    when(() => tripRepo.fetchDays(any())).thenAnswer(
      (_) async => [
        TripDay(
          id: 11,
          dayNum: 1,
          date: '2026-07-01',
          label: '那霸市區',
          version: 1,
          timeline: [
            stop(1, distanceM: 12400),
            stop(2, distanceM: 4700),
            stop(3),
          ],
        ),
        TripDay(
          id: 12,
          dayNum: 2,
          date: '2026-07-02',
          version: 1,
          timeline: [stop(4), stop(5)],
        ),
        const TripDay(id: 13, dayNum: 3, date: '2026-07-03', version: 1),
      ],
    );
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('edit-add-day-end')));

    TpFormRow day(int n) =>
        tester.widget<TpFormRow>(find.byKey(ValueKey('edit-day-$n')));
    expect(day(1).label, '那霸市區');
    expect(day(1).subtitle, '7/1（三）· 3 個停留點 · 17\u00a0km');
    expect(day(2).label, '7/2（四）');
    expect(day(2).subtitle, '2 個停留點');
    expect(day(3).subtitle, '沒有停留點');
    expect(find.text('共 3 天'), findsOneWidget);
  });

  testWidgets('每日距離與時間軸相同：以交通段為準', (tester) async {
    const timeline = [
      TimelineEntry(
        id: 1,
        sortOrder: 0,
        title: '首里城',
        version: 1,
        travel: Travel(type: 'driving', distanceM: 2000),
      ),
      TimelineEntry(id: 2, sortOrder: 1, title: '波上宮', version: 1),
    ];
    const segments = [
      TripSegment(
        id: 5,
        fromEntryId: 1,
        toEntryId: 2,
        mode: 'driving',
        distanceM: 8000,
        version: 1,
      ),
    ];
    const day = TripDay(
      id: 11,
      dayNum: 1,
      date: '2026-07-01',
      version: 1,
      timeline: timeline,
    );
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => [day]);
    when(
      () => tripRepo.watchSegments(tripId: 'okinawa'),
    ).thenAnswer((_) => Stream.value(segments));
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('edit-add-day-end')));
    expect(
      tester
          .widget<TpFormRow>(find.byKey(const ValueKey('edit-day-1')))
          .subtitle,
      '2 個停留點 · 8\u00a0km',
    );
  });

  testWidgets('只剩一天時沒有刪除選單', (tester) async {
    when(
      () => tripRepo.fetchDays(any()),
    ).thenAnswer((_) async => [_days.first]);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('edit-add-day-end')));

    expect(find.byKey(const ValueKey('edit-day-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-day-menu-1')), findsNothing);
  });

  testWidgets('目的地改了會建議新名稱，套用後立即儲存', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('目的地已變更'), findsNothing);

    await openStep(tester, 'edit-destinations');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dest-hot-沖繩')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-hot-沖繩')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('目的地已變更，要更新名稱為「2026 那霸・沖繩」？'), findsOneWidget);

    await tester.tap(find.text('套用'));
    await tester.pumpAndSettle();
    verify(() => tripRepo.updateTrip('okinawa', title: '2026 那霸・沖繩')).called(1);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('edit-title')))
          .controller!
          .text,
      '2026 那霸・沖繩',
    );
    expect(find.textContaining('目的地已變更'), findsNothing);
  });

  testWidgets('建議的新名稱可以忽略，名稱不變', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openStep(tester, 'edit-destinations');
    await tester.tap(find.byTooltip('移除那霸'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dest-hot-沖繩')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-hot-沖繩')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.textContaining('「2026 沖繩」'), findsOneWidget);

    await tester.tap(find.text('忽略'));
    await tester.pumpAndSettle();
    expect(find.textContaining('目的地已變更'), findsNothing);
    expect(find.text('原標題'), findsOneWidget);
  });

  testWidgets('分組順序與 Web 相同：日期、天數、發布、描述、預設', (tester) async {
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final tops = [
      for (final title in ['日期', '天數', '發布', '描述', '預設'])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort());
    final card = find.ancestor(
      of: find.byKey(const ValueKey('edit-currencies')),
      matching: find.byType(TpFormSection),
    );
    expect(tester.widget<TpFormSection>(card).title, '預設');
    expect(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('edit-lang')),
      ),
      findsOneWidget,
    );
  });

  group('改開始日期（#754）', () {
    Future<void> pickStart(WidgetTester tester, String day) async {
      final field = find.byKey(const ValueKey('edit-shift-days'));
      await scrollTo(tester, field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      final picker = find.byType(CalendarDatePicker);
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: picker, matching: find.text(day)));
      await tester.pumpAndSettle();
    }

    Future<void> apply(WidgetTester tester) async {
      final button = find.byKey(const ValueKey('edit-shift-apply'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    final preview = find.byKey(const ValueKey('edit-shift-preview'));

    void verifyNoShift() => verifyNever(
      () => tripRepo.shiftDays(
        tripId: any(named: 'tripId'),
        startDate: any(named: 'startDate'),
      ),
    );

    testWidgets('選了先列出每天的新舊日期，按「套用新日期」才平移', (tester) async {
      tester.view.physicalSize = const Size(390, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var days = _days;
      when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => days);
      when(
        () => tripRepo.shiftDays(tripId: 'okinawa', startDate: '2026-04-30'),
      ).thenAnswer((_) async {
        days = const [
          TripDay(id: 11, dayNum: 1, date: '2026-04-30', version: 2),
          TripDay(id: 12, dayNum: 2, date: '2026-05-01', version: 2),
        ];
        return (
          newStartDate: '2026-04-30',
          newEndDate: '2026-05-01',
          daysShifted: 2,
        );
      });
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('edit-shift-days')));
      expect(find.textContaining('4 月 23 日（四）'), findsOneWidget);
      expect(preview, findsNothing);

      await pickStart(tester, '30');

      verifyNoShift();
      expect(find.byType(CalendarDatePicker), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('edit-shift-days'))).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('app-form-header'))).bottom,
        ),
      );
      expect(find.textContaining('4 月 30 日（四）'), findsOneWidget);
      expect(tester.widget<TpFormRow>(preview).label, '4/30（四）–5/1（五）');
      expect(
        tester.widget<TpFormRow>(preview).subtitle,
        '原本是 4/23（四）–4/24（五），整趟往後 7 天',
      );
      TpFormRow moved(int n) =>
          tester.widget<TpFormRow>(find.byKey(ValueKey('edit-shift-day-$n')));
      expect(moved(1).value, '4/23（四）→ 4/30（四）');
      expect(moved(2).value, '4/24（五）→ 5/1（五）');

      await apply(tester);

      verify(
        () => tripRepo.shiftDays(tripId: 'okinawa', startDate: '2026-04-30'),
      ).called(1);
      expect(preview, findsNothing);
      expect(find.textContaining('4 月 30 日（四）'), findsOneWidget);
      expect(find.text('出發日期已變更為 4/30'), findsOneWidget);
    });

    testWidgets('選回原本的日期就沒有預覽', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await pickStart(tester, '20');
      expect(tester.widget<TpFormRow>(preview).subtitle, endsWith('整趟往前 3 天'));

      await pickStart(tester, '23');

      expect(preview, findsNothing);
      verifyNoShift();
    });

    testWidgets('套用失敗時保留選好的日期與預覽，可以再套用一次', (tester) async {
      when(
        () => tripRepo.shiftDays(tripId: 'okinawa', startDate: '2026-04-30'),
      ).thenThrow(Exception('offline'));
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await pickStart(tester, '30');
      await apply(tester);

      expect(find.text('平移失敗，請稍後再試'), findsOneWidget);
      expect(preview, findsOneWidget);
      await apply(tester);
      verify(
        () => tripRepo.shiftDays(tripId: 'okinawa', startDate: '2026-04-30'),
      ).called(2);
    });

    testWidgets('平移成功但重新載入失敗時，不說平移失敗，畫面顯示新的日期', (tester) async {
      when(
        () => tripRepo.shiftDays(tripId: 'okinawa', startDate: '2026-04-30'),
      ).thenAnswer(
        (_) async => (
          newStartDate: '2026-04-30',
          newEndDate: '2026-05-01',
          daysShifted: 2,
        ),
      );
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await pickStart(tester, '30');
      when(() => tripRepo.fetchDays('okinawa')).thenThrow(Exception('offline'));
      await apply(tester);

      expect(find.textContaining('平移失敗'), findsNothing);
      expect(find.text('出發日期已變更為 4/30'), findsOneWidget);
      expect(preview, findsNothing);
      expect(find.textContaining('4 月 30 日（四）'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('5/1（五）'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    });

    testWidgets('還沒套用就按完成會先問；捨棄後關閉，日期沒有變', (tester) async {
      await openSheet(tester);
      await pickStart(tester, '30');
      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();
      expect(find.text('新日期還沒有套用'), findsOneWidget);

      await tester.tap(find.widgetWithText(CupertinoDialogAction, '繼續編輯'));
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('edit-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '捨棄變更'));
      await tester.pumpAndSettle();
      expect(find.byType(EditTripScreen), findsNothing);
      verifyNoShift();
    });
  });

  testWidgets('天數操作立即生效，完成後沒有可放棄的草稿', (tester) async {
    var summaries = _days;
    const addedDay = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      version: 1,
    );
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.createDay(tripId: 'okinawa', position: 'end'),
    ).thenAnswer((_) async {
      summaries = [...summaries, addedDay];
      return addedDay;
    });

    await openSheet(tester);
    await scrollTo(tester, find.byKey(const ValueKey('edit-add-day-end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-add-day-end')));
    await tester.pumpAndSettle();
    verify(
      () => tripRepo.createDay(tripId: 'okinawa', position: 'end'),
    ).called(1);

    await tester.tap(find.byKey(const ValueKey('edit-done')));
    await tester.pumpAndSettle();
    expect(find.byType(EditTripScreen), findsNothing);
    expect(find.text('捨棄未儲存的變更？'), findsNothing);
    verifyNoUpdate();
    await tester.tap(find.text('開啟編輯'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('4/25（六）'));
    expect(find.text('4/25（六）'), findsOneWidget);
  });

  testWidgets('新增/刪除天數 → createDay/deleteDay 並刷新摘要', (tester) async {
    var summaries = _days;
    const addedDay = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.createDay(
        tripId: any(named: 'tripId'),
        position: any(named: 'position'),
        date: any(named: 'date'),
      ),
    ).thenAnswer((_) async {
      summaries = [...summaries, addedDay];
      return addedDay;
    });
    when(
      () => tripRepo.deleteDay(
        tripId: any(named: 'tripId'),
        dayNum: any(named: 'dayNum'),
      ),
    ).thenAnswer((_) async {
      summaries = _days;
      return 0;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-add-day-end')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('4/24（五）'), findsOneWidget);
    expect(find.text('北部景點'), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('edit-add-day-end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-add-day-end')));
    await tester.pumpAndSettle();

    verify(
      () => tripRepo.createDay(tripId: 'okinawa', position: 'end', date: null),
    ).called(1);
    expect(find.text('4/25（六）'), findsOneWidget);
    expect(find.text('返回日'), findsNothing);

    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
    expect(find.text('4/25（六）'), findsNothing);
    expect(find.text('Day 3 已刪除'), findsOneWidget);
  });

  testWidgets('日期中間有缺口 → createDay(insert,date) 新增缺少日期', (tester) async {
    var summaries = const [
      TripDay(
        id: 11,
        dayNum: 1,
        date: '2026-04-23',
        dayOfWeek: '四',
        title: '抵達那霸',
        version: 1,
      ),
      TripDay(
        id: 12,
        dayNum: 2,
        date: '2026-04-25',
        dayOfWeek: '六',
        title: '返回日',
        version: 1,
      ),
    ];
    const restoredDay = TripDay(
      id: 13,
      dayNum: 2,
      date: '2026-04-24',
      dayOfWeek: '五',
      title: 'Day 2',
      version: 1,
    );
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.createDay(
        tripId: any(named: 'tripId'),
        position: any(named: 'position'),
        date: any(named: 'date'),
      ),
    ).thenAnswer((_) async {
      summaries = const [
        TripDay(
          id: 11,
          dayNum: 1,
          date: '2026-04-23',
          dayOfWeek: '四',
          title: '抵達那霸',
          version: 1,
        ),
        restoredDay,
        TripDay(
          id: 12,
          dayNum: 3,
          date: '2026-04-25',
          dayOfWeek: '六',
          title: '返回日',
          version: 1,
        ),
      ];
      return restoredDay;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-create-missing-day-2026-04-24')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('4/24（五）沒有這一天'), findsOneWidget);
    expect(find.text('可以補回來'), findsOneWidget);
    expect(find.text('補上'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('edit-create-missing-day-2026-04-24')),
    );
    await tester.pumpAndSettle();

    verify(
      () => tripRepo.createDay(
        tripId: 'okinawa',
        position: 'insert',
        date: '2026-04-24',
      ),
    ).called(1);
    expect(find.text('已加回 4/24'), findsOneWidget);
  });

  testWidgets('刪除行程日明示影響並鎖定操作，成功後才從畫面移除', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
      timeline: [
        TimelineEntry(id: 1, sortOrder: 0, title: '首里城', version: 1),
        TimelineEntry(id: 2, sortOrder: 1, title: '國際通', version: 1),
      ],
    );
    var summaries = [..._days, dayToDelete];
    final deleteCompleter = Completer<int>();
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3),
    ).thenAnswer((_) => deleteCompleter.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);

    expect(find.text('刪除 Day 3？'), findsOneWidget);
    expect(
      find.text(
        'Day 3（4/25）目前有 2 個停留點。'
        '確認後將同時刪除這些停留點與排程，此操作不可復原。',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<CupertinoDialogAction>(confirmDelete(3))
          .isDestructiveAction,
      isTrue,
    );

    await tester.tap(confirmDelete(3));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('edit-day-mutation-progress')),
      findsOneWidget,
    );
    expect(find.text('4/25（六）'), findsOneWidget);
    expect(
      tester
          .widget<TpMoreMenuButton<int>>(
            find.byKey(const ValueKey('edit-day-menu-3')),
          )
          .enabled,
      isFalse,
    );

    summaries = _days;
    deleteCompleter.complete(2);
    await tester.pumpAndSettle();

    expect(find.text('4/25（六）'), findsNothing);
    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
  });

  testWidgets('DELETE 例外但 stable Day 仍存在時，重試先重新確認才可再刪', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    const renumberedTarget = TripDay(
      id: 13,
      dayNum: 2,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    const replacementDay = TripDay(
      id: 14,
      dayNum: 3,
      date: '2026-04-26',
      dayOfWeek: '日',
      title: '加碼行程',
      version: 1,
    );
    var summaries = [..._days, dayToDelete];
    var deleteCount = 0;
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.deleteDay(
        tripId: 'okinawa',
        dayNum: any(named: 'dayNum'),
      ),
    ).thenAnswer((invocation) async {
      deleteCount++;
      if (deleteCount == 1) {
        summaries = [_days.first, renumberedTarget, replacementDay];
        throw Exception('response lost');
      }
      summaries = [
        _days.first,
        const TripDay(
          id: 14,
          dayNum: 2,
          date: '2026-04-26',
          dayOfWeek: '日',
          title: '加碼行程',
          version: 1,
        ),
      ];
      return 2;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('4/25（六）'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-error-banner')), findsOneWidget);
    expect(
      find.text('無法確認「Day 2 · 2026-04-25（六）」已刪除；重新整理後仍找到同一個行程日'),
      findsOneWidget,
    );

    tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重試'))
        .onPressed!();
    await tester.pumpAndSettle();
    expect(deleteCount, 1);
    expect(find.text('刪除 Day 2？'), findsOneWidget);

    await tester.tap(confirmDelete(2));
    await tester.pumpAndSettle();

    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 2)).called(1);
    expect(find.text('4/25（六）'), findsNothing);
  });

  testWidgets('重試刪除前一律重新取得 server truth，再以 stable Day id 解析 dayNum', (
    tester,
  ) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    const replacementDay = TripDay(
      id: 14,
      dayNum: 3,
      date: '2026-04-26',
      dayOfWeek: '日',
      title: '加碼行程',
      version: 1,
    );
    const serverTarget = TripDay(
      id: 13,
      dayNum: 4,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 2,
    );
    var summaries = [..._days, dayToDelete];
    final deletedDayNums = <int>[];
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.deleteDay(
        tripId: 'okinawa',
        dayNum: any(named: 'dayNum'),
      ),
    ).thenAnswer((invocation) async {
      final dayNum = invocation.namedArguments[#dayNum]! as int;
      deletedDayNums.add(dayNum);
      if (deletedDayNums.length == 1) {
        throw Exception('response lost');
      }
      summaries = [..._days, replacementDay];
      return 2;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pumpAndSettle();

    expect(deletedDayNums, [3]);
    expect(find.byKey(const ValueKey('app-error-banner')), findsOneWidget);

    summaries = [..._days, replacementDay, serverTarget];
    tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重試'))
        .onPressed!();
    await tester.pumpAndSettle();

    expect(deletedDayNums, [3]);
    expect(find.text('刪除 Day 4？'), findsOneWidget);

    await tester.tap(confirmDelete(4));
    await tester.pumpAndSettle();

    expect(deletedDayNums, [3, 4]);
  });

  testWidgets('重試時 stable Day 已不在目前狀態，只重新驗證且不送 DELETE', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    var summaries = [..._days, dayToDelete];
    var deleteCount = 0;
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async => summaries);
    when(
      () => tripRepo.createDay(
        tripId: any(named: 'tripId'),
        position: any(named: 'position'),
        date: any(named: 'date'),
      ),
    ).thenAnswer((_) async => _days.last);
    when(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).thenAnswer((
      _,
    ) async {
      deleteCount++;
      throw Exception('response lost');
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-error-banner')), findsOneWidget);

    summaries = _days;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EditTripScreen)),
    );
    await container
        .read(editTripControllerProvider('okinawa').notifier)
        .addDay('end');
    await tester.pumpAndSettle();

    tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重試'))
        .onPressed!();
    await tester.pumpAndSettle();

    expect(deleteCount, 1);
    expect(find.text('此行程日已不存在'), findsOneWidget);
  });

  testWidgets('DELETE 例外但 stable Day 已不存在時，視為已 commit 且不重送', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    var fetchCount = 0;
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async {
      fetchCount++;
      return fetchCount == 1 ? [..._days, dayToDelete] : _days;
    });
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async {
      fetchCount++;
      return fetchCount == 1 ? [..._days, dayToDelete] : _days;
    });
    when(
      () => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3),
    ).thenThrow(Exception('response lost'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pumpAndSettle();

    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
    expect(fetchCount, 2);
    expect(find.text('4/25（六）'), findsNothing);
    expect(find.text('Day 3 已刪除'), findsOneWidget);
  });

  testWidgets('DELETE 例外且驗證刷新失敗時，所有重試都只 fetch stable Day', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    var fetchCount = 0;
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async {
      fetchCount++;
      if (fetchCount == 1) return [..._days, dayToDelete];
      if (fetchCount <= 3) throw Exception('verification offline');
      return _days;
    });
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async {
      fetchCount++;
      if (fetchCount == 1) return [..._days, dayToDelete];
      if (fetchCount <= 3) throw Exception('verification offline');
      return _days;
    });
    when(
      () => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3),
    ).thenThrow(Exception('response lost'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('無法確認「Day 3 · 2026-04-25（六）」是否已刪除，請重試確認'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fetchCount, 3);

    tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重試'))
        .onPressed!();
    await tester.pumpAndSettle();

    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
    expect(fetchCount, 4);
    expect(find.text('4/25（六）'), findsNothing);
  });

  testWidgets('刪除已成功但摘要刷新失敗時，重試只刷新而不再送 DELETE', (tester) async {
    const dayToDelete = TripDay(
      id: 13,
      dayNum: 3,
      date: '2026-04-25',
      dayOfWeek: '六',
      title: '返回日',
      version: 1,
    );
    var fetchCount = 0;
    when(() => tripRepo.fetchDays(any())).thenAnswer((_) async {
      fetchCount++;
      if (fetchCount == 1) return [..._days, dayToDelete];
      if (fetchCount == 2) throw Exception('refresh offline');
      return _days;
    });
    when(
      () => tripRepo.fetchDays(any(), policy: CacheReadPolicy.networkOnly),
    ).thenAnswer((_) async {
      fetchCount++;
      if (fetchCount == 1) return [..._days, dayToDelete];
      if (fetchCount == 2) throw Exception('refresh offline');
      return _days;
    });
    when(
      () => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3),
    ).thenAnswer((_) async => 2);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('edit-day-menu-3')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await askDeleteDay3(tester);
    await tester.tap(confirmDelete(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('「Day 3 · 2026-04-25（六）」已刪除，但無法重新整理行程日'), findsOneWidget);
    expect(
      tester
          .widget<TpMoreMenuButton<int>>(
            find.byKey(const ValueKey('edit-day-menu-3')),
          )
          .enabled,
      isFalse,
    );

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    verify(() => tripRepo.deleteDay(tripId: 'okinawa', dayNum: 3)).called(1);
    expect(fetchCount, 3);
    expect(find.text('4/25（六）'), findsNothing);
  });

  group('國家（#1838）', () {
    Future<void> tapInCountrySection(WidgetTester tester, Finder f) async {
      final target = find.descendant(
        of: find.byKey(const ValueKey('trip-country-section')),
        matching: f,
      );
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    testWidgets('沒有國家的既有行程：提示從常去國家挑，挑了立即儲存', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await openStep(tester, 'edit-countries');
      expect(find.textContaining('抓不到目的地所在的國家'), findsOneWidget);
      await tapInCountrySection(tester, find.text('日本'));

      verify(
        () => tripRepo.updateTrip(
          'okinawa',
          countries: 'JP',
          destinationCountries: '',
        ),
      ).called(1);
    });

    testWidgets('移除既有國家 → 立即儲存清空', (tester) async {
      when(() => tripRepo.fetchTrip(any())).thenAnswer(
        (_) async => const Trip(
          id: 'okinawa',
          name: 'Okinawa',
          title: '原標題',
          countries: 'JP',
          destinations: [TripDestination(name: '那霸')],
        ),
      );
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await openStep(tester, 'edit-countries');
      await tapInCountrySection(tester, find.byTooltip('移除國家：日本'));

      verify(
        () => tripRepo.updateTrip(
          'okinawa',
          countries: '',
          destinationCountries: '',
        ),
      ).called(1);
    });
  });

  group('幣別（#1854）', () {
    Finder inCurrencySection(Finder f) => find.descendant(
      of: find.byKey(const ValueKey('trip-currency-section')),
      matching: f,
    );

    Finder usable(String code) =>
        find.byKey(ValueKey('trip-currency-row-$code'));
    TpFormCheckRow usableRow(WidgetTester tester, String code) =>
        tester.widget<TpFormCheckRow>(usable(code));
    TpPickerField<String> homeField(WidgetTester tester) =>
        tester.widget<TpPickerField<String>>(
          find.byKey(const ValueKey('trip-currency-home')),
        );

    Future<void> showCurrencySection(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await openStep(tester, 'edit-currencies');
    }

    Future<void> tapInSection(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(inCurrencySection(f));
      await tester.pumpAndSettle();
      await tester.tap(inCurrencySection(f));
      await tester.pumpAndSettle();
    }

    void stubCountries(String countries) {
      when(() => tripRepo.fetchTrip(any())).thenAnswer(
        (_) async => Trip(
          id: 'okinawa',
          name: 'Okinawa',
          title: '原標題',
          countries: countries,
          destinations: const [TripDestination(name: '那霸')],
        ),
      );
    }

    testWidgets('沒設定過幣別的舊行程：依國家建議，確認後才寫入', (tester) async {
      stubCountries('JP');
      when(
        () => expenseRepo.fetchSettings(any()),
      ).thenAnswer((_) async => _settings(travel: const [], version: 0));
      when(
        () => expenseRepo.updateSettings(any(), any()),
      ).thenAnswer((_) async => _settings(travel: const ['JPY'], version: 1));
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('edit-currencies')));
      expect(find.text('還沒確認'), findsOneWidget);
      await showCurrencySection(tester);

      expect(
        inCurrencySection(find.text('這趟行程還沒設定旅行幣別。以下依國家建議，確認後就能開始記帳。')),
        findsOneWidget,
      );
      expect(usableRow(tester, 'JPY').checked, isTrue);
      expect(usableRow(tester, 'JPY').label, '日圓 JPY');
      expect(usableRow(tester, 'JPY').subtitle, '依國家建議');
      final tops = [
        for (final title in ['預設幣別', '本國幣別', '可以使用的幣別'])
          tester.getTopLeft(inCurrencySection(find.text(title))).dy,
      ];
      expect(tops, [...tops]..sort());
      verifyNever(() => expenseRepo.updateSettings(any(), any()));

      await tapInSection(tester, find.text('確認幣別'));

      verify(
        () => expenseRepo.updateSettings('okinawa', {
          'expectedVersion': 0,
          'travelCurrencies': ['JPY'],
        }),
      ).called(1);
      expect(inCurrencySection(find.text('確認幣別')), findsNothing);
      expect(usableRow(tester, 'JPY').subtitle, isNull);
    });

    testWidgets('取消勾選就移除，立即帶 version 寫入', (tester) async {
      when(
        () => expenseRepo.updateSettings(any(), any()),
      ).thenAnswer((_) async => _settings(travel: const ['JPY'], version: 4));
      await tester.pumpWidget(buildApp());
      await showCurrencySection(tester);

      await tapInSection(tester, usable('EUR'));

      verify(
        () => expenseRepo.updateSettings('okinawa', {
          'expectedVersion': 3,
          'travelCurrencies': ['JPY'],
        }),
      ).called(1);
      expect(usableRow(tester, 'EUR').checked, isFalse);
    });

    testWidgets('「設為預設」把幣別移到第一個', (tester) async {
      when(() => expenseRepo.updateSettings(any(), any())).thenAnswer(
        (_) async => _settings(travel: const ['EUR', 'JPY'], version: 4),
      );
      await tester.pumpWidget(buildApp());
      await showCurrencySection(tester);

      await tapInSection(tester, find.text('設為預設'));

      verify(
        () => expenseRepo.updateSettings('okinawa', {
          'expectedVersion': 3,
          'travelCurrencies': ['EUR', 'JPY'],
        }),
      ).called(1);
    });

    testWidgets('移除使用中的幣別被拒：顯示是哪個幣別並回復', (tester) async {
      when(() => expenseRepo.updateSettings(any(), any())).thenThrow(
        const ApiError(
          status: 409,
          code: 'EXPENSE_CURRENCY_IN_USE',
          message: 'EUR',
          payload: {
            'error': {
              'code': 'EXPENSE_CURRENCY_IN_USE',
              'message': 'EUR',
              'currencies': ['EUR'],
            },
          },
        ),
      );
      await tester.pumpWidget(buildApp());
      await showCurrencySection(tester);

      await tapInSection(tester, usable('EUR'));

      expect(
        inCurrencySection(find.text('歐元 EUR 已有支出或還款使用，不能移除。')),
        findsOneWidget,
      );
      expect(usableRow(tester, 'EUR').checked, isTrue);
    });

    testWidgets('版本衝突：說明原因並改成顯示最新的設定', (tester) async {
      var reads = 0;
      when(() => expenseRepo.fetchSettings(any())).thenAnswer(
        (_) async => ++reads == 1
            ? _settings()
            : _settings(travel: const ['JPY', 'USD'], version: 5),
      );
      when(() => expenseRepo.updateSettings(any(), any())).thenThrow(
        const ApiError(status: 409, code: 'STALE_ENTRY', message: 'stale'),
      );
      await tester.pumpWidget(buildApp());
      await showCurrencySection(tester);

      await tapInSection(tester, usable('EUR'));

      expect(
        inCurrencySection(find.text('幣別設定已被其他人更新，已改成顯示最新的設定，請再改一次。')),
        findsOneWidget,
      );
      expect(usableRow(tester, 'USD').checked, isTrue);
      expect(usableRow(tester, 'EUR').checked, isFalse);
    });

    testWidgets('移除結算幣別：不送出，請使用者先改結算幣別', (tester) async {
      when(
        () => expenseRepo.fetchSettings(any()),
      ).thenAnswer((_) async => _settings(settlement: 'EUR'));
      await tester.pumpWidget(buildApp());
      await showCurrencySection(tester);

      await tapInSection(tester, usable('EUR'));

      verifyNever(() => expenseRepo.updateSettings(any(), any()));
      expect(
        inCurrencySection(
          find.text('歐元 EUR 是合併結算用的結算幣別，請先到「分帳 › 幣別與匯率」改結算幣別再移除。'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('viewer 唯讀：不能勾選、改預設與確認', (tester) async {
      stubCountries('JP');
      when(
        () => expenseRepo.fetchSettings(any()),
      ).thenAnswer((_) async => _settings(travel: const [], version: 0));
      await tester.pumpWidget(buildApp(role: 'viewer'));
      await showCurrencySection(tester);

      expect(
        inCurrencySection(find.text('這趟行程還沒設定旅行幣別，以下是依國家的建議。')),
        findsOneWidget,
      );
      expect(usableRow(tester, 'JPY').checked, isTrue);
      expect(usableRow(tester, 'JPY').onChanged, isNull);
      expect(inCurrencySection(find.text('設為預設')), findsNothing);
      expect(inCurrencySection(find.text('確認幣別')), findsNothing);
      expect(homeField(tester).onChanged, isNull);
    });

    testWidgets('寫入權限看帳本不看行程角色：owner 但帳本說不能寫就唯讀', (tester) async {
      await tester.pumpWidget(buildApp(role: 'owner', ledgerCanWrite: false));
      await showCurrencySection(tester);

      expect(usableRow(tester, 'JPY').onChanged, isNull);
      expect(inCurrencySection(find.text('設為預設')), findsNothing);
      expect(homeField(tester).onChanged, isNull);
    });

    testWidgets('寫入權限看帳本不看行程角色：viewer 但帳本說能寫就可以改', (tester) async {
      await tester.pumpWidget(buildApp(role: 'viewer', ledgerCanWrite: true));
      await showCurrencySection(tester);

      expect(usableRow(tester, 'JPY').onChanged, isNotNull);
    });

    testWidgets('離線時停用並說明需要連線', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      ProviderScope.containerOf(
        tester.element(find.byType(EditTripScreen)),
      ).read(deviceOnlineProvider.notifier).set(false);
      await showCurrencySection(tester);

      expect(
        inCurrencySection(find.text('幣別設定需要連線，恢復連線後才能修改。')),
        findsOneWidget,
      );
      expect(usableRow(tester, 'JPY').onChanged, isNull);
      expect(homeField(tester).onChanged, isNull);
    });
  });
}
