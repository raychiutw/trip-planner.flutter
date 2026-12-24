/// 行程筆記 models（`GET /trips/:id/notes` 5 區聚合）。
/// 5 個 row class 共通欄位：id / sortOrder / version；文字欄位 DB 為
/// `NOT NULL DEFAULT ''`，缺漏時預設空字串。
library;

import 'note_section.dart';

/// 列上的來源 Bot：寫入這一列的 Bot 名稱與寫入時間（後端 `botName`／`botWrittenAt`）。
class NoteBotSource {
  const NoteBotSource({required this.name, this.writtenAt});

  final String name;
  final String? writtenAt;

  static NoteBotSource? fromJson(Map<String, dynamic> json) {
    final name = (json['botName'] as String?)?.trim();
    if (name == null || name.isEmpty) return null;
    final writtenAt = (json['botWrittenAt'] as String?)?.trim();
    return NoteBotSource(
      name: name,
      writtenAt: writtenAt == null || writtenAt.isEmpty ? null : writtenAt,
    );
  }
}

/// 航班（trip_flights）。
class TripFlight {
  const TripFlight({
    required this.id,
    required this.sortOrder,
    required this.version,
    this.airline = '',
    this.flightNo = '',
    this.cabinClass = '',
    this.departAirport = '',
    this.arriveAirport = '',
    this.departAt = '',
    this.arriveAt = '',
    this.note = '',
    this.botSource,
  });

  final int id;
  final int sortOrder;
  final int version;
  final String airline;
  final String flightNo;
  final String cabinClass;
  final String departAirport;
  final String arriveAirport;

  /// ISO8601 local datetime 字串。
  final String departAt;
  final String arriveAt;
  final String note;

  final NoteBotSource? botSource;

  factory TripFlight.fromJson(Map<String, dynamic> json) {
    return TripFlight(
      id: (json['id'] as num).toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      airline: json['airline'] as String? ?? '',
      flightNo: json['flightNo'] as String? ?? '',
      cabinClass: json['cabinClass'] as String? ?? '',
      departAirport: json['departAirport'] as String? ?? '',
      arriveAirport: json['arriveAirport'] as String? ?? '',
      departAt: json['departAt'] as String? ?? '',
      arriveAt: json['arriveAt'] as String? ?? '',
      note: json['note'] as String? ?? '',
      botSource: NoteBotSource.fromJson(json),
    );
  }

  Map<String, dynamic> toEditFields() => {
    'airline': airline,
    'flight_no': flightNo,
    'cabin_class': cabinClass,
    'depart_airport': departAirport,
    'arrive_airport': arriveAirport,
    'depart_at': departAt,
    'arrive_at': arriveAt,
    'note': note,
  };
}

/// 住宿（trip_lodgings）；dayId 在 link day 被刪後 SET NULL。
class TripLodging {
  const TripLodging({
    required this.id,
    required this.sortOrder,
    required this.version,
    this.dayId,
    this.name = '',
    this.address = '',
    this.checkInAt = '',
    this.checkOutAt = '',
    this.bookingNo = '',
    this.phone = '',
    this.note = '',
    this.botSource,
  });

  final int id;
  final int sortOrder;
  final int version;
  final int? dayId;
  final String name;
  final String address;
  final String checkInAt;
  final String checkOutAt;
  final String bookingNo;
  final String phone;
  final String note;

  final NoteBotSource? botSource;

  factory TripLodging.fromJson(Map<String, dynamic> json) {
    return TripLodging(
      id: (json['id'] as num).toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      dayId: (json['dayId'] as num?)?.toInt(),
      name: json['name'] as String? ?? '',
      address: json['address'] as String? ?? '',
      checkInAt: json['checkInAt'] as String? ?? '',
      checkOutAt: json['checkOutAt'] as String? ?? '',
      bookingNo: json['bookingNo'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      note: json['note'] as String? ?? '',
      botSource: NoteBotSource.fromJson(json),
    );
  }

  Map<String, dynamic> toEditFields() => {
    'name': name,
    'address': address,
    'check_in_at': checkInAt,
    'check_out_at': checkOutAt,
    'booking_no': bookingNo,
    'phone': phone,
    'note': note,
  };
}

/// 預約（trip_reservations）；kind enum 預設 restaurant。
class TripReservation {
  const TripReservation({
    required this.id,
    required this.sortOrder,
    required this.version,
    this.kind = 'restaurant',
    this.title = '',
    this.reservedAt = '',
    this.partySize = 0,
    this.reservationNo = '',
    this.phone = '',
    this.note = '',
    this.botSource,
  });

  final int id;
  final int sortOrder;
  final int version;

  /// enum：restaurant | experience | ticket | transport | other。
  final String kind;
  final String title;
  final String reservedAt;
  final int partySize;
  final String reservationNo;
  final String phone;
  final String note;

  final NoteBotSource? botSource;

  factory TripReservation.fromJson(Map<String, dynamic> json) {
    return TripReservation(
      id: (json['id'] as num).toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? 'restaurant',
      title: json['title'] as String? ?? '',
      reservedAt: json['reservedAt'] as String? ?? '',
      partySize: (json['partySize'] as num?)?.toInt() ?? 0,
      reservationNo: json['reservationNo'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      note: json['note'] as String? ?? '',
      botSource: NoteBotSource.fromJson(json),
    );
  }

  Map<String, dynamic> toEditFields() => {
    'kind': kind,
    'title': title,
    'reserved_at': reservedAt,
    'party_size': partySize,
    'reservation_no': reservationNo,
    'phone': phone,
    'note': note,
  };
}

/// 行前筆記（trip_pretrip_notes，AI 可生成）。
class TripPretripNote {
  const TripPretripNote({
    required this.id,
    required this.sortOrder,
    required this.version,
    this.section = '',
    this.title = '',
    this.content = '',
    this.aiGenerated = false,
    this.origin = NoteMaintainer.human,
    this.managedBy = NoteMaintainer.human,
    this.semanticKey,
    this.botSource,
  });

  final int id;
  final int sortOrder;
  final int version;
  final String section;
  final String title;

  /// markdown 內容。
  final String content;
  final bool aiGenerated;

  /// 這一列**當初**由誰產生。
  final NoteMaintainer origin;

  /// 這一列**現在**由誰維護。使用者編輯內容後由後端翻成 [NoteMaintainer.human]。
  final NoteMaintainer managedBy;

  /// 後端用來判斷「同一則」的語意鍵;去重靠它。
  final String? semanticKey;

  /// 要不要在列上顯示「AI」標記 —— 看的是**現在誰維護**,不是當初誰產生。
  bool get showsAiBadge => managedBy == NoteMaintainer.ai;

  /// 能不能交還給 AI 維護。只有「原本 AI 產生、目前人工維護」這種可以;
  /// 純人工建立的永遠不行(後端會回 `NOTES_AI_NOT_REASSIGNABLE`)。
  bool get canReassignToAi =>
      origin == NoteMaintainer.ai && managedBy == NoteMaintainer.human;

  final NoteBotSource? botSource;

  factory TripPretripNote.fromJson(Map<String, dynamic> json) {
    return TripPretripNote(
      id: (json['id'] as num).toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      section: json['section'] as String? ?? '',
      title: json['title'] as String? ?? '',
      content: json['content'] as String? ?? '',
      aiGenerated: json['aiGenerated'] == 1 || json['aiGenerated'] == true,
      origin: parseNoteMaintainer(json['origin']),
      managedBy: parseNoteMaintainer(json['managedBy']),
      semanticKey: json['semanticKey'] as String?,
      botSource: NoteBotSource.fromJson(json),
    );
  }

  Map<String, dynamic> toEditFields() => {
    'section': section,
    'title': title,
    'content': content,
  };
}

/// 緊急聯絡人（trip_emergency_contacts，AI 可生成）；kind enum 預設 other。
class TripEmergencyContact {
  const TripEmergencyContact({
    required this.id,
    required this.sortOrder,
    required this.version,
    this.name = '',
    this.relationship = '',
    this.phone = '',
    this.email = '',
    this.kind = 'other',
    this.aiGenerated = false,
    this.origin = NoteMaintainer.human,
    this.managedBy = NoteMaintainer.human,
    this.semanticKey,
    this.botSource,
  });

  final int id;
  final int sortOrder;
  final int version;
  final String name;
  final String relationship;
  final String phone;
  final String email;

  /// enum：personal | embassy | police | medical | insurance | hotel | other。
  final String kind;
  final bool aiGenerated;

  /// 這一列**當初**由誰產生。
  final NoteMaintainer origin;

  /// 這一列**現在**由誰維護。使用者編輯內容後由後端翻成 [NoteMaintainer.human]。
  final NoteMaintainer managedBy;

  /// 後端用來判斷「同一則」的語意鍵;去重靠它。
  final String? semanticKey;

  /// 要不要在列上顯示「AI」標記 —— 看的是**現在誰維護**,不是當初誰產生。
  bool get showsAiBadge => managedBy == NoteMaintainer.ai;

  /// 能不能交還給 AI 維護。只有「原本 AI 產生、目前人工維護」這種可以;
  /// 純人工建立的永遠不行(後端會回 `NOTES_AI_NOT_REASSIGNABLE`)。
  bool get canReassignToAi =>
      origin == NoteMaintainer.ai && managedBy == NoteMaintainer.human;

  final NoteBotSource? botSource;

  factory TripEmergencyContact.fromJson(Map<String, dynamic> json) {
    return TripEmergencyContact(
      id: (json['id'] as num).toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      relationship: json['relationship'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      kind: json['kind'] as String? ?? 'other',
      aiGenerated: json['aiGenerated'] == 1 || json['aiGenerated'] == true,
      origin: parseNoteMaintainer(json['origin']),
      managedBy: parseNoteMaintainer(json['managedBy']),
      semanticKey: json['semanticKey'] as String?,
      botSource: NoteBotSource.fromJson(json),
    );
  }

  Map<String, dynamic> toEditFields() => {
    'name': name,
    'relationship': relationship,
    'phone': phone,
    'email': email,
    'kind': kind,
  };
}

/// 五類共用的一列：編輯要送的欄位、OCC 版本與維護者。
class NoteRow {
  const NoteRow({
    required this.id,
    required this.version,
    required this.fields,
    this.botSource,
    this.managedByAi = false,
    this.canReassignToAi = false,
  });

  final int id;
  final int version;

  /// snake_case 欄位，含表單上不顯示的（行前須知的 `section`）。
  final Map<String, dynamic> fields;
  final NoteBotSource? botSource;
  final bool managedByAi;

  /// 原本 AI 產生、目前人工維護 —— 只有這種才給「交還 Bot 維護」。
  final bool canReassignToAi;
}

/// `GET /trips/:id/notes` 回應的 5 區聚合。
class TripNotes {
  const TripNotes({
    this.flights = const [],
    this.lodgings = const [],
    this.reservations = const [],
    this.pretripNotes = const [],
    this.emergencyContacts = const [],
  });

  final List<TripFlight> flights;
  final List<TripLodging> lodgings;
  final List<TripReservation> reservations;
  final List<TripPretripNote> pretripNotes;
  final List<TripEmergencyContact> emergencyContacts;

  /// 某一類的每一列；清單與編輯視窗共用。
  List<NoteRow> rows(NoteSection section) => switch (section) {
    NoteSection.flights => [
      for (final row in flights)
        NoteRow(
          id: row.id,
          version: row.version,
          fields: row.toEditFields(),
          botSource: row.botSource,
        ),
    ],
    NoteSection.lodgings => [
      for (final row in lodgings)
        NoteRow(
          id: row.id,
          version: row.version,
          fields: row.toEditFields(),
          botSource: row.botSource,
        ),
    ],
    NoteSection.reservations => [
      for (final row in reservations)
        NoteRow(
          id: row.id,
          version: row.version,
          fields: row.toEditFields(),
          botSource: row.botSource,
        ),
    ],
    NoteSection.pretrip => [
      for (final row in pretripNotes)
        NoteRow(
          id: row.id,
          version: row.version,
          fields: row.toEditFields(),
          botSource: row.botSource,
          managedByAi: row.showsAiBadge,
          canReassignToAi: row.canReassignToAi,
        ),
    ],
    NoteSection.emergency => [
      for (final row in emergencyContacts)
        NoteRow(
          id: row.id,
          version: row.version,
          fields: row.toEditFields(),
          botSource: row.botSource,
          managedByAi: row.showsAiBadge,
          canReassignToAi: row.canReassignToAi,
        ),
    ],
  };

  NoteRow? editableRow(NoteSection section, int rowId) =>
      rows(section).where((row) => row.id == rowId).firstOrNull;

  factory TripNotes.fromJson(Map<String, dynamic> json) {
    return TripNotes(
      flights: (json['flights'] as List<dynamic>? ?? [])
          .map(
            (flightJson) =>
                TripFlight.fromJson(flightJson as Map<String, dynamic>),
          )
          .toList(),
      lodgings: (json['lodgings'] as List<dynamic>? ?? [])
          .map(
            (lodgingJson) =>
                TripLodging.fromJson(lodgingJson as Map<String, dynamic>),
          )
          .toList(),
      reservations: (json['reservations'] as List<dynamic>? ?? [])
          .map(
            (reservationJson) => TripReservation.fromJson(
              reservationJson as Map<String, dynamic>,
            ),
          )
          .toList(),
      pretripNotes: (json['pretripNotes'] as List<dynamic>? ?? [])
          .map(
            (pretripNoteJson) => TripPretripNote.fromJson(
              pretripNoteJson as Map<String, dynamic>,
            ),
          )
          .toList(),
      emergencyContacts: (json['emergencyContacts'] as List<dynamic>? ?? [])
          .map(
            (contactJson) => TripEmergencyContact.fromJson(
              contactJson as Map<String, dynamic>,
            ),
          )
          .toList(),
    );
  }
}

/// AI 生成 job 的狀態。
/// 一列筆記的來源與目前維護者。
///
/// 後端 migration 0091 對 `trip_pretrip_notes` 與 `trip_emergency_contacts`
/// 各加了 `origin` 與 `managed_by`(皆 NOT NULL DEFAULT `'human'`)。
///
/// **缺漏一律預設 [human]** —— 這是安全側:離線樂觀寫入建立的列不帶這兩個
/// 欄位,誤判成 AI 會讓使用者手寫的內容在下次生成被覆蓋。
enum NoteMaintainer { human, ai }

NoteMaintainer parseNoteMaintainer(Object? raw) =>
    raw == 'ai' ? NoteMaintainer.ai : NoteMaintainer.human;
