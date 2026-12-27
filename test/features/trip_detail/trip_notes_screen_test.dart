import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/api/api_error.dart';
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
  NoteSection? section,
  String? role,
}) {
  final effectiveRepo = repo ?? _MockTripRepository();
  return ProviderScope(
    key: UniqueKey(),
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
      myTripsProvider.overrideWith(
        (ref) => Stream.value([
          TripSummary(tripId: 'trip-1', name: 'okinawa-trip', role: role),
        ]),
      ),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: child!,
            ),
      home: TripNotesScreen(tripId: 'trip-1', section: section),
    ),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(NoteSection.flights);
    registerFallbackValue(NoteMaintainer.human);
    registerFallbackValue(<String, dynamic>{});
  });

  testWidgets('總覽先顯示五類方塊，每一類有數量與第一筆名稱', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    expect(find.text('行程筆記'), findsOneWidget);
    for (final (key, title, count, first) in [
      ('flights', '航班', '1', 'BR112'),
      ('lodgings', '住宿', '1', '那霸海濱飯店'),
      ('reservations', '預訂', '1', '燒肉乃我那霸 新館'),
      ('pretrip', '行前須知', '0', '還沒有資料'),
      ('emergency', '緊急聯絡', '2', '台北駐日經濟文化代表處那霸分處'),
    ]) {
      final tile = find.byKey(ValueKey('notes-tile-$key'));
      for (final text in [title, count, first]) {
        expect(
          find.descendant(of: tile, matching: find.text(text)),
          findsOneWidget,
          reason: '$key 的方塊要有「$text」',
        );
      }
      expect(tester.getSemantics(tile).label, '$title，$count 筆，$first');
    }
    expect(
      find.byKey(const ValueKey('note-row-flights-1')),
      findsNothing,
      reason: '清單要點進去才看得到',
    );
    semantics.dispose();
  });

  testWidgets('方塊手機兩欄、平板三欄', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (width, columns) in [(390.0, 2), (834.0, 3)]) {
      tester.view.physicalSize = Size(width, 1194);
      await tester.pumpWidget(_buildScreen(_sampleNotes()));
      await tester.pumpAndSettle();
      final top = tester
          .getRect(find.byKey(const ValueKey('notes-tile-flights')))
          .top;
      final firstRow = NoteSection.values.where(
        (section) =>
            tester
                .getRect(find.byKey(ValueKey('notes-tile-${section.name}')))
                .top ==
            top,
      );
      expect(firstRow, hasLength(columns), reason: '$width 寬');
    }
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
    expect(find.byKey(const ValueKey('notes-tile-flights')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('tp-app-bar-back'))),
      const Size(44, 44),
    );
  });

  testWidgets('大字級下方塊一欄，清單文字不截斷', (tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), textScaler: const TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('notes-tile-lodgings'))).top,
      greaterThan(
        tester.getRect(find.byKey(const ValueKey('notes-tile-flights'))).bottom,
      ),
    );

    await tester.pumpWidget(
      _buildScreen(
        TripNotes(
          pretripNotes: [
            TripPretripNote(
              id: 1,
              sortOrder: 0,
              version: 1,
              title: '行李',
              content: List.filled(6, '轉接頭與充電線').join('\n'),
            ),
          ],
        ),
        section: NoteSection.pretrip,
        textScaler: const TextScaler.linear(2),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.textContaining('轉接頭')).maxLines, isNull);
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
    final tile = find.byKey(const ValueKey('notes-tile-lodgings'));
    final beforeScroll = tester.getTopLeft(tile).dy;
    await tester.drag(
      find.byKey(const ValueKey('trip-notes-list')),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    final scrolled = tester.getTopLeft(tile).dy;
    expect(beforeScroll - scrolled, greaterThan(100));

    firstAttempt.addError(Exception('network unavailable'));
    await tester.pumpAndSettle();

    expect(find.text('那霸海濱飯店'), findsOneWidget);
    expect(tester.getTopLeft(tile).dy - scrolled, lessThan(170));
    expect(find.byKey(const ValueKey('trip-notes-error')), findsOneWidget);
    expect(find.text('無法更新行程筆記，顯示先前內容。'), findsOneWidget);
    expect(find.textContaining('network unavailable'), findsNothing);
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-notes-error')), findsNothing);
    expect(attempts, 2);
  });

  testWidgets('筆記頁頂端第一個內容是航班方塊，不再有行程/地圖/筆記下拉', (tester) async {
    await tester.pumpWidget(_buildScreen(_sampleNotes()));
    await tester.pumpAndSettle();

    final listTop = tester
        .getRect(find.byKey(const ValueKey('trip-notes-list')))
        .top;
    final flightsTop = tester
        .getRect(find.byKey(const ValueKey('notes-tile-flights')))
        .top;
    expect(flightsTop - listTop, closeTo(16, 0.01));

    expect(find.byKey(const ValueKey('trip-section-scope')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-itinerary')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-map')), findsNothing);
    expect(find.byKey(const ValueKey('trip-section-notes')), findsNothing);
  });

  testWidgets('各類清單顯示名稱與那一類最常看的內容', (tester) async {
    _useTallViewport(tester);
    for (final (section, name, detail) in [
      (NoteSection.flights, 'BR112', '4/1 08:30 出發'),
      (NoteSection.lodgings, '那霸海濱飯店', '4/1 – 4/3 · 2 晚'),
      (NoteSection.reservations, '燒肉乃我那霸 新館', '4/1 19:00'),
      (NoteSection.emergency, '沖繩縣警', '警察 · 110'),
    ]) {
      await tester.pumpWidget(_buildScreen(_sampleNotes(), section: section));
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text(detail), findsOneWidget, reason: section.name);
      expect(find.textContaining('2026-04-01'), findsNothing);
    }
    expect(find.text('駐外館處 · +81-98-862-7008'), findsOneWidget);
  });

  testWidgets('緊急聯絡的電話可直接撥打，點撥打不會開編輯', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), section: NoteSection.emergency),
    );
    await tester.pumpAndSettle();
    final call = find.byTooltip('撥打 沖繩縣警');
    expect(tester.getSize(call).height, greaterThanOrEqualTo(44));
    await tester.tap(call);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-edit-submit')), findsNothing);
  });

  testWidgets('空的一類說明可以記什麼，並可新增', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), section: NoteSection.pretrip),
    );
    await tester.pumpAndSettle();
    expect(find.text('還沒有資料'), findsOneWidget);
    expect(find.text('訂位、訂房與聯絡方式都可以記在這裡。'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('note-add-pretrip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-field-title')), findsOneWidget);
  });

  testWidgets('全空時五類數量都是 0', (tester) async {
    await tester.pumpWidget(_buildScreen(const TripNotes()));
    await tester.pumpAndSettle();
    for (final section in NoteSection.values) {
      expect(
        tester
            .widget<Text>(find.byKey(ValueKey('notes-count-${section.name}')))
            .data,
        '0',
      );
    }
    expect(find.text('還沒有資料'), findsNWidgets(5));
  });

  testWidgets('檢視成員看得到完整內容，但不能新增、編輯、排序或請 Bot 整理', (tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(
      _buildScreen(
        _sampleNotes(),
        section: NoteSection.lodgings,
        role: 'viewer',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('地址：沖繩縣那霸市西1-2-1'), findsOneWidget);
    expect(find.byKey(const ValueKey('note-add')), findsNothing);
    expect(find.byKey(const ValueKey('note-add-lodgings')), findsNothing);
    expect(find.byKey(const ValueKey('note-dismiss-lodgings-2')), findsNothing);
    await tester.tap(find.text('那霸海濱飯店'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-edit-submit')), findsNothing);

    await tester.pumpWidget(
      _buildScreen(
        _sortableFlightNotes,
        section: NoteSection.flights,
        role: 'viewer',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-drag-flights-1')), findsNothing);

    await tester.pumpWidget(_buildScreen(_sampleNotes(), role: 'viewer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-bot-card')), findsNothing);
  });

  testWidgets('檢視成員看到的行前須知也沒有分類', (tester) async {
    await tester.pumpWidget(
      _buildScreen(
        const TripNotes(
          pretripNotes: [
            TripPretripNote(
              id: 1,
              sortOrder: 0,
              version: 1,
              section: '證件',
              title: '護照',
              content: '效期六個月',
            ),
          ],
        ),
        section: NoteSection.pretrip,
        role: 'viewer',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('效期六個月'), findsOneWidget);
    expect(find.textContaining('證件'), findsNothing);
    expect(find.textContaining('分類'), findsNothing);
  });

  testWidgets('點 flight row → 開編輯 sheet（預填）', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), section: NoteSection.flights),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('BR112'));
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
        expectedVersion: any(named: 'expectedVersion'),
        seen: any(named: 'seen'),
      ),
    ).thenAnswer((_) async {});
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), repo: repo, section: NoteSection.flights),
    );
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
        matching: find.text('刪除航班'),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => repo.deleteNote(
        NoteSection.flights,
        tripId: 'trip-1',
        rowId: 1,
        expectedVersion: _sampleNotes().flights.first.version,
        seen: _sampleNotes().flights.first.toEditFields(),
      ),
    ).called(1);
  });

  testWidgets('左滑刪除時旅伴剛改過：說明沒有刪除並重讀，不提供照舊版本重試', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.deleteNote(
        any(),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        expectedVersion: any(named: 'expectedVersion'),
        seen: any(named: 'seen'),
      ),
    ).thenThrow(const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x'));
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), repo: repo, section: NoteSection.flights),
    );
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
        matching: find.text('刪除航班'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('沒有刪除。協作者剛改過這一則，請看過最新內容再刪一次。'), findsOneWidget);
    expect(find.text('重試'), findsNothing);
  });

  testWidgets('刪除筆記的確認對話框具名:顯示該筆內容而非區名', (tester) async {
    final repo = _MockTripRepository();
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), repo: repo, section: NoteSection.flights),
    );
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
        matching: find.textContaining('BR112'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('點「新增航班」→ 開 create sheet', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), section: NoteSection.flights),
    );
    await tester.pumpAndSettle();

    final addBtn = find.byKey(const ValueKey('note-add-flights'));
    await tester.ensureVisible(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('note-edit-submit')), findsOneWidget);
    expect(find.byTooltip('加入'), findsOneWidget);
  });

  testWidgets('兩筆以上才有排序把手', (tester) async {
    await tester.pumpWidget(
      _buildScreen(_sampleNotes(), section: NoteSection.flights),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-drag-flights-1')), findsNothing);

    await tester.pumpWidget(
      _buildScreen(_sortableFlightNotes, section: NoteSection.flights),
    );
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

    await tester.pumpWidget(
      _buildScreen(
        _sortableFlightNotes,
        repo: repo,
        section: NoteSection.flights,
      ),
    );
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

    await tester.pumpWidget(
      _buildScreen(
        _sortableFlightNotes,
        repo: repo,
        section: NoteSection.flights,
      ),
    );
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
    expect(find.text('幫我整理『沖繩家族旅行』的行程筆記'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ask-bot-copy')));
    await tester.pump();

    expect(copied, '幫我整理『沖繩家族旅行』的行程筆記');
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
    expect(find.text('幫我整理『沖繩家族旅行』的行程筆記'), findsOneWidget);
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
    expect(find.text('幫我整理『沖繩家族旅行』的行程筆記'), findsOneWidget);
  });

  testWidgets('筆記頁不再有 AI 生成按鈕，也不讀取 AI 狀態', (tester) async {
    _useTallViewport(tester);
    final repo = _MockTripRepository();
    await tester.pumpWidget(_buildScreen(_sampleNotes(), repo: repo));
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
    const notes = TripNotes(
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
    );
    await tester.pumpWidget(_buildScreen(notes, section: NoteSection.flights));
    await tester.pumpAndSettle();
    expect(find.textContaining('由 MuseBot 產生於 2026-12-11'), findsOneWidget);
    expect(find.textContaining('產生於'), findsOneWidget);

    await tester.pumpWidget(_buildScreen(notes, section: NoteSection.pretrip));
    await tester.pumpAndSettle();
    expect(find.text('由 Claude 產生'), findsOneWidget);
    expect(find.text('Bot 維護'), findsOneWidget);
  });

  testWidgets('改過的 Bot 筆記點開可交還維護，純人工建立的沒有', (tester) async {
    _useTallViewport(tester);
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
    await tester.pumpWidget(
      _buildScreen(
        const TripNotes(
          pretripNotes: [
            TripPretripNote(
              id: 11,
              sortOrder: 0,
              version: 4,
              title: '我改過的 AI 項目',
              content: 'x',
              origin: NoteMaintainer.ai,
              managedBy: NoteMaintainer.human,
            ),
            TripPretripNote(
              id: 12,
              sortOrder: 1,
              version: 1,
              title: '我自己建的',
              content: 'y',
            ),
          ],
        ),
        repo: repo,
        section: NoteSection.pretrip,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('我自己建的'));
    await tester.pumpAndSettle();
    expect(find.text('交還 Bot 維護'), findsNothing);
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我改過的 AI 項目'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('交還 Bot 維護'));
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
        section: NoteSection.pretrip,
      ),
    );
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

    expect(find.bySemanticsLabel(RegExp('Bot 維護')), findsOneWidget);
    expect(find.text('Bot 維護'), findsOneWidget);
    expect(find.bySemanticsLabel('AI 產生'), findsNothing);
    semantics.dispose();
  });
}
