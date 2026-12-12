import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';

void main() {
  _exclusionTests();

  _noteMaintenanceTests();

  group('筆記來源 Bot', () {
    const bot = {'botName': 'MuseBot', 'botWrittenAt': '2026-12-11 08:00:00'};

    test('五種筆記都解析 Bot 名稱與寫入時間', () {
      final sources = [
        TripFlight.fromJson({'id': 1, ...bot}).botSource,
        TripLodging.fromJson({'id': 1, ...bot}).botSource,
        TripReservation.fromJson({'id': 1, ...bot}).botSource,
        TripPretripNote.fromJson({'id': 1, ...bot}).botSource,
        TripEmergencyContact.fromJson({'id': 1, ...bot}).botSource,
      ];

      for (final source in sources) {
        expect(source?.name, 'MuseBot');
        expect(source?.writtenAt, '2026-12-11 08:00:00');
      }
    });

    test('人工項目沒有來源 Bot', () {
      expect(TripFlight.fromJson({'id': 1}).botSource, isNull);
      expect(
        TripPretripNote.fromJson({
          'id': 1,
          'botName': null,
          'botWrittenAt': null,
        }).botSource,
        isNull,
      );
      expect(
        TripLodging.fromJson({'id': 1, 'botName': '  '}).botSource,
        isNull,
      );
    });
  });

  group('TripFlight.fromJson', () {
    test('解析完整欄位', () {
      final flight = TripFlight.fromJson({
        'id': 1,
        'sortOrder': 1,
        'version': 2,
        'airline': '長榮航空',
        'flightNo': 'BR112',
        'cabinClass': '經濟艙',
        'departAirport': 'TPE',
        'arriveAirport': 'OKA',
        'departAt': '2026-04-23T08:30',
        'arriveAt': '2026-04-23T11:00',
        'note': '靠窗座位',
      });

      expect(flight.id, 1);
      expect(flight.sortOrder, 1);
      expect(flight.version, 2);
      expect(flight.airline, '長榮航空');
      expect(flight.flightNo, 'BR112');
      expect(flight.cabinClass, '經濟艙');
      expect(flight.departAirport, 'TPE');
      expect(flight.arriveAirport, 'OKA');
      expect(flight.departAt, '2026-04-23T08:30');
      expect(flight.arriveAt, '2026-04-23T11:00');
      expect(flight.note, '靠窗座位');
    });

    test('文字欄位缺漏時預設空字串', () {
      final flight = TripFlight.fromJson({
        'id': 2,
        'sortOrder': 1,
        'version': 1,
      });

      expect(flight.airline, '');
      expect(flight.flightNo, '');
      expect(flight.cabinClass, '');
      expect(flight.departAirport, '');
      expect(flight.arriveAirport, '');
      expect(flight.departAt, '');
      expect(flight.arriveAt, '');
      expect(flight.note, '');
    });
  });

  group('TripLodging.fromJson', () {
    test('解析完整欄位含 dayId', () {
      final lodging = TripLodging.fromJson({
        'id': 11,
        'sortOrder': 1,
        'version': 1,
        'dayId': 101,
        'name': '海濱飯店',
        'address': '沖繩縣北谷町',
        'checkInAt': '2026-04-23T15:00',
        'checkOutAt': '2026-04-25T11:00',
        'bookingNo': 'BK-9988',
        'phone': '+81-98-000-0000',
        'note': '高樓層',
      });

      expect(lodging.id, 11);
      expect(lodging.dayId, 101);
      expect(lodging.name, '海濱飯店');
      expect(lodging.address, '沖繩縣北谷町');
      expect(lodging.checkInAt, '2026-04-23T15:00');
      expect(lodging.checkOutAt, '2026-04-25T11:00');
      expect(lodging.bookingNo, 'BK-9988');
      expect(lodging.phone, '+81-98-000-0000');
      expect(lodging.note, '高樓層');
    });

    test('dayId nullable、文字欄位缺漏預設空字串', () {
      final lodging = TripLodging.fromJson({
        'id': 12,
        'sortOrder': 2,
        'version': 1,
      });

      expect(lodging.dayId, isNull);
      expect(lodging.name, '');
      expect(lodging.address, '');
      expect(lodging.note, '');
    });
  });

  group('TripReservation.fromJson', () {
    test('解析完整欄位', () {
      final reservation = TripReservation.fromJson({
        'id': 21,
        'sortOrder': 1,
        'version': 1,
        'kind': 'restaurant',
        'title': '燒肉乃我那霸',
        'reservedAt': '2026-04-24T18:30',
        'partySize': 4,
        'reservationNo': 'R-777',
        'phone': '+81-98-111-1111',
        'note': '需訂金',
      });

      expect(reservation.kind, 'restaurant');
      expect(reservation.title, '燒肉乃我那霸');
      expect(reservation.reservedAt, '2026-04-24T18:30');
      expect(reservation.partySize, 4);
      expect(reservation.reservationNo, 'R-777');
      expect(reservation.phone, '+81-98-111-1111');
      expect(reservation.note, '需訂金');
    });

    test('partySize 缺漏預設 0、kind 缺漏預設 restaurant', () {
      final reservation = TripReservation.fromJson({
        'id': 22,
        'sortOrder': 1,
        'version': 1,
      });

      expect(reservation.partySize, 0);
      expect(reservation.kind, 'restaurant');
      expect(reservation.title, '');
    });
  });

  group('TripPretripNote.fromJson', () {
    test('aiGenerated 0/1 轉 bool', () {
      final aiNote = TripPretripNote.fromJson({
        'id': 31,
        'sortOrder': 1,
        'version': 1,
        'section': '貨幣',
        'title': '日幣兌換',
        'content': '機場匯率較差',
        'aiGenerated': 1,
      });
      final manualNote = TripPretripNote.fromJson({
        'id': 32,
        'sortOrder': 2,
        'version': 1,
        'aiGenerated': 0,
      });

      expect(aiNote.section, '貨幣');
      expect(aiNote.title, '日幣兌換');
      expect(aiNote.content, '機場匯率較差');
      expect(aiNote.aiGenerated, isTrue);
      expect(manualNote.aiGenerated, isFalse);
      expect(manualNote.section, '');
    });
  });

  group('TripEmergencyContact.fromJson', () {
    test('解析完整欄位，aiGenerated true 也支援', () {
      final contact = TripEmergencyContact.fromJson({
        'id': 41,
        'sortOrder': 1,
        'version': 1,
        'name': '台北駐日經濟文化代表處',
        'relationship': '官方機構',
        'phone': '+81-3-3280-7811',
        'email': 'help@example.org',
        'kind': 'embassy',
        'aiGenerated': true,
      });

      expect(contact.name, '台北駐日經濟文化代表處');
      expect(contact.relationship, '官方機構');
      expect(contact.phone, '+81-3-3280-7811');
      expect(contact.email, 'help@example.org');
      expect(contact.kind, 'embassy');
      expect(contact.aiGenerated, isTrue);
    });

    test('kind 缺漏預設 other、aiGenerated 缺漏預設 false', () {
      final contact = TripEmergencyContact.fromJson({
        'id': 42,
        'sortOrder': 1,
        'version': 1,
      });

      expect(contact.kind, 'other');
      expect(contact.aiGenerated, isFalse);
      expect(contact.name, '');
    });
  });

  group('TripNotes.fromJson', () {
    test('聚合 5 區清單', () {
      final notes = TripNotes.fromJson({
        'flights': [
          {'id': 1, 'sortOrder': 1, 'version': 1, 'airline': '長榮航空'},
        ],
        'lodgings': [
          {'id': 11, 'sortOrder': 1, 'version': 1, 'name': '海濱飯店'},
        ],
        'reservations': [
          {'id': 21, 'sortOrder': 1, 'version': 1, 'title': '燒肉'},
        ],
        'pretripNotes': [
          {'id': 31, 'sortOrder': 1, 'version': 1, 'section': '簽證'},
        ],
        'emergencyContacts': [
          {'id': 41, 'sortOrder': 1, 'version': 1, 'name': '保險公司'},
        ],
      });

      expect(notes.flights, hasLength(1));
      expect(notes.flights.first.airline, '長榮航空');
      expect(notes.lodgings, hasLength(1));
      expect(notes.lodgings.first.name, '海濱飯店');
      expect(notes.reservations, hasLength(1));
      expect(notes.reservations.first.title, '燒肉');
      expect(notes.pretripNotes, hasLength(1));
      expect(notes.pretripNotes.first.section, '簽證');
      expect(notes.emergencyContacts, hasLength(1));
      expect(notes.emergencyContacts.first.name, '保險公司');
    });

    test('5 區全部缺漏時各自預設空清單', () {
      final notes = TripNotes.fromJson({});

      expect(notes.flights, isEmpty);
      expect(notes.lodgings, isEmpty);
      expect(notes.reservations, isEmpty);
      expect(notes.pretripNotes, isEmpty);
      expect(notes.emergencyContacts, isEmpty);
    });

    test('依區域與 id 找到五種筆記的最新版編輯欄位', () {
      const notes = TripNotes(
        flights: [TripFlight(id: 1, sortOrder: 0, version: 2, airline: '航班')],
        lodgings: [TripLodging(id: 2, sortOrder: 0, version: 3, name: '住宿')],
        reservations: [
          TripReservation(id: 3, sortOrder: 0, version: 4, title: '預訂'),
        ],
        pretripNotes: [
          TripPretripNote(id: 4, sortOrder: 0, version: 5, title: '行前'),
        ],
        emergencyContacts: [
          TripEmergencyContact(id: 5, sortOrder: 0, version: 6, name: '聯絡'),
        ],
      );

      expect(notes.editableRow(NoteSection.flights, 1)?.version, 2);
      expect(
        notes.editableRow(NoteSection.flights, 1)?.fields['airline'],
        '航班',
      );
      expect(notes.editableRow(NoteSection.lodgings, 2)?.fields['name'], '住宿');
      expect(
        notes.editableRow(NoteSection.reservations, 3)?.fields['title'],
        '預訂',
      );
      expect(notes.editableRow(NoteSection.pretrip, 4)?.fields['title'], '行前');
      expect(notes.editableRow(NoteSection.emergency, 5)?.fields['name'], '聯絡');
      expect(notes.editableRow(NoteSection.emergency, 1), isNull);
    });
  });

  group('toEditFields（edit 預填用,snake_case key）', () {
    test('TripFlight', () {
      const flight = TripFlight(
        id: 1,
        sortOrder: 0,
        version: 1,
        airline: 'IT',
        flightNo: 'IT232',
        departAt: '2026-04-23T08:30',
      );
      final fields = flight.toEditFields();
      expect(fields['airline'], 'IT');
      expect(fields['flight_no'], 'IT232');
      expect(fields['depart_at'], '2026-04-23T08:30');
      expect(fields.containsKey('note'), isTrue);
    });

    test('TripReservation（含 enum kind + int party_size）', () {
      const reservation = TripReservation(
        id: 5,
        sortOrder: 0,
        version: 2,
        kind: 'experience',
        title: '潛水',
        partySize: 4,
        reservationNo: 'R-1',
      );
      final fields = reservation.toEditFields();
      expect(fields['kind'], 'experience');
      expect(fields['title'], '潛水');
      expect(fields['party_size'], 4);
      expect(fields['reservation_no'], 'R-1');
    });
  });
}

void _noteMaintenanceTests() {
  group('筆記列的 origin / managedBy / semanticKey（後端 migration 0091）', () {
    test('TripPretripNote 解析三個新欄位', () {
      final note = TripPretripNote.fromJson(const {
        'id': 1,
        'sortOrder': 0,
        'version': 2,
        'section': 'general',
        'title': '插座',
        'content': 'A 型',
        'origin': 'ai',
        'managedBy': 'human',
        'semanticKey': 'power-socket',
      });
      expect(note.origin, NoteMaintainer.ai);
      expect(note.managedBy, NoteMaintainer.human);
      expect(note.semanticKey, 'power-socket');
      expect(note.canReassignToAi, isTrue, reason: '原本 AI 產生、現在人工維護 —— 這種才能交還');
    });

    test('缺漏一律預設 human（安全側）', () {
      // 離線樂觀寫入建立的列沒有這三個欄位。
      final note = TripPretripNote.fromJson(const {'id': 1, 'title': 'x'});
      expect(note.origin, NoteMaintainer.human);
      expect(note.managedBy, NoteMaintainer.human);
      expect(note.semanticKey, isNull);
      expect(note.canReassignToAi, isFalse, reason: '純人工永遠不可交還');
      expect(note.showsAiBadge, isFalse);
    });

    test('未知值不當成 ai', () {
      final note = TripPretripNote.fromJson(const {
        'id': 1,
        'origin': 'robot',
        'managedBy': 'robot',
      });
      expect(note.origin, NoteMaintainer.human);
      expect(note.managedBy, NoteMaintainer.human);
    });

    test('目前由 AI 維護才顯示標記', () {
      final aiManaged = TripEmergencyContact.fromJson(const {
        'id': 1,
        'origin': 'ai',
        'managedBy': 'ai',
      });
      expect(aiManaged.showsAiBadge, isTrue);
      expect(aiManaged.canReassignToAi, isFalse, reason: '已經是 AI 維護,不用交還');

      final edited = TripEmergencyContact.fromJson(const {
        'id': 2,
        'origin': 'ai',
        'managedBy': 'human',
      });
      expect(edited.showsAiBadge, isFalse, reason: '改過就不再標成 AI 維護');
    });
  });
}

void _exclusionTests() {
  group(
    'TripNoteExclusion.fromJson（後端 GET .../exclusions 回 {items:[...]}）',
    () {
      test('解析完整欄位', () {
        final list = TripNoteExclusion.listFromJson(const {
          'items': [
            {
              'id': 3,
              'docType': 'tips',
              'semanticKey': 'power-socket',
              'label': '插座與電壓',
              'deletedAt': '2026-07-28T09:00:00Z',
            },
          ],
        });
        expect(list, hasLength(1));
        final e = list.single;
        expect(e.id, 3);
        expect(e.docType, NoteGenerationType.tips);
        expect(e.semanticKey, 'power-socket');
        expect(e.label, '插座與電壓');
        // 時間存字串不轉 DateTime(全專案慣例)。
        expect(e.deletedAt, '2026-07-28T09:00:00Z');
      });

      test('items 缺漏回空 list,欄位缺漏有容錯', () {
        expect(TripNoteExclusion.listFromJson(const {}), isEmpty);
        final e = TripNoteExclusion.fromJson(const {'id': 1});
        expect(e.label, isEmpty);
        expect(e.deletedAt, isNull);
        expect(e.docType, isNull);
      });
    },
  );
}
