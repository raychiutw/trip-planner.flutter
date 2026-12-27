import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/app_form_page.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_compact_date_field.dart';
import 'package:tripline/ui/tp_form.dart';
import 'package:tripline/ui/tp_inline_banner.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/trip_detail/notes/note_edit_sheet.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';

class _MockTripRepository extends Mock implements TripRepository {
  _MockTripRepository() {
    when(
      () => currentId(any()),
    ).thenAnswer((call) => call.positionalArguments.single as int);
  }
}

Future<void> _open(
  WidgetTester tester,
  _MockTripRepository repo, {
  required NoteSection section,
  Map<String, dynamic>? initialFields,
  int? rowId,
  int? version,
  bool managedByAi = false,
  bool canReassignToAi = false,
  DateTime? month,
  TripNotes notes = const TripNotes(),
  Size size = const Size(1200, 3200),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        tripNotesProvider('t1').overrideWith((ref) => Stream.value(notes)),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showNoteEditSheet(
                context,
                tripId: 't1',
                section: section,
                month: month,
                row: rowId == null
                    ? null
                    : NoteRow(
                        id: rowId,
                        version: version!,
                        fields: initialFields!,
                        managedByAi: managedByAi,
                        canReassignToAi: canReassignToAi,
                      ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<Finder> _show(
  WidgetTester tester,
  String key, {
  double delta = 120,
}) async {
  final target = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: find
        .descendant(
          of: find.byType(AppFormPage),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  return target;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

bool _canSave(WidgetTester tester) =>
    tester
        .widget<TpToolbarConfirmButton>(
          find.byKey(const ValueKey('note-edit-submit')),
        )
        .onPressed !=
    null;

void _stubUpdate(_MockTripRepository repo) => when(
  () => repo.updateNote(
    any(),
    seen: any(named: 'seen'),
    tripId: any(named: 'tripId'),
    rowId: any(named: 'rowId'),
    fields: any(named: 'fields'),
    expectedVersion: any(named: 'expectedVersion'),
  ),
).thenAnswer((_) async {});

void _stubCreate(_MockTripRepository repo) => when(
  () => repo.createNote(
    any(),
    tripId: any(named: 'tripId'),
    fields: any(named: 'fields'),
  ),
).thenAnswer((_) async {});

Map<String, dynamic> _updatedFields(_MockTripRepository repo) =>
    verify(
          () => repo.updateNote(
            any(),
            seen: any(named: 'seen'),
            tripId: 't1',
            rowId: 5,
            fields: captureAny(named: 'fields'),
            expectedVersion: 3,
          ),
        ).captured.single
        as Map<String, dynamic>;

void main() {
  setUpAll(() {
    registerFallbackValue(NoteSection.flights);
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(NoteMaintainer.human);
  });

  testWidgets('A17：輸入內容後欄位名稱仍固定在左邊（不是 placeholder）', (tester) async {
    await _open(tester, _MockTripRepository(), section: NoteSection.flights);
    final field = find.byKey(const ValueKey('note-field-flight_no'));
    final label = find.text('航班編號');
    final before = tester.getRect(label);
    await tester.enterText(field, 'BR123');
    await tester.pumpAndSettle();

    expect(tester.getRect(label), before);
    expect(
      before.right,
      lessThanOrEqualTo(tester.getRect(find.text('BR123')).left),
    );
  });

  group('欄位輸入屬性（keyboard／AutoFill／換行鍵）', () {
    TextField fieldOf(WidgetTester tester, String key) =>
        tester.widget<TextField>(find.byKey(ValueKey('note-field-$key')));

    testWidgets('電話：phone 鍵盤 + telephoneNumber AutoFill', (tester) async {
      await _open(tester, _MockTripRepository(), section: NoteSection.lodgings);
      final phone = fieldOf(tester, 'phone');
      expect(phone.keyboardType, TextInputType.phone);
      expect(phone.autofillHints, contains(AutofillHints.telephoneNumber));
      expect(phone.textInputAction, TextInputAction.next);
    });

    testWidgets('緊急聯絡 Email：email 鍵盤、關閉自動修正', (tester) async {
      await _open(
        tester,
        _MockTripRepository(),
        section: NoteSection.emergency,
      );
      final email = fieldOf(tester, 'email');
      expect(email.keyboardType, TextInputType.emailAddress);
      expect(email.autofillHints, contains(AutofillHints.email));
      expect(email.autocorrect, isFalse);
    });

    for (final (section, key) in [
      (NoteSection.flights, 'flight_no'),
      (NoteSection.lodgings, 'booking_no'),
      (NoteSection.reservations, 'reservation_no'),
    ]) {
      testWidgets('$key：全大寫、關閉自動修正', (tester) async {
        await _open(tester, _MockTripRepository(), section: section);
        final field = fieldOf(tester, key);
        expect(field.textCapitalization, TextCapitalization.characters);
        expect(field.autocorrect, isFalse);
      });
    }
  });

  for (final (section, requiredKey, lastKey, latestNotes)
      in <(NoteSection, String, String, TripNotes)>[
        (
          NoteSection.flights,
          'airline',
          'note-field-note',
          const TripNotes(
            flights: [
              TripFlight(id: 5, sortOrder: 0, version: 4, airline: '原值'),
            ],
          ),
        ),
        (
          NoteSection.lodgings,
          'name',
          'note-field-note',
          const TripNotes(
            lodgings: [
              TripLodging(id: 5, sortOrder: 0, version: 4, name: '原值'),
            ],
          ),
        ),
        (
          NoteSection.reservations,
          'title',
          'note-field-note',
          const TripNotes(
            reservations: [
              TripReservation(id: 5, sortOrder: 0, version: 4, title: '原值'),
            ],
          ),
        ),
        (
          NoteSection.pretrip,
          'title',
          'note-field-content',
          const TripNotes(
            pretripNotes: [
              TripPretripNote(id: 5, sortOrder: 0, version: 4, title: '原值'),
            ],
          ),
        ),
        (
          NoteSection.emergency,
          'name',
          'note-field-email',
          const TripNotes(
            emergencyContacts: [
              TripEmergencyContact(id: 5, sortOrder: 0, version: 4, name: '原值'),
            ],
          ),
        ),
      ]) {
    testWidgets('${section.name} 的失敗與 409 均保留草稿，重試可儲存', (tester) async {
      final repo = _MockTripRepository();
      var attempts = 0;
      when(
        () => repo.fetchFreshNotes('t1'),
      ).thenAnswer((_) async => latestNotes);
      when(
        () => repo.updateNote(
          any(),
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          rowId: any(named: 'rowId'),
          fields: any(named: 'fields'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) {
          throw const ApiError(status: 500, code: 'HTTP_500', message: '暫時失敗');
        }
        if (attempts == 2) {
          throw const ApiError(
            status: 409,
            code: 'STALE_ENTRY',
            message: '版本已更新',
          );
        }
      });
      await _open(
        tester,
        repo,
        section: section,
        initialFields: {requiredKey: '原值'},
        rowId: 5,
        version: 3,
        size: const Size(390, 844),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
      await tester.pumpAndSettle();

      expect((await _show(tester, lastKey)).hitTestable(), findsOneWidget);
      await _show(tester, 'note-field-$requiredKey', delta: -120);
      await tester.enterText(
        find.byKey(ValueKey('note-field-$requiredKey')),
        '我的草稿',
      );
      await tester.pump();
      for (final message in ['沒有存到，輸入的內容還在。請稍後再試。', '已載入最新版本。你的修改已保留，請再次儲存。']) {
        await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
        await tester.pumpAndSettle();
        expect(find.byType(TpInlineBanner).hitTestable(), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(find.text('我的草稿'), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
      await tester.pumpAndSettle();
      expect(attempts, 3);
      verify(
        () => repo.updateNote(
          section,
          tripId: 't1',
          rowId: 5,
          fields: {requiredKey: '我的草稿'},
          expectedVersion: 4,
          seen: any(named: 'seen'),
        ),
      ).called(1);
      expect(find.byKey(const ValueKey('note-edit-submit')), findsNothing);
      expect(find.text('open').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('create reservations：填欄位 + 選 enum → createNote', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.createNote(
        any(),
        tripId: any(named: 'tripId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});
    await _open(tester, repo, section: NoteSection.reservations);

    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '晚餐',
    );
    await _tap(tester, 'note-field-kind');
    await tester.tap(find.text('體驗'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();

    final fields =
        verify(
              () => repo.createNote(
                NoteSection.reservations,
                tripId: 't1',
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(fields['title'], '晚餐');
    expect(fields['kind'], 'experience');
  });

  testWidgets('create reservations：未動 kind → 預設 restaurant', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.createNote(
        any(),
        tripId: any(named: 'tripId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});
    await _open(tester, repo, section: NoteSection.reservations);

    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '午餐',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();

    final fields =
        verify(
              () => repo.createNote(
                any(),
                tripId: any(named: 'tripId'),
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(fields['kind'], 'restaurant');
  });

  testWidgets('integer party_size 轉 int', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.createNote(
        any(),
        tripId: any(named: 'tripId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});
    await _open(tester, repo, section: NoteSection.reservations);

    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '午餐',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-party_size')),
      '4',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();

    final fields =
        verify(
              () => repo.createNote(
                any(),
                tripId: any(named: 'tripId'),
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(fields['party_size'], 4);
    expect(fields['party_size'], isA<int>());
  });

  testWidgets('必填（reservations title）空 → 送出鈕 disabled', (tester) async {
    await _open(
      tester,
      _MockTripRepository(),
      section: NoteSection.reservations,
    );
    expect(_canSave(tester), isFalse);
  });

  testWidgets(
    'edit reservations：預填 + 改 title → updateNote(rowId, expectedVersion)',
    (tester) async {
      final repo = _MockTripRepository();
      when(
        () => repo.updateNote(
          any(),
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          rowId: any(named: 'rowId'),
          fields: any(named: 'fields'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenAnswer((_) async {});
      await _open(
        tester,
        repo,
        section: NoteSection.reservations,
        initialFields: const {
          'kind': 'restaurant',
          'title': '舊',
          'reserved_at': '',
          'party_size': 2,
          'reservation_no': '',
          'phone': '',
          'note': '',
        },
        rowId: 5,
        version: 3,
      );

      expect(find.widgetWithText(TextField, '舊'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('note-field-title')),
        '新',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
      await tester.pumpAndSettle();

      final fields =
          verify(
                () => repo.updateNote(
                  NoteSection.reservations,
                  tripId: 't1',
                  rowId: 5,
                  fields: captureAny(named: 'fields'),
                  expectedVersion: 3,
                  seen: any(named: 'seen'),
                ),
              ).captured.single
              as Map<String, dynamic>;
      expect(fields['title'], '新');
    },
  );

  testWidgets('409 後保留草稿並以最新版本再次儲存', (tester) async {
    final repo = _MockTripRepository();
    const latestNotes = TripNotes(
      reservations: [
        TripReservation(
          id: 5,
          sortOrder: 0,
          version: 4,
          title: '原標題',
          phone: '02-2345-6789',
        ),
      ],
    );
    when(() => repo.fetchFreshNotes('t1')).thenAnswer((_) async => latestNotes);
    when(
      () => repo.updateNote(
        any(),
        seen: any(named: 'seen'),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        fields: any(named: 'fields'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((invocation) async {
      if (invocation.namedArguments[#expectedVersion] != 4) {
        throw const ApiError(
          status: 409,
          code: 'STALE_ENTRY',
          message: '版本已更新',
        );
      }
    });

    await _open(
      tester,
      repo,
      section: NoteSection.reservations,
      initialFields: const {'title': '原標題'},
      rowId: 5,
      version: 3,
      notes: latestNotes,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '我的草稿',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('我的草稿'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    verify(
      () => repo.updateNote(
        NoteSection.reservations,
        seen: any(named: 'seen'),
        tripId: 't1',
        rowId: 5,
        fields: any(named: 'fields'),
        expectedVersion: 3,
      ),
    ).called(1);
    final retriedFields =
        verify(
              () => repo.updateNote(
                NoteSection.reservations,
                tripId: 't1',
                rowId: 5,
                fields: captureAny(named: 'fields'),
                expectedVersion: 4,
                seen: any(named: 'seen'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(retriedFields, {'title': '我的草稿'});
    expect(find.text('編輯預訂'), findsNothing);
  });

  testWidgets('同欄位衝突須確認覆蓋，取消時保留草稿', (tester) async {
    final repo = _MockTripRepository();
    when(() => repo.fetchFreshNotes('t1')).thenAnswer(
      (_) async => const TripNotes(
        reservations: [
          TripReservation(id: 5, sortOrder: 0, version: 4, title: '協作者標題'),
        ],
      ),
    );
    when(
      () => repo.updateNote(
        any(),
        seen: any(named: 'seen'),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        fields: any(named: 'fields'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((invocation) async {
      if (invocation.namedArguments[#expectedVersion] == 3) {
        throw const ApiError(
          status: 409,
          code: 'STALE_ENTRY',
          message: '版本已更新',
        );
      }
    });

    await _open(
      tester,
      repo,
      section: NoteSection.reservations,
      initialFields: const {'title': '原標題'},
      rowId: 5,
      version: 3,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '我的草稿',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('協作者也修改了名稱。\n繼續會以你的版本覆蓋對方的版本。'), findsOneWidget);
    await tester.tap(find.text('繼續編輯'));
    await tester.pumpAndSettle();
    expect(find.text('我的草稿'), findsOneWidget);
    verifyNever(
      () => repo.updateNote(
        NoteSection.reservations,
        seen: any(named: 'seen'),
        tripId: 't1',
        rowId: 5,
        fields: any(named: 'fields'),
        expectedVersion: 4,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('保留你的版本？'), findsOneWidget);
    expect(find.text('協作者也修改了名稱。\n繼續會以你的版本覆蓋對方的版本。'), findsOneWidget);
    await tester.tap(find.text('保留我的版本'));
    await tester.pumpAndSettle();
    verify(
      () => repo.updateNote(
        NoteSection.reservations,
        tripId: 't1',
        rowId: 5,
        fields: {'title': '我的草稿'},
        expectedVersion: 4,
        seen: any(named: 'seen'),
      ),
    ).called(1);
    expect(find.text('編輯預訂'), findsNothing);
  });

  testWidgets('409 後最新版本讀取失敗可重試且不丟草稿', (tester) async {
    final repo = _MockTripRepository();
    var fetchCount = 0;
    when(() => repo.fetchFreshNotes('t1')).thenAnswer((_) async {
      fetchCount++;
      if (fetchCount == 1) {
        throw const ApiError(status: 500, code: 'HTTP_500', message: '暫時失敗');
      }
      return const TripNotes(
        reservations: [
          TripReservation(id: 5, sortOrder: 0, version: 4, title: '原標題'),
        ],
      );
    });
    when(
      () => repo.updateNote(
        any(),
        seen: any(named: 'seen'),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        fields: any(named: 'fields'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((invocation) async {
      if (invocation.namedArguments[#expectedVersion] == 3) {
        throw const ApiError(
          status: 409,
          code: 'STALE_ENTRY',
          message: '版本已更新',
        );
      }
    });

    await _open(
      tester,
      repo,
      section: NoteSection.reservations,
      initialFields: const {'title': '原標題'},
      rowId: 5,
      version: 3,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '我的草稿',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('無法載入最新版本。你的修改已保留，請重試。'), findsOneWidget);
    expect(find.text('我的草稿'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TpInlineBanner),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('編輯預訂'), findsNothing);
    expect(fetchCount, 2);
  });

  testWidgets('409 後原筆記已刪除可明確另存草稿為新筆記', (tester) async {
    final repo = _MockTripRepository();
    when(
      () => repo.fetchFreshNotes('t1'),
    ).thenAnswer((_) async => const TripNotes());
    when(
      () => repo.updateNote(
        any(),
        seen: any(named: 'seen'),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        fields: any(named: 'fields'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenThrow(
      const ApiError(status: 409, code: 'STALE_ENTRY', message: '版本已更新'),
    );
    when(
      () => repo.createNote(
        any(),
        tripId: any(named: 'tripId'),
        fields: any(named: 'fields'),
      ),
    ).thenAnswer((_) async {});

    await _open(
      tester,
      repo,
      section: NoteSection.reservations,
      initialFields: const {'title': '原標題'},
      rowId: 5,
      version: 3,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-title')),
      '我的草稿',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    expect(find.text('這筆筆記已被刪除。你的修改仍在表單中。'), findsOneWidget);
    expect(find.text('我的草稿'), findsOneWidget);
    await tester.tap(find.text('另存為新筆記'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
    await tester.pumpAndSettle();
    final fields =
        verify(
              () => repo.createNote(
                NoteSection.reservations,
                tripId: 't1',
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(fields['title'], '我的草稿');
    expect(find.text('編輯預訂'), findsNothing);
  });

  testWidgets('航班的航空公司與航班編號至少填一個才能加入', (tester) async {
    final repo = _MockTripRepository();
    _stubCreate(repo);
    await _open(tester, repo, section: NoteSection.flights);
    expect(find.text('新增航班'), findsOneWidget);
    expect(find.text('和編號至少填一個'), findsOneWidget);
    expect(_canSave(tester), isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('note-field-airline')),
      '長榮航空',
    );
    await tester.pump();
    expect(_canSave(tester), isTrue);
    await tester.enterText(
      find.byKey(const ValueKey('note-field-airline')),
      '',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-flight_no')),
      'NH1863',
    );
    await tester.pump();
    expect(_canSave(tester), isTrue);
    expect(find.byTooltip('加入'), findsOneWidget);

    await _tap(tester, 'note-edit-submit');
    final fields =
        verify(
              () => repo.createNote(
                NoteSection.flights,
                tripId: 't1',
                fields: captureAny(named: 'fields'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(fields['flight_no'], 'NH1863');
    expect(fields['airline'], '');
  });

  testWidgets('舊航班只有編號也能改別的欄位', (tester) async {
    final repo = _MockTripRepository();
    _stubUpdate(repo);
    await _open(
      tester,
      repo,
      section: NoteSection.flights,
      initialFields: const {'airline': '', 'flight_no': 'NH1863'},
      rowId: 5,
      version: 3,
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-field-cabin_class')),
      '經濟艙',
    );
    await tester.pump();
    await _tap(tester, 'note-edit-submit');
    expect(_updatedFields(repo), {'cabin_class': '經濟艙'});
  });

  group('行前須知的舊分類', () {
    const old = {'section': '證件', 'title': '護照', 'content': '效期六個月'};

    testWidgets('表單不顯示分類，修改時不送出分類', (tester) async {
      final repo = _MockTripRepository();
      _stubUpdate(repo);
      await _open(
        tester,
        repo,
        section: NoteSection.pretrip,
        initialFields: old,
        rowId: 5,
        version: 3,
      );
      expect(find.text('分類'), findsNothing);
      expect(find.text('證件'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('note-field-content')),
        '效期至少六個月',
      );
      await tester.pump();
      await _tap(tester, 'note-edit-submit');
      expect(_updatedFields(repo), {'content': '效期至少六個月'});
    });

    testWidgets('原本那筆被刪除後另存，分類一起留著', (tester) async {
      final repo = _MockTripRepository();
      _stubCreate(repo);
      when(
        () => repo.updateNote(
          any(),
          seen: any(named: 'seen'),
          tripId: any(named: 'tripId'),
          rowId: any(named: 'rowId'),
          fields: any(named: 'fields'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenThrow(
        const ApiError(status: 409, code: 'STALE_ENTRY', message: '版本已更新'),
      );
      when(
        () => repo.fetchFreshNotes('t1'),
      ).thenAnswer((_) async => const TripNotes());
      await _open(
        tester,
        repo,
        section: NoteSection.pretrip,
        initialFields: old,
        rowId: 5,
        version: 3,
      );
      await tester.enterText(
        find.byKey(const ValueKey('note-field-title')),
        '護照效期',
      );
      await tester.pump();
      await _tap(tester, 'note-edit-submit');
      await tester.tap(find.text('另存為新筆記'));
      await tester.pumpAndSettle();
      await _tap(tester, 'note-edit-submit');
      verify(
        () => repo.createNote(
          NoteSection.pretrip,
          tripId: 't1',
          fields: {'section': '證件', 'title': '護照效期', 'content': '效期六個月'},
        ),
      ).called(1);
    });
  });

  group('日期與時間', () {
    testWidgets('在欄位下方展開，不另開視窗；只選日期也能存', (tester) async {
      final repo = _MockTripRepository();
      _stubUpdate(repo);
      await _open(
        tester,
        repo,
        section: NoteSection.flights,
        initialFields: const {'airline': '長榮航空'},
        rowId: 5,
        version: 3,
        month: DateTime(2027, 7),
      );
      await _tap(tester, 'note-date-depart_at');
      final calendar = find.byType(CalendarDatePicker);
      expect(
        find.descendant(of: find.byType(AppFormPage), matching: calendar),
        findsOneWidget,
      );
      expect(
        tester.getRect(calendar).top,
        greaterThanOrEqualTo(
          tester
              .getRect(find.byKey(const ValueKey('note-date-depart_at')))
              .bottom,
        ),
      );
      expect(find.text('July 2027'), findsOneWidget, reason: '先翻到行程第一天的月份');

      await tester.tap(find.text('3'));
      await tester.pumpAndSettle();
      await _tap(tester, 'note-edit-submit');
      expect(_updatedFields(repo), {'depart_at': '2027-07-03'});
    });

    testWidgets('行程月份不會被標成今天', (tester) async {
      await _open(
        tester,
        _MockTripRepository(),
        section: NoteSection.flights,
        month: DateTime(2027, 7, 12),
      );
      await _tap(tester, 'note-date-depart_at');
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('Today')), findsNothing);
      semantics.dispose();
    });

    testWidgets('出發與抵達的日期讀屏名稱不同', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, _MockTripRepository(), section: NoteSection.flights);
      for (final name in ['出發日期', '出發時間', '抵達日期', '抵達時間']) {
        expect(find.bySemanticsLabel(RegExp(name)), findsOneWidget);
      }
      semantics.dispose();
    });

    testWidgets('清除時間留下日期，再清除日期就是空白', (tester) async {
      final repo = _MockTripRepository();
      _stubUpdate(repo);
      await _open(
        tester,
        repo,
        section: NoteSection.flights,
        initialFields: const {
          'airline': '長榮航空',
          'depart_at': '2026-04-01 08:30',
          'arrive_at': '2026-04-01T11:00',
        },
        rowId: 5,
        version: 3,
      );
      expect(
        tester
            .getRect(find.byKey(const ValueKey('note-date-clear-depart_at')))
            .right,
        closeTo(
          tester
              .getRect(find.byKey(const ValueKey('note-date-depart_at')))
              .left,
          TpSpacing.s2,
        ),
        reason: '清除鈕緊鄰它要清除的值',
      );
      await _tap(tester, 'note-time-clear-depart_at');
      await _tap(tester, 'note-time-clear-arrive_at');
      await _tap(tester, 'note-date-clear-arrive_at');
      expect(
        tester
            .widgetList<TpCompactDateField>(find.byType(TpCompactDateField))
            .map((field) => field.value),
        [DateTime(2026, 4), null],
      );
      await _tap(tester, 'note-edit-submit');
      expect(_updatedFields(repo), {
        'depart_at': '2026-04-01',
        'arrive_at': '',
      });
    });
  });

  testWidgets('沒有改過內容按 ✓ 直接關閉，不送出', (tester) async {
    final repo = _MockTripRepository();
    await _open(
      tester,
      repo,
      section: NoteSection.flights,
      initialFields: const {'airline': '長榮航空', 'depart_at': '2026-04-01 08:30'},
      rowId: 5,
      version: 3,
    );
    await _tap(tester, 'note-edit-submit');
    expect(find.byType(AppFormPage), findsNothing);
    verifyZeroInteractions(repo);
  });

  testWidgets('有未儲存內容按 ✕ 會詢問，選捨棄才關閉', (tester) async {
    final repo = _MockTripRepository();
    await _open(tester, repo, section: NoteSection.lodgings);
    await tester.enterText(
      find.byKey(const ValueKey('note-field-name')),
      '那霸海濱飯店',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AppFormPage), findsOneWidget);
    await tester.tap(find.text('捨棄變更'));
    await tester.pumpAndSettle();
    expect(find.byType(AppFormPage), findsNothing);
    verifyZeroInteractions(repo);
  });

  testWidgets('最下方可刪除，確認後才送出；失敗留在表單', (tester) async {
    final repo = _MockTripRepository();
    var attempts = 0;
    when(
      () => repo.deleteNote(
        any(),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        expectedVersion: any(named: 'expectedVersion'),
        seen: any(named: 'seen'),
      ),
    ).thenAnswer((_) async {
      if (attempts++ == 0) {
        throw const ApiError(status: 500, code: 'HTTP_500', message: 'x');
      }
    });
    await _open(
      tester,
      repo,
      section: NoteSection.flights,
      initialFields: const {'flight_no': 'NH1863'},
      rowId: 5,
      version: 3,
    );
    await _show(tester, 'note-delete');
    await _tap(tester, 'note-delete');
    expect(find.text('刪除航班？'), findsOneWidget);
    expect(find.text('「NH1863」會永久刪除，無法復原。'), findsOneWidget);
    verifyNever(
      () => repo.deleteNote(
        any(),
        tripId: any(named: 'tripId'),
        rowId: any(named: 'rowId'),
        expectedVersion: any(named: 'expectedVersion'),
        seen: any(named: 'seen'),
      ),
    );
    await tester.tap(find.text('刪除航班').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('沒有刪除'), findsOneWidget);
    expect(find.byType(AppFormPage), findsOneWidget);

    await _show(tester, 'note-delete');
    await _tap(tester, 'note-delete');
    await tester.tap(find.text('刪除航班').last);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormPage), findsNothing);
    expect(attempts, 2);
  });

  group('刪除時旅伴剛改過', () {
    late _MockTripRepository repo;
    late List<int> sentVersions;

    setUp(() {
      repo = _MockTripRepository();
      sentVersions = [];
      when(
        () => repo.deleteNote(
          any(),
          tripId: any(named: 'tripId'),
          rowId: any(named: 'rowId'),
          expectedVersion: any(named: 'expectedVersion'),
          seen: any(named: 'seen'),
        ),
      ).thenAnswer((call) async {
        final version = call.namedArguments[#expectedVersion] as int;
        sentVersions.add(version);
        if (version < 4) {
          throw const ApiError(status: 409, code: 'STALE_ENTRY', message: 'x');
        }
      });
    });

    Future<void> pressDelete(WidgetTester tester) async {
      await _show(tester, 'note-delete');
      await _tap(tester, 'note-delete');
      await tester.tap(find.text('刪除航班').last);
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester) => _open(
      tester,
      repo,
      section: NoteSection.flights,
      initialFields: const TripFlight(
        id: 5,
        sortOrder: 0,
        version: 3,
        flightNo: 'NH1863',
      ).toEditFields(),
      rowId: 5,
      version: 3,
    );

    testWidgets('說明改了哪一欄且沒有刪除，再按一次就刪除', (tester) async {
      when(() => repo.fetchFreshNotes(any())).thenAnswer(
        (_) async => const TripNotes(
          flights: [
            TripFlight(
              id: 5,
              sortOrder: 0,
              version: 4,
              flightNo: 'NH1863',
              note: '旅伴的',
            ),
          ],
        ),
      );
      await open(tester);
      await pressDelete(tester);
      expect(find.text('沒有刪除。協作者剛修改了備註，仍要刪除請再按一次。'), findsOneWidget);
      expect(find.byType(AppFormPage), findsOneWidget);

      await pressDelete(tester);
      expect(find.byType(AppFormPage), findsNothing);
      expect(sentVersions, [3, 4]);
    });

    testWidgets('視窗還拿著臨時編號：以伺服器編號找到最新內容，不誤報已刪除', (tester) async {
      when(() => repo.currentId(-8)).thenReturn(5);
      when(() => repo.fetchFreshNotes(any())).thenAnswer(
        (_) async => const TripNotes(
          flights: [
            TripFlight(id: 5, sortOrder: 0, version: 4, flightNo: 'NH1'),
          ],
        ),
      );
      await _open(
        tester,
        repo,
        section: NoteSection.flights,
        initialFields: const TripFlight(
          id: -8,
          sortOrder: 0,
          version: 0,
          flightNo: 'NH1863',
        ).toEditFields(),
        rowId: -8,
        version: 0,
      );
      await pressDelete(tester);
      expect(find.text('沒有刪除。協作者剛修改了航班編號，仍要刪除請再按一次。'), findsOneWidget);
    });

    testWidgets('讀不到最新內容：說明沒有刪除', (tester) async {
      when(() => repo.fetchFreshNotes(any())).thenThrow(Exception('x'));
      await open(tester);
      await pressDelete(tester);
      expect(find.text('沒有刪除。這一則剛被更新過，請關閉後重新打開再試。'), findsOneWidget);
    });

    testWidgets('那一則已經不在：當作刪除完成', (tester) async {
      when(
        () => repo.fetchFreshNotes(any()),
      ).thenAnswer((_) async => const TripNotes());
      await open(tester);
      await pressDelete(tester);
      expect(find.byType(AppFormPage), findsNothing);
      expect(find.text('已刪除'), findsOneWidget);
    });
  });

  testWidgets('新增時沒有刪除', (tester) async {
    await _open(tester, _MockTripRepository(), section: NoteSection.flights);
    expect(find.byKey(const ValueKey('note-delete')), findsNothing);
  });

  group('Bot 維護', () {
    void stubReassign(_MockTripRepository repo, [Exception? error]) =>
        when(
          () => repo.setNoteMaintainer(
            any(),
            tripId: any(named: 'tripId'),
            rowId: any(named: 'rowId'),
            managedBy: any(named: 'managedBy'),
            expectedVersion: any(named: 'expectedVersion'),
          ),
        ).thenAnswer((_) async {
          if (error != null) throw error;
        });

    Future<void> open(
      WidgetTester tester,
      _MockTripRepository repo, {
      bool managedByAi = false,
      bool canReassignToAi = true,
    }) => _open(
      tester,
      repo,
      section: NoteSection.pretrip,
      initialFields: const {'title': '護照', 'content': 'x'},
      rowId: 5,
      version: 3,
      managedByAi: managedByAi,
      canReassignToAi: canReassignToAi,
    );

    testWidgets('改過的 Bot 筆記可以交還', (tester) async {
      final repo = _MockTripRepository();
      stubReassign(repo);
      await open(tester, repo);
      await _tap(tester, 'note-reassign');
      expect(find.byType(AppFormPage), findsNothing);
      verify(
        () => repo.setNoteMaintainer(
          NoteSection.pretrip,
          tripId: 't1',
          rowId: 5,
          managedBy: NoteMaintainer.ai,
          expectedVersion: 3,
        ),
      ).called(1);
    });

    testWidgets('有未儲存內容時不能交還，並說明原因', (tester) async {
      final repo = _MockTripRepository();
      await open(tester, repo);
      await tester.enterText(
        find.byKey(const ValueKey('note-field-title')),
        '護照效期',
      );
      await tester.pumpAndSettle();
      expect(find.text('先儲存或捨棄變更，才能交還。'), findsOneWidget);
      expect(
        tester
            .widget<TpFormRow>(find.byKey(const ValueKey('note-reassign')))
            .enabled,
        isFalse,
      );
      await _tap(tester, 'note-reassign');
      verifyZeroInteractions(repo);
    });

    testWidgets('交還撞到新版時留在表單，用中文說明', (tester) async {
      final repo = _MockTripRepository();
      stubReassign(
        repo,
        const ApiError(
          status: 409,
          code: 'NOTES_AI_JOB_STALE',
          message: 'note maintainer version changed',
        ),
      );
      await open(tester, repo);
      await _tap(tester, 'note-reassign');
      expect(find.textContaining('沒有交還。這一則剛被更新過'), findsOneWidget);
      expect(find.textContaining('maintainer'), findsNothing);
      expect(find.text('護照'), findsOneWidget);
    });

    testWidgets('純人工建立的筆記沒有交還', (tester) async {
      await open(tester, _MockTripRepository(), canReassignToAi: false);
      expect(find.byKey(const ValueKey('note-reassign')), findsNothing);
    });

    testWidgets('修改 Bot 維護的筆記後說明已轉人工', (tester) async {
      final repo = _MockTripRepository();
      _stubUpdate(repo);
      await open(tester, repo, managedByAi: true, canReassignToAi: false);
      await tester.enterText(
        find.byKey(const ValueKey('note-field-title')),
        '護照效期',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('note-edit-submit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('已改為人工維護，Bot 不會覆蓋此項目'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  for (final (size, bottom) in [
    (const Size(390, 844), true),
    (const Size(834, 1194), false),
  ]) {
    testWidgets('${size.width.toInt()} 寬：${bottom ? '底部' : '置中'}視窗', (
      tester,
    ) async {
      await _open(
        tester,
        _MockTripRepository(),
        section: NoteSection.flights,
        size: size,
      );
      final page = tester.getRect(find.byType(AppFormPage));
      if (bottom) {
        expect(page.width, closeTo(size.width, 0.1));
        expect(page.bottom, closeTo(size.height, 0.1));
      } else {
        expect(page.width, lessThan(size.width));
        expect(page.center.dx, closeTo(size.width / 2, 0.5));
        expect(page.bottom, lessThan(size.height));
      }
    });
  }
}
