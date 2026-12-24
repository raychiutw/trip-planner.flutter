import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/trips/audit/trip_audit_screen.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_audit.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_chip.dart';

class _MockTripRepository extends Mock implements TripRepository {}

void main() {
  late _MockTripRepository repository;

  const trip = Trip(id: 'trip-1', name: 'okinawa-trip', title: '沖繩家庭旅行');
  const rows = [
    TripAuditRow(
      id: 8,
      tripId: 'trip-1',
      tableName: 'trip_entries',
      recordId: 101,
      action: TripAuditAction.update,
      changedBy: 'ray@example.com',
      diffJson: '{"title":{"old":"首里城","new":"首里城公園"}}',
      createdAt: '2026-07-09T10:00:00Z',
    ),
  ];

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
          home: TripAuditScreen(
            key: const ValueKey('trip-audit-screen'),
            tripId: tripId,
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  setUp(() {
    repository = _MockTripRepository();
    when(() => repository.fetchTrip('trip-1')).thenAnswer((_) async => trip);
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer((_) async => rows);
  });

  testWidgets('單筆異動仍說明最近最多 50 筆的資料視窗', (tester) async {
    await pumpScreen(tester);

    expect(find.text('顯示最近最多 50 筆異動'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-audit-row-8')), findsOneWidget);
    verify(() => repository.fetchAuditLog('trip-1', limit: 50)).called(1);
  });

  testWidgets('trip_requests 用中文名稱，和 Web 相同', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => [
        TripAuditRow(
          id: 10,
          tripId: 'trip-1',
          tableName: 'trip_requests',
          recordId: 7,
          action: TripAuditAction.update,
          changedBy: 'ray@example.com',
          diffJson: '{"title":{"old":"a","new":"b"}}',
          createdAt: '2026-07-09T10:00:00Z',
        ),
      ],
    );
    await pumpScreen(tester);

    expect(find.text('更新 · 修改請求'), findsOneWidget);
    expect(find.textContaining('trip_requests'), findsNothing);
  });

  testWidgets('異動時間是 UTC：以裝置時區顯示，不直接截字串', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => [
        TripAuditRow(
          id: 9,
          tripId: 'trip-1',
          tableName: 'trip_entries',
          recordId: 101,
          action: TripAuditAction.update,
          changedBy: 'ray@example.com',
          diffJson: '{"title":{"old":"a","new":"b"}}',
          createdAt: '2026-07-09 20:30:00', // 後端 datetime('now')，UTC
        ),
      ],
    );
    await pumpScreen(tester);

    final local = DateTime.utc(2026, 7, 9, 20, 30).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    expect(
      find.text('${two(local.hour)}:${two(local.minute)}'),
      findsOneWidget,
    );
    expect(
      find.textContaining('${local.month} 月 ${local.day} 日'),
      findsOneWidget,
    );
  });

  testWidgets('顯示 audit log 摘要與 diff 欄位', (tester) async {
    await pumpScreen(tester);

    expect(find.text('異動紀錄'), findsOneWidget);
    expect(find.text('沖繩家庭旅行'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-audit-row-8')), findsOneWidget);
    expect(find.text('更新 · 停留點'), findsOneWidget);
    expect(find.textContaining('ray@example.com'), findsOneWidget);
    expect(find.textContaining('標題'), findsOneWidget);
    expect(find.textContaining('首里城 → 首里城公園'), findsOneWidget);
    // 動作、資料表、筆數是唯讀資訊,不得用按鈕語意的 TpChip。
    expect(find.byType(TpChip), findsNothing);
  });

  testWidgets('不對使用者顯示內部 id、Request/Record 編號與 system 字樣', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => [
        ...rows,
        const TripAuditRow(
          id: 9,
          tripId: 'trip-1',
          tableName: 'trip_entries',
          recordId: 102,
          action: TripAuditAction.delete,
          diffJson: '{"start_time":{"old":"09:00","new":"10:00"}}',
          createdAt: '2026-07-09T11:00:00Z',
        ),
      ],
    );
    await pumpScreen(tester);

    expect(find.textContaining('#8'), findsNothing);
    expect(find.textContaining('#9'), findsNothing);
    expect(find.textContaining('Request'), findsNothing);
    expect(find.textContaining('Record'), findsNothing);
    expect(find.text('system'), findsNothing);
    expect(find.textContaining('系統'), findsOneWidget);
    expect(find.textContaining('開始時間: 09:00 → 10:00'), findsOneWidget);
    expect(find.textContaining('start_time'), findsNothing);
  });

  testWidgets('audit log 是唯讀紀錄，更新與刪除 row 都不提供回滾入口', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => [
        ...rows,
        const TripAuditRow(
          id: 9,
          tripId: 'trip-1',
          tableName: 'trip_entries',
          recordId: 102,
          action: TripAuditAction.delete,
          changedBy: 'ray@example.com',
          createdAt: '2026-07-09T11:00:00Z',
        ),
      ],
    );
    await pumpScreen(tester);

    expect(find.byKey(const ValueKey('trip-audit-row-8')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-audit-row-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-audit-rollback-8')), findsNothing);
    expect(find.byKey(const ValueKey('trip-audit-rollback-9')), findsNothing);
    expect(find.text('回滾'), findsNothing);
    expect(find.text('可回滾'), findsNothing);
  });

  testWidgets('檢視成員看到沒有權限的說明，不顯示重試', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenThrow(const ApiError(code: 'FORBIDDEN', message: '無權限', status: 403));
    await pumpScreen(tester);

    expect(find.text('沒有權限查看異動紀錄'), findsOneWidget);
    expect(find.text('擁有者與共編成員才能查看。'), findsOneWidget);
    expect(find.text('重試'), findsNothing);
    expect(find.text('尚無異動紀錄'), findsNothing);
  });

  testWidgets('無 audit log 時顯示空狀態', (tester) async {
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer((_) async => const []);

    await pumpScreen(tester);

    expect(find.byKey(const ValueKey('trip-audit-empty')), findsOneWidget);
    expect(find.text('尚無異動紀錄'), findsOneWidget);
    verify(() => repository.fetchAuditLog('trip-1', limit: 50)).called(1);
  });

  testWidgets('剛好 50 筆仍說明最近資料視窗且最後一筆可讀', (tester) async {
    when(() => repository.fetchAuditLog('trip-1', limit: 50)).thenAnswer(
      (_) async => [
        for (var id = 1; id <= 50; id++)
          TripAuditRow(
            id: id,
            tripId: 'trip-1',
            tableName: 'trip_entries',
            action: TripAuditAction.update,
            createdAt: '2026-09-25T10:00:00Z',
          ),
      ],
    );

    await pumpScreen(tester);

    expect(find.text('顯示最近最多 50 筆異動'), findsOneWidget);
    final lastRow = find.descendant(
      of: find.byKey(const ValueKey('trip-audit-row-50')),
      matching: find.text('更新 · 停留點'),
    );
    await tester.ensureVisible(lastRow);
    await tester.pumpAndSettle();
    expect(lastRow.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    verify(() => repository.fetchAuditLog('trip-1', limit: 50)).called(1);
  });

  testWidgets('載入錯誤持續顯示、live region 且可重試', (tester) async {
    var shouldFail = true;
    when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer((_) async {
      if (shouldFail) throw Exception('offline');
      return rows;
    });

    await pumpScreen(tester);

    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('trip-audit-error')),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .liveRegion,
      isTrue,
    );
    expect(find.text('重試'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-audit-row-8')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-audit-error')), findsNothing);
  });

  group('載入失敗時的標題（#744）', () {
    void failAuditLog() => when(
      () => repository.fetchAuditLog('trip-1', limit: any(named: 'limit')),
    ).thenAnswer((_) async => throw Exception('offline'));

    testWidgets('只有異動紀錄失敗：顯示行程標題', (tester) async {
      failAuditLog();
      when(() => repository.fetchTrip('trip-1')).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return trip;
      });
      await pumpScreen(tester);

      expect(find.byKey(const ValueKey('trip-audit-error')), findsOneWidget);
      expect(find.text('沖繩家庭旅行'), findsOneWidget);
      expect(find.text('trip-1'), findsNothing);
    });

    testWidgets('行程也讀不到：用行程清單裡的標題', (tester) async {
      failAuditLog();
      when(
        () => repository.fetchTrip('trip-1'),
      ).thenAnswer((_) async => throw Exception('offline'));
      when(() => repository.watchMyTrips()).thenAnswer(
        (_) => Stream.value(const [
          TripSummary(tripId: 'trip-1', name: 'okinawa-trip', title: '沖繩家庭旅行'),
        ]),
      );
      await pumpScreen(tester);

      expect(find.byKey(const ValueKey('trip-audit-error')), findsOneWidget);
      expect(find.text('沖繩家庭旅行'), findsOneWidget);
    });

    testWidgets('標題空白時才退回行程代號', (tester) async {
      failAuditLog();
      when(() => repository.fetchTrip('trip-1')).thenAnswer(
        (_) async => const Trip(id: 'trip-1', name: 'okinawa-trip', title: ' '),
      );
      await pumpScreen(tester);

      expect(find.text('okinawa-trip'), findsOneWidget);
    });
  });

  testWidgets('compact 最大字級完整呈現資料視窗並可捲動閱讀紀錄', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpScreen(tester, textScaler: const TextScaler.linear(3.2));

    final disclosure = find.text('顯示最近最多 50 筆異動');
    await tester.ensureVisible(disclosure);
    await tester.pumpAndSettle();
    expect(disclosure.hitTestable(), findsOneWidget);
    final disclosureRect = tester.getRect(disclosure);
    expect(disclosureRect.left, greaterThanOrEqualTo(0));
    expect(disclosureRect.right, lessThanOrEqualTo(320));
    expect(disclosureRect.top, greaterThanOrEqualTo(0));
    expect(disclosureRect.bottom, lessThanOrEqualTo(568));
    await tester.ensureVisible(find.textContaining('首里城 → 首里城公園'));
    await tester.pumpAndSettle();
    expect(find.textContaining('首里城 → 首里城公園').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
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
      tester.getSize(find.byKey(const ValueKey('trip-audit-content'))).width,
      lessThanOrEqualTo(720),
    );
    expect(find.byKey(const ValueKey('trip-audit-refresh-button')), findsOne);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    expect(find.text('回滾'), findsNothing);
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
      () => repository.fetchAuditLog('trip-2', limit: any(named: 'limit')),
    ).thenAnswer((_) async => const []);

    await pumpScreen(tester, settle: false);
    await tester.pump();
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('trip-audit-loading-live')),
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
    expect(find.text('沖繩家庭旅行'), findsNothing);
  });
}
