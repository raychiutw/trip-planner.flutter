import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/trips/health/trip_health_screen.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_health.dart';
import 'package:tripline/models/trip_poi_health.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_chip.dart';
import 'package:tripline/ui/tp_settings_group.dart';
import 'package:tripline/ui/tp_tag.dart';

class MockTripRepository extends Mock implements TripRepository {}

void main() {
  late MockTripRepository repository;

  const trip = Trip(id: 'trip-1', name: 'okinawa-trip', title: '沖繩家族旅行');
  const nonEmptyDays = [
    TripDay(
      id: 1,
      dayNum: 1,
      version: 0,
      timeline: [
        TimelineEntry(id: 101, sortOrder: 0, title: '首里城', version: 1),
      ],
    ),
  ];
  const noPoiIssues = TripPoiHealthReport(version: 1, closed: 0, missing: 0);

  Future<void> pumpScreen(
    WidgetTester tester, {
    String tripId = 'trip-1',
    ThemeData? theme,
    TextScaler textScaler = TextScaler.noScaling,
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [tripRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          theme: theme ?? AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: textScaler),
            child: child!,
          ),
          home: TripHealthScreen(
            key: const ValueKey('trip-health-screen'),
            tripId: tripId,
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> pumpScreenWithRouter(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/health',
      routes: [
        GoRoute(
          path: '/health',
          builder: (context, state) => const TripHealthScreen(tripId: 'trip-1'),
        ),
        GoRoute(
          path: '/bot',
          builder: (context, state) => const Scaffold(body: Text('bot page')),
        ),
        GoRoute(
          path: '/trips/:tripId',
          builder: (context, state) => Scaffold(
            body: Text(
              'trip ${state.pathParameters['tripId']} day ${state.uri.queryParameters['day']}',
            ),
          ),
        ),
        GoRoute(
          path: '/trips/:tripId/entries/:entryId/edit',
          builder: (context, state) => Scaffold(
            body: Text(
              'edit ${state.pathParameters['tripId']} ${state.pathParameters['entryId']}',
            ),
          ),
        ),
        GoRoute(
          path: '/trips/:tripId/entries/:entryId/pois',
          builder: (context, state) => Scaffold(
            body: Text(
              'pois ${state.pathParameters['tripId']} ${state.pathParameters['entryId']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [tripRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = MockTripRepository();
    when(() => repository.fetchTrip('trip-1')).thenAnswer((_) async => trip);
    when(
      () => repository.fetchDays('trip-1'),
    ).thenAnswer((_) async => nonEmptyDays);
    when(
      () => repository.fetchHealthReport('trip-1'),
    ).thenAnswer((_) async => null);
    when(
      () => repository.fetchPoiHealth('trip-1'),
    ).thenAnswer((_) async => noPoiIssues);
    when(repository.watchMyTrips).thenAnswer(
      (_) => Stream.value(const [
        TripSummary(tripId: 'trip-1', name: 'okinawa-trip', role: 'owner'),
      ]),
    );
  });

  testWidgets('顯示 completed report findings 與 POI health 摘要', (tester) async {
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-07-09T10:00:00Z',
        findings: [
          TripHealthFinding(
            severity: TripHealthSeverity.high,
            title: 'Day 1 時間太滿',
            description: '上午行程間隔過短。',
            dimension: TripHealthDimension.timing,
            suggestion: '刪減一個停留點。',
            actionTarget: TripHealthActionTarget(day: 1, entryId: 101),
          ),
        ],
        completedAt: '2026-07-09T10:01:00Z',
      ),
    );
    when(() => repository.fetchPoiHealth('trip-1')).thenAnswer(
      (_) async => const TripPoiHealthReport(
        version: 2,
        closed: 1,
        missing: 0,
        items: [
          TripPoiHealthItem(
            poiId: 501,
            poiName: '已歇業餐廳',
            status: TripPoiHealthStatus.closed,
            reason: 'CLOSED_PERMANENTLY',
          ),
        ],
      ),
    );

    await pumpScreen(tester);

    expect(find.text('行程健檢'), findsOneWidget);
    expect(find.text('沖繩家族旅行'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-health-results')), findsOneWidget);
    expect(find.text('Day 1 時間太滿'), findsOneWidget);
    expect(find.textContaining('刪減一個停留點。'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-health-poi-card')), findsOneWidget);
    expect(find.text('已歇業餐廳'), findsOneWidget);
    expect(find.text('高優先'), findsOneWidget);
    expect(find.textContaining('共 1 項建議'), findsOneWidget);
    expect(find.byType(TpChip), findsNothing);
    expect(find.byType(TpTag), findsNothing);
    expect(find.byType(Card), findsOneWidget, reason: '只有請 Bot 處理是卡片');
  });

  const groupedReport = TripHealthReport(
    tripId: 'trip-1',
    userId: 'user-1',
    status: TripHealthStatus.completed,
    createdAt: '2026-07-09T10:00:00Z',
    findings: [
      TripHealthFinding(
        severity: TripHealthSeverity.low,
        title: '午餐尚未安排',
        description: '第二天沒有用餐停留點。',
        dimension: TripHealthDimension.meals,
      ),
      TripHealthFinding(
        severity: TripHealthSeverity.high,
        title: '第一天行程過滿',
        description: '10:00 到 21:00 之間沒有休息時間。',
        dimension: TripHealthDimension.distance,
        suggestion: '把其中一個景點移到第二天。',
        actionTarget: TripHealthActionTarget(day: 1),
      ),
      TripHealthFinding(
        severity: TripHealthSeverity.high,
        title: '轉車時間不足',
        description: '只有 5 分鐘。',
      ),
    ],
  );

  testWidgets('建議依嚴重度分組，同組在同一個分組清單、寬度一致', (tester) async {
    when(
      () => repository.fetchHealthReport('trip-1'),
    ).thenAnswer((_) async => groupedReport);
    await pumpScreen(tester);

    final high = find.byKey(const ValueKey('trip-health-group-high'));
    final low = find.byKey(const ValueKey('trip-health-group-low'));
    expect(
      find.byKey(const ValueKey('trip-health-group-medium')),
      findsNothing,
    );
    expect(tester.getTopLeft(high).dy, lessThan(tester.getTopLeft(low).dy));
    expect(
      find.descendant(of: high, matching: find.text('2 項')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: high, matching: find.text('轉車時間不足')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: high, matching: find.byType(TpGroupedSurface)),
      findsOneWidget,
    );
    expect(tester.getSize(low).width, tester.getSize(high).width);
    expect(find.text('移動'), findsOneWidget);
    expect(find.text('距離'), findsNothing);
  });

  testWidgets('點建議整列就會前往；沒有目的地的列不能點', (tester) async {
    when(
      () => repository.fetchHealthReport('trip-1'),
    ).thenAnswer((_) async => groupedReport);
    await pumpScreenWithRouter(tester);

    expect(
      find.ancestor(of: find.text('轉車時間不足'), matching: find.byType(InkWell)),
      findsNothing,
    );
    await tester.tap(find.text('10:00 到 21:00 之間沒有休息時間。'));
    await tester.pumpAndSettle();
    expect(find.text('trip trip-1 day 1'), findsOneWidget);
  });

  testWidgets('有報告時建議排在請 Bot 處理之前；沒有報告時接在空狀態後面', (tester) async {
    await pumpScreen(tester);
    double top(Finder f) => tester.getTopLeft(f).dy;
    final bot = find.byKey(const ValueKey('ask-bot-card'));
    expect(
      top(find.byKey(const ValueKey('trip-health-empty'))),
      lessThan(top(bot)),
    );

    when(
      () => repository.fetchHealthReport('trip-1'),
    ).thenAnswer((_) async => groupedReport);
    await tester.tap(find.byKey(const ValueKey('trip-health-refresh-button')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      bot,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      top(find.byKey(const ValueKey('trip-health-results'))),
      lessThan(top(bot)),
    );
  });

  testWidgets('窄螢幕、深色與最大文字下的建議不溢位', (tester) async {
    tester.view.physicalSize = const Size(320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(
      () => repository.fetchHealthReport('trip-1'),
    ).thenAnswer((_) async => groupedReport);
    await pumpScreen(
      tester,
      theme: AppTheme.dark(),
      textScaler: const TextScaler.linear(3),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('用詞人話化:不外洩 POI／Day／原始代碼', (tester) async {
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-07-09T10:00:00Z',
        findings: [
          TripHealthFinding(
            severity: TripHealthSeverity.medium,
            title: '午餐空窗',
            description: '中午沒有安排餐廳。',
            actionTarget: TripHealthActionTarget(day: 2),
          ),
        ],
      ),
    );
    when(() => repository.fetchPoiHealth('trip-1')).thenAnswer(
      (_) async => const TripPoiHealthReport(
        version: 2,
        closed: 1,
        missing: 1,
        items: [
          TripPoiHealthItem(
            poiId: 501,
            poiName: '已歇業餐廳',
            status: TripPoiHealthStatus.closed,
            reason: 'CLOSED_PERMANENTLY',
          ),
          TripPoiHealthItem(
            poiId: 502,
            poiName: '缺資料景點',
            status: TripPoiHealthStatus.missing,
            reason: 'NO_HOURS_DATA',
          ),
        ],
      ),
    );

    await pumpScreen(tester);

    expect(find.text('景點狀態'), findsOneWidget);
    expect(find.text('前往第 2 天'), findsOneWidget);
    expect(find.text('已永久歇業'), findsOneWidget);
    expect(find.text('缺少營業資料'), findsOneWidget);
    for (final leak in ['POI', 'Day ', 'CLOSED_', 'NO_HOURS', '#', 'system']) {
      expect(find.textContaining(leak), findsNothing, reason: leak);
    }
  });

  testWidgets('finding entry target 導向停留點編輯頁', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-07-09T10:00:00Z',
        findings: [
          TripHealthFinding(
            severity: TripHealthSeverity.high,
            title: 'Day 1 時間太滿',
            description: '上午行程間隔過短。',
            actionTarget: TripHealthActionTarget(day: 1, entryId: 101),
          ),
        ],
      ),
    );

    await pumpScreenWithRouter(tester);
    await tester.ensureVisible(find.text('前往停留點'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前往停留點'));
    await tester.pumpAndSettle();

    expect(find.text('edit trip-1 101'), findsOneWidget);
    expect(find.text('pois trip-1 101'), findsNothing);
  });

  testWidgets('finding day target 保留 day query 導回行程', (tester) async {
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-07-09T10:00:00Z',
        findings: [
          TripHealthFinding(
            severity: TripHealthSeverity.medium,
            title: 'Day 2 午餐空窗',
            description: '中午沒有安排餐廳。',
            actionTarget: TripHealthActionTarget(day: 2),
          ),
        ],
      ),
    );

    await pumpScreenWithRouter(tester);
    await tester.ensureVisible(find.text('前往第 2 天'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前往第 2 天'));
    await tester.pumpAndSettle();

    expect(find.text('trip trip-1 day 2'), findsOneWidget);
  });

  testWidgets('空行程顯示 guard', (tester) async {
    when(
      () => repository.fetchDays('trip-1'),
    ).thenAnswer((_) async => const [TripDay(id: 1, dayNum: 1, version: 0)]);
    await pumpScreen(tester);

    expect(
      find.byKey(const ValueKey('trip-health-empty-trip')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ask-bot-card')), findsNothing);
  });

  testWidgets('請你的 Bot 處理：顯示含行程名稱的指令，可複製', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpScreen(tester);

    expect(find.text('請你的 Bot 處理'), findsOneWidget);
    expect(find.text('幫我健檢『沖繩家族旅行』'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('trip-health-start-button')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('ask-bot-copy')));
    await tester.pump();

    expect(copied, '幫我健檢『沖繩家族旅行』');
    expect(find.text('已複製指令'), findsOneWidget);
  });

  testWidgets('檢視成員：空狀態只寫尚未有健檢報告，不請 Bot', (tester) async {
    when(repository.watchMyTrips).thenAnswer(
      (_) => Stream.value(const [
        TripSummary(tripId: 'trip-1', name: 'okinawa-trip', role: 'viewer'),
      ]),
    );
    await pumpScreen(tester);

    final empty = find.byKey(const ValueKey('trip-health-empty'));
    expect(
      find.descendant(of: empty, matching: find.text('尚未有健檢報告')),
      findsOneWidget,
    );
    expect(find.textContaining('請你的 Bot'), findsNothing);
    expect(find.text('幫我健檢『沖繩家族旅行』'), findsNothing);
    expect(find.text('還沒接 Bot？'), findsNothing);
  });

  testWidgets('還沒接 Bot？導向 Bot 頁', (tester) async {
    await pumpScreenWithRouter(tester);

    await tester.tap(find.text('還沒接 Bot？'));
    await tester.pumpAndSettle();

    expect(find.text('bot page'), findsOneWidget);
  });

  testWidgets('報告標示來源 Bot 與產生日期', (tester) async {
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-12-11 12:00:00',
        completedAt: '2026-12-11 12:00:00',
        sourceBotName: 'MuseBot',
        generatedAt: '2026-12-11 12:00:00',
        findings: [
          TripHealthFinding(
            severity: TripHealthSeverity.low,
            title: '午餐尚未安排',
            description: '第二天沒有用餐停留點。',
          ),
        ],
      ),
    );

    await pumpScreen(tester);

    expect(find.textContaining('由 MuseBot 產生於 2026-12-11'), findsOneWidget);
    expect(find.text('由 AI 產生，僅供參考。'), findsNothing);
  });

  testWidgets('沒有來源 Bot 的舊報告不標示 Bot 名稱', (tester) async {
    when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
      (_) async => const TripHealthReport(
        tripId: 'trip-1',
        userId: 'user-1',
        status: TripHealthStatus.completed,
        createdAt: '2026-12-11 12:00:00',
        completedAt: '2026-12-11 12:00:00',
      ),
    );

    await pumpScreen(tester);

    expect(find.byKey(const ValueKey('trip-health-no-issues')), findsOneWidget);
    expect(find.textContaining('產生於 2026-12-11'), findsOneWidget);
    expect(find.textContaining('由 '), findsNothing);
  });

  for (final (name, health, title) in [
    (
      '有歇業或缺資料的景點',
      const TripPoiHealthReport(version: 1, closed: 1, missing: 2),
      '3 個景點要留意',
    ),
    ('景點都正常', noPoiIssues, '看起來沒有問題'),
  ]) {
    testWidgets('報告沒有建議、$name：標題寫「$title」', (tester) async {
      when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
        (_) async => const TripHealthReport(
          tripId: 'trip-1',
          userId: 'user-1',
          status: TripHealthStatus.completed,
          createdAt: '2026-12-11 12:00:00',
          completedAt: '2026-12-11 12:00:00',
        ),
      );
      when(
        () => repository.fetchPoiHealth('trip-1'),
      ).thenAnswer((_) async => health);

      await pumpScreen(tester);

      expect(find.text(title), findsOneWidget);
      expect(find.text('看起來沒有問題').evaluate().isEmpty, health.closed > 0);
    });
  }

  testWidgets('殘留的處理中或失敗報告不顯示 AI 處理狀態', (tester) async {
    for (final status in [TripHealthStatus.pending, TripHealthStatus.failed]) {
      when(() => repository.fetchHealthReport('trip-1')).thenAnswer(
        (_) async => TripHealthReport(
          tripId: 'trip-1',
          userId: 'user-1',
          status: status,
          createdAt: '2026-07-09T10:02:00Z',
          errorMessage: 'timeout',
        ),
      );

      await pumpScreen(tester);

      expect(find.byKey(const ValueKey('trip-health-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-health-pending')), findsNothing);
      expect(find.byKey(const ValueKey('trip-health-failed')), findsNothing);
      expect(find.text('停止等待'), findsNothing);
    }
  });

  testWidgets('載入錯誤持續顯示、live region 且可重試', (tester) async {
    var shouldFail = true;
    when(() => repository.fetchTrip('trip-1')).thenAnswer((_) async {
      if (shouldFail) throw Exception('offline');
      return trip;
    });

    await pumpScreen(tester);

    final error = tester.widget<Semantics>(
      find.byKey(const ValueKey('trip-health-load-error')),
    );
    expect(error.properties.liveRegion, isTrue);
    expect(find.text('重試'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.text('沖繩家族旅行'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-health-load-error')), findsNothing);
  });

  testWidgets('regular dark 與最大文字仍限制內容寬度並保留 Header actions', (tester) async {
    tester.view.physicalSize = const Size(1024, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpScreen(
      tester,
      theme: AppTheme.dark(),
      textScaler: const TextScaler.linear(3),
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('trip-health-content'))).width,
      lessThanOrEqualTo(720),
    );
    expect(find.byKey(const ValueKey('trip-health-refresh-button')), findsOne);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切換 tripId 後忽略前一個行程較晚完成的載入', (tester) async {
    final oldTrip = Completer<Trip>();
    when(
      () => repository.fetchTrip('trip-1'),
    ).thenAnswer((_) => oldTrip.future);
    when(() => repository.fetchTrip('trip-2')).thenAnswer(
      (_) async => const Trip(id: 'trip-2', name: 'tokyo-trip', title: '東京旅行'),
    );
    when(
      () => repository.fetchDays('trip-2'),
    ).thenAnswer((_) async => nonEmptyDays);
    when(
      () => repository.fetchHealthReport('trip-2'),
    ).thenAnswer((_) async => null);
    when(
      () => repository.fetchPoiHealth('trip-2'),
    ).thenAnswer((_) async => noPoiIssues);

    await pumpScreen(tester, settle: false);
    await tester.pump();
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('trip-health-loading-live')),
          )
          .properties
          .liveRegion,
      isTrue,
    );
    await pumpScreen(tester, tripId: 'trip-2');
    expect(find.text('東京旅行'), findsOneWidget);

    oldTrip.complete(trip);
    await tester.pumpAndSettle();

    expect(find.text('東京旅行'), findsOneWidget);
    expect(find.text('沖繩家族旅行'), findsNothing);
  });
}
