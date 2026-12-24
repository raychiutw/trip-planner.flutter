import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/adaptive.dart' show AppKeyboardDismissRegion;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/features/trips/create/create_trip_screen.dart';
import 'package:tripline/models/destination_input.dart';
import 'package:tripline/features/trips/create/create_trip_controller.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_form.dart';

class _MockTripRepo extends Mock implements TripRepository {}

class _MockPoiRepo extends Mock implements PoiRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

const _currencies = [
  CurrencyOption(code: 'TWD', name: '新台幣', decimals: 0, countries: ['TW']),
  CurrencyOption(code: 'JPY', name: '日圓', decimals: 0, countries: ['JP']),
  CurrencyOption(code: 'KRW', name: '韓元', decimals: 0, countries: ['KR']),
  CurrencyOption(code: 'USD', name: '美元', decimals: 2, countries: ['US']),
];

ExpenseSettings _settingsFrom(String tripId, Map<String, Object?> patch) =>
    ExpenseSettings(
      tripId: tripId,
      homeCurrency: patch['homeCurrency'] as String? ?? 'TWD',
      travelCurrencies: (patch['travelCurrencies'] as List<String>?) ?? [],
      settlementCurrency: null,
      rates: const {},
      version: 1,
    );

const _tokyo = PoiSearchResult(
  placeId: 'p1',
  name: '東京',
  lat: 35.68,
  lng: 139.76,
  country: 'JP',
);

void main() {
  setUpAll(() {
    registerFallbackValue(<DestinationInput>[]);
    registerFallbackValue(<String, Object?>{});
  });

  late _MockTripRepo tripRepo;
  late _MockPoiRepo poiRepo;
  late _MockAuthRepo authRepo;
  late _MockExpenseRepo expenseRepo;

  setUp(() {
    tripRepo = _MockTripRepo();
    poiRepo = _MockPoiRepo();
    authRepo = _MockAuthRepo();
    expenseRepo = _MockExpenseRepo();
    when(
      () => expenseRepo.fetchCurrencies(),
    ).thenAnswer((_) async => _currencies);
    when(() => expenseRepo.updateSettings(any(), any())).thenAnswer(
      (i) async => _settingsFrom(
        i.positionalArguments[0] as String,
        i.positionalArguments[1] as Map<String, Object?>,
      ),
    );
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        region: any(named: 'region'),
      ),
    ).thenAnswer((_) async => const [_tokyo]);
  });

  Widget buildApp({Future<bool> Function()? beforeExit}) {
    final router = GoRouter(
      initialLocation: '/new-trip',
      routes: [
        GoRoute(
          path: '/new-trip',
          builder: (_, _) => const CreateTripScreen(),
          onExit: (_, _) async =>
              beforeExit == null ? true : await beforeExit(),
        ),
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) =>
              Scaffold(body: Text('TRIP ${s.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    return ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(tripRepo),
        poiRepositoryProvider.overrideWithValue(poiRepo),
        authRepositoryProvider.overrideWithValue(authRepo),
        expenseRepositoryProvider.overrideWithValue(expenseRepo),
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
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  Future<void> searchPlace(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Future<void> addPlace(WidgetTester tester, String text, String id) async {
    await openStep(tester, 'create-destinations');
    await searchPlace(tester, text);
    await tester.tap(find.byKey(ValueKey('poi-result-$id')));
    await tester.pumpAndSettle();
    await back(tester);
  }

  Future<void> addHotPlace(WidgetTester tester, String name) async {
    await openStep(tester, 'create-destinations');
    final row = find.byKey(ValueKey('dest-hot-$name'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await back(tester);
  }

  Future<void> chooseFlexible(WidgetTester tester) async {
    final option = find.text('大概時間');
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  Future<void> completeBasics(WidgetTester tester) async {
    await addPlace(tester, '東京', 'p1');
    await chooseFlexible(tester);
  }

  TpToolbarConfirmButton submitButton(WidgetTester tester) =>
      tester.widget<TpToolbarConfirmButton>(
        find.byKey(const ValueKey('create-submit')),
      );

  TpFormRow row(WidgetTester tester, String key) =>
      tester.widget<TpFormRow>(find.byKey(ValueKey(key)));

  bool dateEnabled(WidgetTester tester, String key) =>
      tester.widget<TextButton>(find.byKey(ValueKey(key))).enabled;

  Future<void> pickDay(WidgetTester tester, String key, String day) async {
    final field = find.byKey(ValueKey(key));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    final picker = find.byType(CalendarDatePicker);
    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();
    if (day == 'next') {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.descendant(
        of: picker,
        matching: find.text(day == 'next' ? '1' : day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
  }

  testWidgets('日期在欄位下方展開；結束日上限不超過開始日 + 29 天（30 天上限）', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await pickDay(tester, 'create-date-start', 'next');
    expect(find.byType(CalendarDatePicker), findsNothing);

    await tester.tap(find.byKey(const ValueKey('create-date-end')));
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(DateUtils.dateOnly(picker.firstDate).day, 1);
    expect(picker.lastDate, DateUtils.addDaysToDate(picker.firstDate, 29));
    expect(find.byKey(const ValueKey('app-date-picker')), findsNothing);
  });

  testWidgets('目的地空 → ✓「建立」變灰且留在原位，補齊後可按', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final submit = find.byKey(const ValueKey('create-submit'));
    final place = tester.getRect(submit);
    expect(submitButton(tester).onPressed, isNull);
    expect(find.bySemanticsLabel('建立'), findsOneWidget);
    expect(find.bySemanticsLabel('取消'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    expect(find.text('建立'), findsNothing);

    await completeBasics(tester);
    expect(submitButton(tester).onPressed, isNotNull);
    expect(tester.getRect(submit), place);
    handle.dispose();
  });

  testWidgets('首屏只有必要欄位與選填的名稱、更多需求；選了目的地才出現國家與幣別', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(row(tester, 'create-destinations').value, '選擇');
    expect(find.text('行程名稱（可不填）'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-countries')), findsNothing);
    expect(find.byKey(const ValueKey('create-currencies')), findsNothing);
    expect(find.byKey(const ValueKey('ai-authorize-card')), findsNothing);

    await completeBasics(tester);

    expect(row(tester, 'create-destinations').value, '東京');
    expect(row(tester, 'create-countries').value, '日本');
    expect(row(tester, 'create-currencies').value, 'JPY');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('create-desc')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('create-desc')), findsOneWidget);
  });

  testWidgets('目的地在同一個視窗推入：搜尋結果打勾，回來後顯示在欄位上', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openStep(tester, 'create-destinations');
    expect(find.text('已選'), findsNothing);
    await searchPlace(tester, '東京');
    final result = find.byKey(const ValueKey('poi-result-p1'));
    await tester.tap(result);
    await tester.pumpAndSettle();

    expect(tester.widget<TpFormCheckRow>(result).checked, isTrue);
    expect(find.byKey(const ValueKey('dest-0-東京')), findsOneWidget);

    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(tester.widget<TpFormCheckRow>(result).checked, isFalse);
    expect(find.byKey(const ValueKey('dest-0-東京')), findsNothing);
  });

  testWidgets('選過的搜尋結果進最近搜尋，離開這一步再回來還在', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await addPlace(tester, '東京', 'p1');
    await openStep(tester, 'create-destinations');

    expect(find.byKey(const ValueKey('dest-recent-dests')), findsOneWidget);
    expect(find.byKey(const ValueKey('dest-recent-東京')), findsOneWidget);
  });

  testWidgets('大概時間：月份用選單挑，天數用加減，到上下限就停用', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await chooseFlexible(tester);
    final now = DateTime.now();
    String label(DateTime m) => '${m.year} 年 ${m.month} 月';
    final next = DateTime(now.year, now.month + 1);
    final month = find.byKey(const ValueKey('create-flex-month'));
    expect(
      find.descendant(of: month, matching: find.text(label(now))),
      findsOneWidget,
    );

    await tester.tap(month);
    await tester.pumpAndSettle();
    expect(find.text('出發月份'), findsOneWidget);
    await tester.tap(find.text(label(next)));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: month, matching: find.text(label(next))),
      findsOneWidget,
    );

    final minus = find.byKey(const ValueKey('create-flex-minus'));
    for (var i = 0; i < 4; i++) {
      await tester.tap(minus);
      await tester.pump();
    }
    expect(find.text('1 天'), findsOneWidget);
    expect(tester.widget<IconButton>(minus).onPressed, isNull);
  });

  testWidgets('旅伴列說明建立後再邀請', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final companions = find.byKey(const ValueKey('create-companions'));
    await tester.scrollUntilVisible(
      companions,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(row(tester, 'create-companions').label, '旅伴');
    expect(row(tester, 'create-companions').value, '建立後再邀請');
    expect(row(tester, 'create-companions').onTap, isNull);
  });

  testWidgets('每地天數寫出已分配幾天，不能減到負數', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await completeBasics(tester);
    await addHotPlace(tester, '京都');
    expect(find.text('已分配 2 / 5 天'), findsOneWidget);

    await tester.tap(find.byTooltip('增加東京天數'));
    await tester.pumpAndSettle();
    expect(find.text('已分配 3 / 5 天'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('減少東京天數'));
      await tester.pumpAndSettle();
    }
    expect(find.text('已分配 1 / 5 天'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('減少東京天數'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('新增送出中暫停日期編輯並宣告進度', (tester) async {
    final pending =
        Completer<
          ({String tripId, int daysCreated, int destinationsCreated})
        >();
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) => pending.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await completeBasics(tester);
    final count = find.byKey(const ValueKey('create-flex-count'));
    await tester.ensureVisible(count);
    expect(tester.widget<Text>(count).data, '5 天');

    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('create-flex-plus')));
    await tester.tap(find.byKey(const ValueKey('create-flex-plus')));
    await tester.pump();

    expect(tester.widget<Text>(count).data, '5 天');
    final progress = tester.getSemantics(find.bySemanticsLabel('建立中'));
    expect(progress.flagsCollection.isLiveRegion, isTrue);
    expect(submitButton(tester).busy, isTrue);

    pending.complete((
      tripId: 'accepted-trip',
      daysCreated: 5,
      destinationsCreated: 1,
    ));
    await tester.pumpAndSettle();
    expect(find.text('TRIP accepted-trip'), findsOneWidget);
  });

  testWidgets('新增失敗保留完整草稿，送出期間停用輸入並可原樣重試', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pending =
        Completer<
          ({String tripId, int daysCreated, int destinationsCreated})
        >();
    final requests = <Map<Symbol, dynamic>>[];
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((invocation) {
      requests.add(invocation.namedArguments);
      return requests.length == 1
          ? pending.future
          : Future.value((
              tripId: 'retry-trip',
              daysCreated: 6,
              destinationsCreated: 2,
            ));
    });
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await completeBasics(tester);
    await addHotPlace(tester, '京都');
    await tester.enterText(find.byKey(const ValueKey('create-name')), ' 關西慢遊 ');
    await tester.tap(find.byKey(const ValueKey('create-flex-plus')));
    await tester.pump();
    await tester.tap(find.byTooltip('增加東京天數'));
    final description = find.byKey(const ValueKey('create-desc'));
    await tester.enterText(description, '拉麵與二手書店');
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();

    expect(tester.widget<TextField>(description).enabled, isFalse);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('create-name')))
          .enabled,
      isFalse,
    );
    for (final key in [
      'create-destinations',
      'create-countries',
      'create-currencies',
    ]) {
      expect(row(tester, key).onTap, isNull, reason: key);
    }
    await tester.tap(find.byTooltip('取消'));
    await tester.pump();
    expect(find.text('捨棄變更'), findsNothing);
    expect(find.byType(CreateTripScreen), findsOneWidget);
    expect(requests, hasLength(1));
    expect(requests.single[#name], '關西慢遊');
    expect(requests.single[#description], '拉麵與二手書店');
    expect(
      (requests.single[#destinations] as List<DestinationInput>).first.dayQuota,
      2,
    );

    pending.completeError(
      const ApiError(status: 409, code: 'CONFLICT', message: 'conflict'),
    );
    await tester.pumpAndSettle();
    expect(find.text('行程新增衝突，請再試一次'), findsOneWidget);
    expect(submitButton(tester).busy, isFalse);
    expect(tester.widget<TextField>(description).controller!.text, '拉麵與二手書店');
    expect(tester.widget<TextField>(description).enabled, isTrue);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '6 天',
    );
    expect(row(tester, 'create-destinations').value, '東京、京都');
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.last, requests.first);
    expect(find.text('TRIP retry-trip'), findsOneWidget);
  });

  testWidgets('目的地可拖曳排序；固定日期送出中停用日期與所有下一步', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pending =
        Completer<
          ({String tripId, int daysCreated, int destinationsCreated})
        >();
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await addPlace(tester, '東京', 'p1');
    await addHotPlace(tester, '京都');
    await openStep(tester, 'create-destinations');
    Future<void> moveFirstAfterSecond(
      String firstName,
      String secondName,
    ) async {
      final firstRow = find.byKey(ValueKey('dest-0-$firstName'));
      final secondRow = find.byKey(ValueKey('dest-1-$secondName'));
      final gesture = await tester.startGesture(tester.getCenter(firstRow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump();
      await gesture.moveTo(
        tester.getBottomLeft(secondRow) + const Offset(200, 40),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await moveFirstAfterSecond('東京', '京都');
    expect(find.byKey(const ValueKey('dest-0-京都')), findsOneWidget);
    await moveFirstAfterSecond('京都', '東京');
    expect(find.byKey(const ValueKey('dest-0-東京')), findsOneWidget);
    await back(tester);
    expect(row(tester, 'create-destinations').value, '東京、京都');
    await pickDay(tester, 'create-date-start', 'next');
    await pickDay(tester, 'create-date-end', '5');
    expect(find.text('共 5 天'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();
    for (final key in ['create-date-start', 'create-date-end']) {
      expect(dateEnabled(tester, key), isFalse, reason: key);
    }
    expect(row(tester, 'create-destinations').onTap, isNull);
    await tester.tap(find.text('大概時間'));
    await tester.pump();
    expect(find.byKey(const ValueKey('create-flex-count')), findsNothing);
    pending.complete((
      tripId: 'fixed-trip',
      daysCreated: 1,
      destinationsCreated: 2,
    ));
    await tester.pumpAndSettle();
    expect(find.text('TRIP fixed-trip'), findsOneWidget);
  });

  testWidgets('一般新增失敗保留草稿並能從錯誤區重試', (tester) async {
    final requests = <Map<Symbol, dynamic>>[];
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((invocation) async {
      requests.add(invocation.namedArguments);
      if (requests.length == 1) throw Exception('offline');
      return (tripId: 'recovered-trip', daysCreated: 5, destinationsCreated: 1);
    });
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await completeBasics(tester);
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pumpAndSettle();
    expect(find.text('新增失敗，請稍後再試'), findsOneWidget);
    expect(row(tester, 'create-destinations').value, '東京');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('create-flex-count')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '5 天',
    );
    await tester.scrollUntilVisible(
      find.text('重試'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.last, requests.first);
    expect(find.text('TRIP recovered-trip'), findsOneWidget);
  });

  for (final (label, error, message) in [
    (
      '行程數已達上限',
      const ApiError(
        status: 400,
        code: 'DATA_VALIDATION',
        message: '資料格式不正確',
        detail: '行程數已達上限（1000）',
      ),
      '行程數已達上限（1000）',
    ),
    (
      '限流',
      const ApiError(status: 429, code: 'SYS_RATE_LIMIT', message: '操作太頻繁，請稍等'),
      '操作太頻繁，請稍等',
    ),
  ]) {
    testWidgets('新增被$label擋下時顯示原因而非通用失敗訊息', (tester) async {
      when(
        () => tripRepo.createTrip(
          name: any(named: 'name'),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          description: any(named: 'description'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          destinations: any(named: 'destinations'),
        ),
      ).thenThrow(error);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);
      await tester.tap(find.byKey(const ValueKey('create-submit')));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.text('新增失敗，請稍後再試'), findsNothing);
    });
  }

  for (final fail in [false, true]) {
    testWidgets('離開新增頁後晚到的${fail ? '失敗' : '成功'}不影響目前頁面', (tester) async {
      final pending =
          Completer<
            ({String tripId, int daysCreated, int destinationsCreated})
          >();
      when(
        () => tripRepo.createTrip(
          name: any(named: 'name'),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          description: any(named: 'description'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer((_) => pending.future);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);
      final router = GoRouter.of(tester.element(find.byType(CreateTripScreen)));
      await tester.tap(find.byKey(const ValueKey('create-submit')));
      await tester.pump();
      router.go('/trips/elsewhere');
      await tester.pumpAndSettle();
      expect(find.byType(CreateTripScreen), findsNothing);
      if (fail) {
        pending.completeError(Exception('offline'));
      } else {
        pending.complete((
          tripId: 'late-trip',
          daysCreated: 5,
          destinationsCreated: 1,
        ));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('TRIP elsewhere'), findsOneWidget);
      expect(find.text('TRIP late-trip'), findsNothing);
      expect(find.text('新增失敗，請稍後再試'), findsNothing);
    });
  }

  testWidgets('連點只新增一次，成功等待離頁時不能把新輸入變成第二筆行程', (tester) async {
    final pending =
        Completer<
          ({String tripId, int daysCreated, int destinationsCreated})
        >();
    final exit = Completer<bool>();
    var requests = 0;
    var exits = 0;
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) {
      requests++;
      return pending.future;
    });
    await tester.pumpWidget(
      buildApp(
        beforeExit: () {
          exits++;
          return exit.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    await completeBasics(tester);
    final submit = find.byKey(const ValueKey('create-submit'));
    await tester.tap(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(requests, 1);
    pending.complete((
      tripId: 'only-trip',
      daysCreated: 5,
      destinationsCreated: 1,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(exits, 1);
    expect(find.byType(CreateTripScreen), findsOneWidget);
    final plus = find.byKey(const ValueKey('create-flex-plus'));
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '5 天',
    );
    await tester.tap(submit);
    await tester.pump();
    expect(requests, 1);
    exit.complete(true);
    await tester.pumpAndSettle();
    expect(exits, 1);
    expect(find.text('TRIP only-trip'), findsOneWidget);
  });

  testWidgets('加目的地 + 彈性日期 → 送出呼叫 createTrip + 導頁', (tester) async {
    when(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer(
      (_) async => (tripId: 'tokyo-x', daysCreated: 5, destinationsCreated: 1),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // 加目的地並切到自動有效的彈性日期
    await completeBasics(tester);

    // 送出(捲到底確保可點)
    await tester.ensureVisible(find.byKey(const ValueKey('create-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pumpAndSettle();

    verify(
      () => tripRepo.createTrip(
        name: '東京',
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        countries: 'JP',
        destinationCountries: 'JP',
        destinations: any(named: 'destinations'),
      ),
    ).called(1);
    expect(find.text('TRIP tokyo-x'), findsOneWidget); // 已導去新行程
  });

  group('國家（#1838）', () {
    const naoshima = PoiSearchResult(
      placeId: 'p2',
      name: '直島',
      lat: 34.46,
      lng: 133.99,
    );

    void stubCreate() {
      when(
        () => tripRepo.createTrip(
          name: any(named: 'name'),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          description: any(named: 'description'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer(
        (_) async => (tripId: 't-new', daysCreated: 5, destinationsCreated: 1),
      );
    }

    List<Object?> sentCountries() => verify(
      () => tripRepo.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: captureAny(named: 'countries'),
        destinationCountries: captureAny(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).captured;

    Future<void> submit(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('create-submit')));
      await tester.pumpAndSettle();
    }

    Future<void> tapInCountryStep(WidgetTester tester, Finder f) async {
      await openStep(tester, 'create-countries');
      final target = find.descendant(
        of: find.byKey(const ValueKey('trip-country-section')),
        matching: f,
      );
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
      await back(tester);
    }

    testWidgets('國家從目的地帶入並送出', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);
      await openStep(tester, 'create-countries');

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('trip-country-section')),
          matching: find.text('依目的地帶入'),
        ),
        findsOneWidget,
      );
      await back(tester);
      await submit(tester);
      expect(sentCountries(), ['JP', 'JP']);
    });

    testWidgets('抓不到國家：提示從常去國家挑，不補 JP', (tester) async {
      stubCreate();
      when(
        () => poiRepo.searchPois(
          q: any(named: 'q'),
          region: any(named: 'region'),
        ),
      ).thenAnswer((_) async => const [naoshima]);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await addPlace(tester, '直島', 'p2');
      await chooseFlexible(tester);

      expect(find.textContaining('抓不到目的地所在的國家'), findsOneWidget);
      await submit(tester);
      expect(sentCountries(), [null, null]);
    });

    testWidgets('抓不到國家時從常去國家挑一個', (tester) async {
      stubCreate();
      when(
        () => poiRepo.searchPois(
          q: any(named: 'q'),
          region: any(named: 'region'),
        ),
      ).thenAnswer((_) async => const [naoshima]);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await addPlace(tester, '直島', 'p2');
      await chooseFlexible(tester);

      await tapInCountryStep(tester, find.text('日本'));
      await submit(tester);
      expect(sentCountries(), ['JP', null]);
    });

    testWidgets('移除帶入的國家、再從常去國家加別的', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      await tapInCountryStep(tester, find.byTooltip('移除國家：日本'));
      await tapInCountryStep(tester, find.text('泰國'));
      await submit(tester);
      expect(sentCountries(), ['TH', null]);
    });

    testWidgets('熱門目的地帶有國家', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await addHotPlace(tester, '首爾');
      await chooseFlexible(tester);
      await submit(tester);
      expect(sentCountries(), ['KR', 'KR']);
    });
  });

  group('幣別（#1854）', () {
    void stubCreate() {
      when(
        () => tripRepo.createTrip(
          name: any(named: 'name'),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          description: any(named: 'description'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer(
        (_) async => (tripId: 't-new', daysCreated: 5, destinationsCreated: 1),
      );
    }

    Finder inCurrencySection(Finder f) => find.descendant(
      of: find.byKey(const ValueKey('trip-currency-section')),
      matching: f,
    );

    Future<void> submit(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('create-submit')));
      await tester.pumpAndSettle();
    }

    testWidgets('旅行幣別依國家建議，新增行程後寫入分帳設定', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      expect(row(tester, 'create-currencies').value, 'JPY');
      await openStep(tester, 'create-currencies');
      final jpy = tester.widget<TpFormCheckRow>(
        find.byKey(const ValueKey('trip-currency-row-JPY')),
      );
      expect(jpy.checked, isTrue);
      expect(jpy.subtitle, '依國家建議');
      await back(tester);

      await submit(tester);
      verify(
        () => expenseRepo.updateSettings('t-new', {
          'expectedVersion': 0,
          'travelCurrencies': ['JPY'],
        }),
      ).called(1);
      expect(find.text('TRIP t-new'), findsOneWidget);
    });

    testWidgets('自己挑日本時旅行幣別帶入 JPY', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CreateTripScreen)),
      );
      container
          .read(createTripControllerProvider.notifier)
          .addDestination(const DestinationInput(name: '某個地方'));
      await tester.pumpAndSettle();
      expect(row(tester, 'create-currencies').value, 'TWD');

      container.read(createTripControllerProvider.notifier).addCountry('JP');
      await tester.pumpAndSettle();
      expect(row(tester, 'create-currencies').value, 'JPY');
    });

    testWidgets('自己加一個旅行幣別後送出', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      await openStep(tester, 'create-currencies');
      final usd = find.byKey(const ValueKey('trip-currency-row-USD'));
      await tester.ensureVisible(usd);
      await tester.tap(usd);
      await tester.pumpAndSettle();
      await back(tester);
      expect(row(tester, 'create-currencies').value, 'JPY、USD');

      await submit(tester);
      verify(
        () => expenseRepo.updateSettings('t-new', {
          'expectedVersion': 0,
          'travelCurrencies': ['JPY', 'USD'],
        }),
      ).called(1);
    });

    testWidgets('幣別沒存到仍完成新增，並持續提示到編輯行程再設定', (tester) async {
      stubCreate();
      when(
        () => expenseRepo.updateSettings(any(), any()),
      ).thenThrow(Exception('offline'));
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      await submit(tester);
      expect(find.text('TRIP t-new'), findsOneWidget);
      expect(find.text('行程已建立，但幣別沒有存到。請到「編輯行程」再設定一次。'), findsOneWidget);
    });

    testWidgets('離線時幣別區塊停用並說明需要連線', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CreateTripScreen)),
      );
      container.read(deviceOnlineProvider.notifier).set(false);
      await completeBasics(tester);
      await openStep(tester, 'create-currencies');

      expect(
        inCurrencySection(find.text('幣別設定需要連線，恢復連線後才能修改。')),
        findsOneWidget,
      );
      final jpy = tester.widget<TpFormCheckRow>(
        find.byKey(const ValueKey('trip-currency-row-JPY')),
      );
      expect(jpy.onChanged, isNull);
    });
  });
}
