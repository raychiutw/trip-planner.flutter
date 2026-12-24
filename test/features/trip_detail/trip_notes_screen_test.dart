import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/trip_detail/trip_notes_screen.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';

class _MockTripRepository extends Mock implements TripRepository {}

TripNotes _sampleNotes() {
  return const TripNotes(
    flights: [
      TripFlight(
        id: 1,
        sortOrder: 0,
        version: 1,
        airline: '長榮航空',
        flightNo: 'BR112',
        departAirport: 'TPE',
        arriveAirport: 'OKA',
        departAt: '2026-04-01 08:30',
      ),
    ],
    lodgings: [
      TripLodging(
        id: 2,
        sortOrder: 0,
        version: 1,
        name: '那霸海濱飯店',
        address: '沖繩縣那霸市西1-2-1',
        checkInAt: '2026-04-01 15:00',
        checkOutAt: '2026-04-03 10:00',
      ),
    ],
    reservations: [
      TripReservation(
        id: 3,
        sortOrder: 0,
        version: 1,
        kind: 'restaurant',
        title: '燒肉乃我那霸 新館',
        reservedAt: '2026-04-01 19:00',
      ),
    ],
    pretripNotes: [],
    emergencyContacts: [
      TripEmergencyContact(
        id: 4,
        sortOrder: 0,
        version: 1,
        name: '台北駐日經濟文化代表處那霸分處',
        kind: 'embassy',
        phone: '+81-98-862-7008',
      ),
      TripEmergencyContact(
        id: 5,
        sortOrder: 1,
        version: 1,
        name: '沖繩縣警',
        kind: 'police',
        phone: '110',
      ),
    ],
  );
}

const _sortableFlightNotes = TripNotes(
  flights: [
    TripFlight(
      id: 1,
      sortOrder: 0,
      version: 1,
      airline: '長榮航空',
      flightNo: 'BR112',
    ),
    TripFlight(
      id: 6,
      sortOrder: 1,
      version: 1,
      airline: '中華航空',
      flightNo: 'CI120',
    ),
  ],
);

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _buildScreen(
  TripNotes notes, {
  _MockTripRepository? repo,
  Stream<TripNotes> Function(Ref ref, String tripId)? notesBuilder,
  Stream<Trip> Function(Ref ref, String tripId)? tripBuilder,
  ThemeData? theme,
  TextScaler? textScaler,
  bool disableAnimations = false,
}) {
  final effectiveRepo = repo ?? _MockTripRepository();
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      tripNotesProvider.overrideWith(
        notesBuilder ?? (ref, tripId) => Stream.value(notes),
      ),
      tripDetailProvider.overrideWith(
        tripBuilder ??
            (ref, tripId) => Stream.value(
              const Trip(id: 'trip-1', name: 'okinawa-trip', title: '沖繩家族旅行'),
            ),
      ),
      tripRepositoryProvider.overrideWithValue(effectiveRepo),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: textScaler == null && !disableAnimations
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: textScaler,
                disableAnimations: disableAnimations,
              ),
              child: child!,
            ),
      home: const TripNotesScreen(tripId: 'trip-1'),
    ),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(NoteSection.flights);
    registerFallbackValue(NoteMaintainer.human);
    registerFallbackValue(<String, dynamic>{});
  });

  testWidgets('渲染 AppBar 標題、5 個 section header 與 count badge', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    expect(find.text('行程筆記'), findsOneWidget);
    expect(find.text('航班'), findsOneWidget);
    expect(find.text('住宿'), findsOneWidget);
    expect(find.text('預訂'), findsOneWidget);
    expect(find.text('行前須知'), findsOneWidget);
    expect(find.text('緊急聯絡'), findsOneWidget);
    expect(find.byKey(const ValueKey('notes-section-flights')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notes-section-lodgings')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notes-section-reservations')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('notes-section-pretrip')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notes-section-emergency')),
      findsOneWidget,
    );

    const expectedCounts = {
      'flights': '1',
      'lodgings': '1',
      'reservations': '1',
      'pretrip': '0',
      'emergency': '2',
    };
    expectedCounts.forEach((sectionSuffix, count) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('notes-count-$sectionSuffix')),
          matching: find.text(count),
        ),
        findsOneWidget,
        reason: 'section $sectionSuffix 的 count badge 應為 $count',
      );
    });
  });

  testWidgets('regular width 置中限制筆記內容寬度', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    final content = tester.getRect(
      find.byKey(const ValueKey('trip-notes-content')),
    );
    expect(content.width, 920);
    expect(content.center.dx, 600);
  });

  testWidgets('compact dark 與最大 Dynamic Type 保留內容及 44pt 返回鈕，且無帳號入口', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildScreen(
        _sampleNotes(),
        theme: AppTheme.dark(),
        textScaler: const TextScaler.linear(2),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('notes-section-flights')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('tp-app-bar-back'))),
      const Size(44, 44),
    );
  });

  testWidgets('大字級下日期與時間分兩行，不在「星期／日」中間斷行', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), textScaler: const TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(Scaffold).first);
    final stamp = DateTime(2026, 4, 1, 8, 30);
    expect(find.text(formatAppFullDate(context, stamp)), findsOneWidget);
    expect(
      find.text(TimeOfDay.fromDateTime(stamp).format(context)),
      findsOneWidget,
    );
    expect(find.text(formatAppDateTime(context, stamp)), findsNothing);
  });

  testWidgets('筆記載入失敗顯示易懂訊息且可重試', (tester) async {
    var attempts = 0;
    final firstAttempt = StreamController<TripNotes>();
    addTearDown(firstAttempt.close);

    await tester.pumpWidget(
      _buildScreen(
        _sampleNotes(),
        notesBuilder: (ref, tripId) {
          attempts += 1;
          return attempts == 1
              ? firstAttempt.stream
              : Stream.value(_sampleNotes());
        },
      ),
    );
    await tester.pump();
    firstAttempt.addError(Exception('offline'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-notes-error')), findsOneWidget);
    expect(find.textContaining('無法載入行程筆記'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('offline'), findsNothing);
    expect(find.text('重試'), findsOneWidget);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-notes-list')), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('筆記收到 stale 後更新失敗仍可閱讀並重試', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var attempts = 0;
    final firstAttempt = StreamController<TripNotes>();
    addTearDown(firstAttempt.close);

    await tester.pumpWidget(
      _buildScreen(
        _sampleNotes(),
        notesBuilder: (ref, tripId) {
          attempts += 1;
          return attempts == 1
              ? firstAttempt.stream
              : Stream.value(_sampleNotes());
        },
      ),
    );
    firstAttempt.add(_sampleNotes());
    await tester.pumpAndSettle();
    expect(find.text('長榮航空 BR112'), findsOneWidget);
    await tester.tap(find.text('住宿'));
    await tester.pumpAndSettle();
    expect(find.text('那霸海濱飯店'), findsOneWidget);
    final lodging = find.byKey(const ValueKey('notes-section-lodgings'));
    final beforeScroll = tester.getTopLeft(lodging).dy;
    await tester.drag(
      find.byKey(const ValueKey('trip-notes-list')),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    final scrolled = tester.getTopLeft(lodging).dy;
    expect(beforeScroll - scrolled, greaterThan(100));

    firstAttempt.addError(Exception('network unavailable'));
    await tester.pumpAndSettle();

    expect(find.text('長榮航空 BR112'), findsOneWidget);
    expect(find.text('那霸海濱飯店'), findsOneWidget);
    expect(tester.getTopLeft(lodging).dy - scrolled, lessThan(170));
    expect(find.byKey(const ValueKey('trip-notes-error')), findsOneWidget);
    expect(find.text('無法更新行程筆記，顯示先前內容。'), findsOneWidget);
    expect(find.textContaining('network unavailable'), findsNothing);
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.text('長榮航空 BR112'), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('筆記頁頂端第一個內容是航班區，不再有行程/地圖/筆記下拉', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    // 使用者一進頁面看到的第一個東西就是筆記內容：航班區緊貼列表頂端，
    // 中間只隔著 ListView 自己的 16pt padding。
    final listTop = tester
        .getRect(find.byKey(const ValueKey('trip-notes-list')))
        .top;
    final flightsTop = tester
        .getRect(find.byKey(const ValueKey('notes-section-flights')))
        .top;
    expect(flightsTop - listTop, closeTo(16, 0.01));

    // 下拉整組消失：觸發鈕與三個選項都不在樹上。切換交由 root tab 承擔，
    // 退出筆記頁走返回鍵。
    expect(find.byKey(const ValueKey('trip-section-scope')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-itinerary')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-map')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-notes')), findsNothing);
  });

  testWidgets('航班預設展開顯示 row；展開住宿、預訂顯示各自欄位', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    // 航班預設展開（mobile 行為）
    expect(find.text('長榮航空 BR112'), findsOneWidget);
    expect(find.text('TPE → OKA'), findsOneWidget);
    // 日期時間走 formatAppDateTime（裝置 locale），不顯示後端原字串
    final context = tester.element(find.byType(Scaffold).first);
    String fmt(DateTime d) => formatAppDateTime(context, d);
    expect(find.text(fmt(DateTime(2026, 4, 1, 8, 30))), findsOneWidget);
    expect(find.text('2026-04-01 08:30'), findsNothing);

    // 展開住宿：name、checkInAt~checkOutAt、address
    await tester.tap(find.text('住宿'));
    await tester.pumpAndSettle();
    expect(find.text('那霸海濱飯店'), findsOneWidget);
    expect(
      find.text(
        '${fmt(DateTime(2026, 4, 1, 15))} ~ ${fmt(DateTime(2026, 4, 3, 10))}',
      ),
      findsOneWidget,
    );
    expect(find.text('沖繩縣那霸市西1-2-1'), findsOneWidget);

    // 展開預訂：kind chip + title + reservedAt
    await tester.drag(
      find.byKey(const ValueKey('trip-notes-list')),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('預訂'));
    await tester.pumpAndSettle();
    expect(find.text('餐廳'), findsOneWidget);
    expect(find.text('燒肉乃我那霸 新館'), findsOneWidget);
    expect(find.text(fmt(DateTime(2026, 4, 1, 19))), findsOneWidget);
  });

  testWidgets('展開緊急聯絡：name + kind + phone', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    // 先收合預設展開的航班，確保緊急聯絡內容在視窗內
    await tester.tap(find.text('航班'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('緊急聯絡'));
    await tester.pumpAndSettle();

    expect(find.text('台北駐日經濟文化代表處那霸分處'), findsOneWidget);
    expect(find.text('大使館'), findsOneWidget);
    expect(find.text('+81-98-862-7008'), findsOneWidget);
    expect(find.text('沖繩縣警'), findsOneWidget);
    expect(find.text('110'), findsOneWidget);
  });

  testWidgets('空 section：展開行前須知顯示「尚無資料」', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    expect(find.text('尚無資料'), findsOneWidget);
  });

  testWidgets('全空 notes：5 個 count 皆 0，預設展開的航班顯示「尚無資料」', (tester) async {
    await tester.pumpWidget(_buildScreen(const TripNotes()));
    await tester.pumpAndSettle();

    for (final sectionSuffix in [
      'flights',
      'lodgings',
      'reservations',
      'pretrip',
      'emergency',
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('notes-count-$sectionSuffix')),
          matching: find.text('0'),
        ),
        findsOneWidget,
        reason: 'section $sectionSuffix 的 count badge 應為 0',
      );
    }
    expect(find.text('尚無資料'), findsOneWidget);
  });

  testWidgets('點 flight row → 開編輯 sheet（預填）', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('長榮航空 BR112'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('note-edit-submit')), findsOneWidget);
    expect(find.widgetWithText(TextField, '長榮航空'), findsOneWidget);
  });

  testWidgets('左滑 flight row → 確認 → deleteNote', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.deleteNote(
        any(),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
      ),
    ).thenAnswer((_) async {});
    await tester.pumpWidget(_buildScreen(_sampleNotes(), repo: repo));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('note-dismiss-flights-1')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<Object>((
          'swipe-delete-action',
          ValueKey('note-dismiss-flights-1'),
        )),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(
      find.descendant(
        of: find.byType(TpAlertDialog),
        matching: find.text('刪除'),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => repo.deleteNote(NoteSection.flights, tripId: 'trip-1', rowId: 1),
    ).called(1);
  });

  testWidgets('系統要求減少動態效果時,筆記區塊展開不跑過場', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), disableAnimations: true),
    );
    await tester.pumpAndSettle();
    final tile = tester.widget<ExpansionTile>(
      find.descendant(
        of: find.byKey(const ValueKey('notes-section-flights')),
        matching: find.byType(ExpansionTile),
      ),
    );
    expect(tile.expansionAnimationStyle?.duration, Duration.zero);
  });

  testWidgets('刪除筆記的確認對話框具名:顯示該筆內容而非區名', (tester) async {
    final repo = _MockTripRepository();
    await tester.pumpWidget(_buildScreen(_sampleNotes(), repo: repo));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('note-dismiss-flights-1')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<Object>((
          'swipe-delete-action',
          ValueKey('note-dismiss-flights-1'),
        )),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.descendant(
        of: find.byType(TpAlertDialog),
        matching: find.textContaining('長榮航空 BR112'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('點「新增航班」→ 開 create sheet', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    final addBtn = find.byKey(const ValueKey('note-add-flights'));
    await tester.ensureVisible(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('note-edit-submit')), findsOneWidget);
    expect(find.widgetWithText(TextButton, '新增'), findsOneWidget);
  });

  testWidgets('flight row 有 drag handle', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-drag-flights-1')), findsOneWidget);
  });

  testWidgets('VoiceOver 排序動作與拖曳共用 reorderNotes mutation', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderNotes(
        any(),
        tripId: any(named: 'tripId'),
        items: any(named: 'items'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(_buildScreen(_sortableFlightNotes, repo: repo));
    await tester.pumpAndSettle();

    final semantics = tester.widget<Semantics>(
      find.byKey(const ValueKey('note-drag-flights-6')),
    );
    final actions = semantics.properties.customSemanticsActions!;
    expect(actions.keys.map((action) => action.label), ['上移']);
    actions.values.single();
    await tester.pumpAndSettle();

    final items =
        verify(
              () => repo.reorderNotes(
                NoteSection.flights,
                tripId: 'trip-1',
                items: captureAny(named: 'items'),
              ),
            ).captured.single
            as List<({int id, int sortOrder})>;
    expect(items, [(id: 6, sortOrder: 0), (id: 1, sortOrder: 1)]);
  });

  testWidgets('Full Keyboard Access 方向鍵與拖曳共用 reorderNotes mutation', (
    tester,
  ) async {
    final repo = _MockTripRepository();
    when(
      () => repo.reorderNotes(
        any(),
        tripId: any(named: 'tripId'),
        items: any(named: 'items'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(_buildScreen(_sortableFlightNotes, repo: repo));
    await tester.pumpAndSettle();

    final handle = find.byKey(const ValueKey('note-drag-flights-6'));
    Focus.of(tester.element(handle)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    verify(
      () => repo.reorderNotes(
        NoteSection.flights,
        tripId: 'trip-1',
        items: any(named: 'items'),
      ),
    ).called(1);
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
    _useTallViewport(tester);
    final repo = _MockTripRepository();
    await tester.pumpWidget(_buildScreen(_sampleNotes(), repo: repo));
    await tester.pumpAndSettle();

    expect(find.text('請你的 Bot 處理'), findsOneWidget);
    expect(find.text('幫我整理『沖繩家族旅行』的行前筆記'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ask-bot-copy')));
    await tester.pump();

    expect(copied, '幫我整理『沖繩家族旅行』的行前筆記');
  });

  testWidgets('行程還在載入時 Bot 說明卡顯示載入版型，不拿預設名稱組指令', (tester) async {
    _useTallViewport(tester);
    final trip = StreamController<Trip>();
    addTearDown(trip.close);
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), tripBuilder: (ref, tripId) => trip.stream),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('ask-bot-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-bot-card')), findsNothing);
    expect(find.textContaining('這趟行程'), findsNothing);

    trip.add(const Trip(id: 'trip-1', name: 'okinawa-trip', title: '沖繩家族旅行'));
    await tester.pumpAndSettle();
    expect(find.text('幫我整理『沖繩家族旅行』的行前筆記'), findsOneWidget);
  });

  testWidgets('行程讀取失敗時 Bot 說明卡位置顯示錯誤與重試，重試會重抓行程', (tester) async {
    _useTallViewport(tester);
    var subscribeCount = 0;
    await tester.pumpWidget(
      _buildScreen(
        _sampleNotes(),
        tripBuilder: (ref, tripId) {
          subscribeCount++;
          return subscribeCount == 1
              ? Stream.error(Exception('boom'))
              : Stream.value(
                  const Trip(
                    id: 'trip-1',
                    name: 'okinawa-trip',
                    title: '沖繩家族旅行',
                  ),
                );
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ask-bot-card')), findsNothing);
    expect(find.textContaining('這趟行程'), findsNothing);
    final retry = find.byKey(const ValueKey('ask-bot-retry'));
    expect(retry, findsOneWidget);

    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(subscribeCount, 2);
    expect(find.text('幫我整理『沖繩家族旅行』的行前筆記'), findsOneWidget);
  });

  testWidgets('筆記頁不再有 AI 生成按鈕，也不讀取 AI 狀態', (tester) async {
    _useTallViewport(tester);
    final repo = _MockTripRepository();
    await tester.pumpWidget(_buildScreen(_sampleNotes(), repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('緊急聯絡'));
    await tester.pumpAndSettle();

    for (final key in [
      'note-ai-tips',
      'note-ai-lodging-tips',
      'note-ai-emergency',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(find.byKey(const ValueKey('notes-ai-pending')), findsNothing);
    verifyZeroInteractions(repo);
  });

  testWidgets('Bot 寫入的筆記標示來源 Bot 與日期，人工項目不標示', (tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(
      _buildScreen(
        const TripNotes(
          flights: [
            TripFlight(
              id: 1,
              sortOrder: 0,
              version: 1,
              airline: '長榮航空',
              flightNo: 'BR112',
              botSource: NoteBotSource(
                name: 'MuseBot',
                writtenAt: '2026-12-11 12:00:00',
              ),
            ),
            TripFlight(
              id: 2,
              sortOrder: 1,
              version: 1,
              airline: '中華航空',
              flightNo: 'CI120',
            ),
          ],
          pretripNotes: [
            TripPretripNote(
              id: 11,
              sortOrder: 0,
              version: 1,
              section: '一般',
              title: 'Bot 寫的',
              content: 'x',
              origin: NoteMaintainer.ai,
              managedBy: NoteMaintainer.ai,
              botSource: NoteBotSource(name: 'Claude'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    expect(find.textContaining('由 MuseBot 產生於 2026-12-11'), findsOneWidget);
    expect(find.text('由 Claude 產生'), findsOneWidget);
    expect(find.textContaining('產生於'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('note-ai-badge-pretrip-11')),
      findsNothing,
    );
  });

  Widget reassignScreen(_MockTripRepository repo) => _buildScreen(
    const TripNotes(
      pretripNotes: [
        TripPretripNote(
          id: 11,
          sortOrder: 0,
          version: 4,
          section: '一般',
          title: '我改過的 AI 項目',
          content: 'x',
          origin: NoteMaintainer.ai,
          managedBy: NoteMaintainer.human,
        ),
        TripPretripNote(
          id: 12,
          sortOrder: 1,
          version: 1,
          section: '一般',
          title: '我自己建的',
          content: 'y',
        ),
      ],
    ),
    repo: repo,
  );

  _MockTripRepository reassignRepo() {
    final repo = _MockTripRepository();
    when(
      () => repo.setNoteMaintainer(
        any(),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        managedBy: any(named: 'managedBy'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((_) async {});
    return repo;
  }

  testWidgets('原本 AI 產生、已轉人工的列可長按交還維護', (tester) async {
    _useTallViewport(tester);
    final repo = reassignRepo();
    await tester.pumpWidget(reassignScreen(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('我改過的 AI 項目'));
    await tester.pumpAndSettle();
    // 由列附近展開的錨定選單，不再是底部動作表。
    expect(find.byType(TpActionSheet), findsNothing);
    expect(find.text('取消'), findsNothing);
    final reassign = find.byKey(
      const ValueKey('note-menu-reassign-pretrip-11'),
    );
    expect(
      find.descendant(of: reassign, matching: find.text('交還 Bot 維護')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: reassign,
        matching: find.byIcon(Icons.smart_toy_outlined),
      ),
      findsOneWidget,
      reason: '一般動作配語意明確的圖示',
    );
    final rowRect = tester.getRect(find.text('我改過的 AI 項目'));
    final itemRect = tester.getRect(reassign);
    expect(itemRect.top, greaterThan(rowRect.top - 120));
    expect(itemRect.top, lessThan(rowRect.bottom + 120));

    await tester.tap(find.text('交還 Bot 維護'));
    await tester.tap(find.text('交還 Bot 維護'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('已交還 Bot 維護'), findsOneWidget);
    expect(find.textContaining('下次生成'), findsNothing);

    verify(
      () => repo.setNoteMaintainer(
        NoteSection.pretrip,
        tripId: 'trip-1',
        rowId: 11,
        managedBy: NoteMaintainer.ai,
        expectedVersion: 4,
      ),
    ).called(1);
  });

  testWidgets('可交還的列有「⋯」入口，與長按開同一份選單；純人工的列沒有入口', (tester) async {
    _useTallViewport(tester);
    final semantics = tester.ensureSemantics();
    final repo = reassignRepo();
    await tester.pumpWidget(reassignScreen(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('note-more-pretrip-11'));
    expect(more, findsOneWidget);
    expect(
      find.byKey(const ValueKey('note-more-pretrip-12')),
      findsNothing,
      reason: '純人工建立的列沒有選單，也不留可聚焦的空按鈕',
    );
    final size = tester.getSize(more);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(
      find.descendant(of: more, matching: find.byType(GlassButton)),
      findsNothing,
      reason: '內容列上的入口不疊玻璃',
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('筆記選項').first)
          .getSemanticsData()
          .flagsCollection
          .isButton,
      isTrue,
    );

    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('note-menu-reassign-pretrip-11')),
    );
    await tester.pumpAndSettle();
    verify(
      () => repo.setNoteMaintainer(
        NoteSection.pretrip,
        tripId: 'trip-1',
        rowId: 11,
        managedBy: NoteMaintainer.ai,
        expectedVersion: 4,
      ),
    ).called(1);
    semantics.dispose();
  });

  testWidgets('筆記選單交還維護失敗後持續顯示中文錯誤、保留筆記且可重開選單', (tester) async {
    _useTallViewport(tester);
    final repo = reassignRepo();
    final request = Completer<void>();
    when(
      () => repo.setNoteMaintainer(
        NoteSection.pretrip,
        tripId: 'trip-1',
        rowId: 11,
        managedBy: NoteMaintainer.ai,
        expectedVersion: 4,
      ),
    ).thenAnswer((_) => request.future);
    await tester.pumpWidget(reassignScreen(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('note-more-pretrip-11'));
    final reassign = find.byKey(
      const ValueKey('note-menu-reassign-pretrip-11'),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(reassign);
    await tester.tap(reassign, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(reassign, findsNothing, reason: '請求尚未完成時選單已關閉');

    request.completeError(
      const ApiError(
        status: 409,
        code: 'NOTES_AI_JOB_STALE',
        message: 'note maintainer version changed',
      ),
    );
    await tester.pumpAndSettle();

    const failure = '這一則已經被更新過，請重新整理後再試。';
    expect(find.byKey(const ValueKey('app-error-banner')), findsOneWidget);
    expect(find.text(failure), findsOneWidget);
    expect(find.text('我改過的 AI 項目'), findsOneWidget);
    expect(find.textContaining('已交還 Bot 維護'), findsNothing);
    expect(find.textContaining('NOTES_AI_JOB_STALE'), findsNothing);

    // 超過短暫通知的顯示時間後，錯誤仍保留；重開選單不會再送一次請求。
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(failure), findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(reassign.hitTestable(), findsOneWidget);
    expect(find.text('我改過的 AI 項目'), findsOneWidget);
    expect(find.textContaining('已交還 Bot 維護'), findsNothing);
    verify(
      () => repo.setNoteMaintainer(
        NoteSection.pretrip,
        tripId: 'trip-1',
        rowId: 11,
        managedBy: NoteMaintainer.ai,
        expectedVersion: 4,
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('純人工建立的列長按不叫任何選單（不是出現但 disabled）', (tester) async {
    _useTallViewport(tester);
    final repo = reassignRepo();
    await tester.pumpWidget(reassignScreen(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('我自己建的'));
    await tester.pumpAndSettle();
    expect(find.byType(TpActionSheet), findsNothing);
    expect(find.text('交還 Bot 維護'), findsNothing);
    expect(find.byKey(const ValueKey('note-more-pretrip-12')), findsNothing);
  });

  testWidgets('目前由 AI 維護的列顯示標記,改過的不顯示', (tester) async {
    _useTallViewport(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _buildScreen(
        const TripNotes(
          pretripNotes: [
            TripPretripNote(
              id: 11,
              sortOrder: 0,
              version: 1,
              section: '一般',
              title: 'AI 寫的',
              content: 'x',
              origin: NoteMaintainer.ai,
              managedBy: NoteMaintainer.ai,
            ),
            TripPretripNote(
              id: 12,
              sortOrder: 1,
              version: 1,
              section: '一般',
              title: '我改過的',
              content: 'y',
              origin: NoteMaintainer.ai,
              managedBy: NoteMaintainer.human,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('行前須知'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('note-ai-badge-pretrip-11')),
      findsOneWidget,
      reason: '目前由 AI 維護 → 有標記',
    );
    expect(
      find.byKey(const ValueKey('note-ai-badge-pretrip-12')),
      findsNothing,
      reason: '改過就不再標成 AI 維護',
    );

    expect(find.bySemanticsLabel('Bot 維護'), findsOneWidget);
    expect(find.text('Bot 維護'), findsOneWidget);
    final badge = find.byKey(const ValueKey('note-ai-badge-pretrip-11'));
    expect(
      find.descendant(
        of: badge,
        matching: find.byIcon(Icons.smart_toy_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: badge,
        matching: find.byIcon(CupertinoIcons.sparkles),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('AI 產生'), findsNothing);
    semantics.dispose();
  });
}
