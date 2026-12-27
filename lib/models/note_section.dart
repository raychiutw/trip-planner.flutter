/// 筆記 5 區;`name` 即 CRUD API URL 段（flights/lodgings/reservations/pretrip/emergency）。
/// 注意:聚合 GET /notes 的 response key 是 pretripNotes/emergencyContacts,與此段名不同。
library;

enum NoteSection {
  flights('flights'),
  lodgings('lodgings'),
  reservations('reservations'),
  pretrip('pretripNotes'),
  emergency('emergencyContacts');

  const NoteSection(this.responseKey);

  /// 聚合 GET /notes 的 response 段名。
  final String responseKey;
}
