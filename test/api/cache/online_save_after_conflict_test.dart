import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';

import 'sync_simulation.dart';
import 'trip_server.dart';

final _isStale = throwsA(
  isA<ApiError>().having((e) => e.code, 'code', staleEntry),
);

void main() {
  test('停留點：離線的修改剛變成同步衝突，用先前重讀的畫面線上再改同一欄，先擋下；看過旅伴的內容後可以存', () async {
    final trip = TripServer(const EntrySubject());
    Future<TimelineEntry> read() async =>
        (await trip.repo.watchDays('t').last).single.timeline.single;
    Future<void> save(TimelineEntry seen, String description) =>
        trip.repo.updateEntry(
          tripId: 't',
          entryId: 5,
          expectedVersion: seen.version,
          description: description,
          startTime: seen.startTime,
          endTime: seen.endTime,
          seen: seen,
        );

    final before = await read();
    trip.server.online = false;
    await save(before, '我的');
    trip.server
      ..online = true
      ..partner({'description': '旅伴的'});
    final reread = await read();
    expect(reread.description, '我的');
    await trip.client.flushQueue();
    expect(await trip.cache.readConflicts(), hasLength(1));

    await expectLater(save(reread, '我又改的'), _isStale);
    expect(trip.server.row, containsPair('description', '旅伴的'));

    final latest = await read();
    expect(latest.description, '旅伴的');
    await save(latest, '我又改的');
    expect(trip.server.row, containsPair('description', '我又改的'));
  });

  test('筆記：離線的修改剛變成同步衝突，用先前重讀的畫面線上再改同一欄，先擋下；看過旅伴的內容後可以存', () async {
    final trip = TripServer(const NoteSubject());
    Future<NoteRow> read() async =>
        (await trip.repo.watchNotes('t').last).rows(NoteSection.flights).single;
    Future<void> save(NoteRow seen, String note) => trip.repo.updateNote(
      NoteSection.flights,
      tripId: 't',
      rowId: 9,
      fields: {'note': note},
      expectedVersion: seen.version,
      seen: seen.fields,
    );

    final before = await read();
    trip.server.online = false;
    await save(before, '我的');
    trip.server
      ..online = true
      ..partner({'note': '旅伴的'});
    final reread = await read();
    expect(reread.fields['note'], '我的');
    await trip.client.flushQueue();
    expect(await trip.cache.readConflicts(), hasLength(1));

    await expectLater(save(reread, '我又改的'), _isStale);
    expect(trip.server.row, containsPair('note', '旅伴的'));

    final latest = await read();
    expect(latest.fields['note'], '旅伴的');
    await save(latest, '我又改的');
    expect(trip.server.row, containsPair('note', '我又改的'));
  });
}
