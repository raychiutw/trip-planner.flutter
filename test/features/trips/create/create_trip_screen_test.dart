import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSearchTextField;
import 'package:tripline/ui/tp_chip.dart';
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
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_settings_group.dart';
import 'package:tripline/ui/tp_button.dart';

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

  testWidgets('純圖示的搜尋與天數 stepper 有 tooltip', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byTooltip('搜尋地點'), findsOneWidget);
  });

  Future<void> completeBasics(WidgetTester tester) async {
    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '東京');
    await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poi-result-p1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('大概時間'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('大概時間'));
    await tester.pumpAndSettle();
  }

  testWidgets('結束日期選擇器上限不超過開始日 + 29 天（30 天上限）', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('固定日期'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('固定日期'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('create-date-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('create-date-end')));
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.lastDate.difference(picker.firstDate).inDays, 29);
  });

  testWidgets('目的地空 → 送出鈕 disabled', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final btn = tester.widget<TpToolbarTextButton>(
      find.byKey(const ValueKey('create-submit')),
    );
    expect(btn.onPressed, isNull);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('新增'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-back')), findsNothing);
  });

  testWidgets('首屏只顯示必要欄位，資料有效後才揭露選填設定', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('create-next-step-hint')), findsOneWidget);
    expect(find.text('先選好目的地與日期，接著可補充偏好。'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-more-needs')), findsNothing);
    expect(find.byKey(const ValueKey('ai-authorize-card')), findsNothing);

    await completeBasics(tester);

    expect(find.byKey(const ValueKey('create-next-step-hint')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('create-more-needs')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('create-more-needs')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-more-needs')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-more-needs')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-desc')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-authorize-card')), findsNothing);
  });

  testWidgets('POI 搜尋 → 點結果 → 加入目的地', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '東京');
    await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poi-result-p1')));
    await tester.pumpAndSettle();

    // 已加入目的地清單(「至少選 1 個」提示消失)
    expect(find.text('至少選 1 個目的地'), findsNothing);
    expect(find.text('東京'), findsWidgets);
  });

  testWidgets('POI 搜尋 → 點結果 → 出現在最近搜尋 chips', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '東京');
    await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poi-result-p1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dest-recent-dests')), findsOneWidget);
    expect(find.byKey(const ValueKey('dest-recent-東京')), findsOneWidget);
  });

  testWidgets('切到彈性模式 → 顯示天數 stepper', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('大概時間'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('大概時間'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-flex-count')), findsOneWidget);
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
    expect(tester.widget<Text>(count).data, '5');

    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('create-flex-plus')));
    await tester.tap(find.byKey(const ValueKey('create-flex-plus')));
    await tester.pump();

    expect(tester.widget<Text>(count).data, '5');
    final progress = find.text('新增中…');
    expect(progress, findsOneWidget);
    expect(
      find.ancestor(
        of: progress,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.liveRegion == true,
        ),
      ),
      findsWidgets,
    );
    expect(
      tester
          .widget<TpToolbarTextButton>(
            find.byKey(const ValueKey('create-submit')),
          )
          .onPressed,
      isNull,
    );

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
    await tester.tap(find.widgetWithText(TpChip, '京都'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-flex-plus')));
    await tester.pump();
    await tester.tap(find.byIcon(CupertinoIcons.add_circled).at(1));
    await tester.tap(find.byKey(const ValueKey('create-more-needs')));
    await tester.pumpAndSettle();
    final description = find.byKey(const ValueKey('create-desc'));
    await tester.enterText(description, '拉麵與二手書店');
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();

    expect(tester.widget<TextField>(description).enabled, isFalse);
    expect(
      tester
          .widget<CupertinoSearchTextField>(
            find.byKey(const ValueKey('dest-poi-search')),
          )
          .enabled,
      isFalse,
    );
    expect(
      tester.widget<TpChip>(find.widgetWithText(TpChip, '京都')).onPressed,
      isNull,
    );
    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(find.text('捨棄未儲存的變更？'), findsNothing);
    expect(requests, hasLength(1));
    expect(requests.single[#name], '東京、京都');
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
    expect(find.text('新增中…'), findsNothing);
    expect(tester.widget<TextField>(description).controller!.text, '拉麵與二手書店');
    expect(tester.widget<TextField>(description).enabled, isTrue);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '6',
    );
    expect(find.byKey(const ValueKey('dest-0-東京')), findsOneWidget);
    expect(find.byKey(const ValueKey('dest-1-京都')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.last, requests.first);
    expect(find.text('TRIP retry-trip'), findsOneWidget);
  });

  testWidgets('固定日期新增中停用日期與目的地，晚到搜尋結果不能加入', (tester) async {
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
    await completeBasics(tester);
    await tester.tap(find.widgetWithText(TpChip, '京都'));
    await tester.pumpAndSettle();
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
    await tester.scrollUntilVisible(
      find.text('固定日期'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('固定日期'));
    await tester.pumpAndSettle();
    for (final key in ['create-date-start', 'create-date-end']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('完成'));
      await tester.pumpAndSettle();
    }
    final search = Completer<List<PoiSearchResult>>();
    when(
      () => poiRepo.searchPois(q: '首爾', region: '全部地區'),
    ).thenAnswer((_) => search.future);
    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '首爾');
    await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('create-submit')));
    await tester.pump();
    search.complete(const [
      PoiSearchResult(placeId: 'seoul', name: '首爾', lat: 37.5, lng: 127),
    ]);
    await tester.pumpAndSettle();
    for (final key in ['create-date-start', 'create-date-end']) {
      expect(
        tester.widget<TpButton>(find.byKey(ValueKey(key))).onPressed,
        isNull,
      );
    }
    await tester.scrollUntilVisible(
      find.text('大概時間'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('大概時間'));
    await tester.pump();
    expect(find.byKey(const ValueKey('create-flex-count')), findsNothing);
    expect(
      tester
          .widget<TpChip>(find.byKey(const ValueKey('dest-recent-東京')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<ListTile>(find.byKey(const ValueKey('poi-result-seoul')))
          .onTap,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('dest-poi-search-btn')))
          .onPressed,
      isNull,
    );
    final first = find.byKey(const ValueKey('dest-0-東京'));
    expect(
      tester
          .widget<IconButton>(
            find.descendant(of: first, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNull,
    );
    // 與可編輯狀態相同的長按排序手勢，送出期間不得改變順序。
    await moveFirstAfterSecond('東京', '京都');
    expect(find.byKey(const ValueKey('dest-0-東京')), findsOneWidget);
    expect(find.byKey(const ValueKey('dest-1-京都')), findsOneWidget);
    expect(find.byKey(const ValueKey('dest-2-首爾')), findsNothing);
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
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dest-0-東京')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('dest-0-東京')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('create-flex-count')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '5',
    );
    await tester.tap(find.widgetWithText(TextButton, '重試'));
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
    await tester.pumpAndSettle();
    expect(exits, 1);
    expect(find.byType(CreateTripScreen), findsOneWidget);
    final plus = find.byKey(const ValueKey('create-flex-plus'));
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('create-flex-count'))).data,
      '5',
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

    Future<void> revealCountrySection(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('trip-country-section')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapInCountrySection(WidgetTester tester, Finder f) async {
      await revealCountrySection(tester);
      final target = find.descendant(
        of: find.byKey(const ValueKey('trip-country-section')),
        matching: f,
      );
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    testWidgets('國家從目的地帶入並送出', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);
      await revealCountrySection(tester);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('trip-country-section')),
          matching: find.text('依目的地帶入'),
        ),
        findsOneWidget,
      );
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
      await tester.enterText(
        find.byKey(const ValueKey('dest-poi-search')),
        '直島',
      );
      await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('poi-result-p2')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('大概時間'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('大概時間'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('大概時間'));
      await tester.pumpAndSettle();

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
      await tester.enterText(
        find.byKey(const ValueKey('dest-poi-search')),
        '直島',
      );
      await tester.tap(find.byKey(const ValueKey('dest-poi-search-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('poi-result-p2')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('大概時間'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('大概時間'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('大概時間'));
      await tester.pumpAndSettle();

      await tapInCountrySection(tester, find.text('日本'));
      await submit(tester);
      expect(sentCountries(), ['JP', null]);
    });

    testWidgets('移除帶入的國家、再從常去國家加別的', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      await tapInCountrySection(tester, find.byTooltip('移除國家：日本'));
      await tapInCountrySection(tester, find.text('泰國'));
      await submit(tester);
      expect(sentCountries(), ['TH', null]);
    });

    testWidgets('熱門目的地帶有國家', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TpChip, '首爾'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('大概時間'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('大概時間'));
      await tester.pumpAndSettle();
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

      expect(inCurrencySection(find.text('日圓 JPY')), findsOneWidget);
      expect(inCurrencySection(find.text('依國家建議')), findsOneWidget);
      expect(inCurrencySection(find.text('新台幣 TWD')), findsOneWidget);

      await submit(tester);
      verify(
        () => expenseRepo.updateSettings('t-new', {
          'expectedVersion': 0,
          'travelCurrencies': ['JPY'],
        }),
      ).called(1);
      expect(find.text('TRIP t-new'), findsOneWidget);
    });

    testWidgets('自己加一個旅行幣別後送出', (tester) async {
      stubCreate();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await completeBasics(tester);

      final add = inCurrencySection(find.text('新增幣別'));
      await tester.scrollUntilVisible(
        add,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('美元 USD'));
      await tester.pumpAndSettle();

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

      expect(
        inCurrencySection(find.text('幣別設定需要連線，恢復連線後才能修改。')),
        findsOneWidget,
      );
      final add = tester.widget<TpSettingsRow>(
        find.byKey(const ValueKey('trip-currency-add')),
      );
      expect(add.onTap, isNull);
    });
  });
}
