import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';

import 'sync_simulation.dart';
import 'trip_server.dart';

class _MockApiClient extends Mock implements ApiClient {}

void main() {
  late TripServer trip;

  Future<void> whileOffline(Future<void> Function() action) async {
    trip.server.online = false;
    await action();
    trip.server.online = true;
  }

  Future<void> expectSettled() async {
    expect(await trip.cache.readQueue(), isEmpty);
    expect(await trip.cache.readConflicts(), isEmpty);
  }

  group('離線新增停留點', () {
    late TimelineEntry added;

    Future<List<TimelineEntry>> entries() async =>
        (await trip.repo.watchDays('t').last).single.timeline;

    Future<int?> save(TimelineEntry seen, String description) =>
        trip.repo.updateEntry(
          tripId: 't',
          entryId: seen.id,
          expectedVersion: seen.version,
          description: description,
          startTime: seen.startTime,
          endTime: seen.endTime,
          seen: seen,
        );

    setUp(() async {
      trip = TripServer(const EntrySubject());
      trip.server.row = null;
      await entries();
      await whileOffline(() async {
        await trip.repo.addEntryToDay(tripId: 't', dayNum: 1, title: '首里城');
        added = (await entries()).single;
      });
      expect(added.id, isNegative);
    });

    test('連線前再修改：新增與修改都存進雲端', () async {
      await whileOffline(() => save(added, '第一次'));
      await whileOffline(() async => save((await entries()).single, '第二次'));
      await trip.client.flushQueue();

      expect(trip.server.row, containsPair('description', '第二次'));
      await expectSettled();
    });

    test('新增存好後旅伴改了同一欄：後面的修改先問，不蓋掉', () async {
      await whileOffline(() => save(added, '我的'));
      var isAdded = false;
      trip.server.beforeRequest = (method) {
        if (method == 'POST') isAdded = true;
        if (method == 'PATCH' && isAdded) {
          isAdded = false;
          trip.server.partner({'description': '旅伴的'});
        }
      };
      await trip.client.flushQueue();

      expect(trip.server.row, containsPair('description', '旅伴的'));
      expect(
        (await trip.cache.readConflicts()).single.kind,
        ConflictKind.stale,
      );
    });

    for (final online in [true, false]) {
      test('同步完後從還沒更新的畫面${online ? '連線' : '離線'}修改兩次：都存好', () async {
        await trip.client.flushQueue();
        trip.server.online = online;
        await save(added, '第一次');
        await save(added, '第二次');
        trip.server.online = true;
        await trip.client.flushQueue();

        expect(trip.server.row, containsPair('description', '第二次'));
        await expectSettled();
      });
    }

    test('同步完後旅伴改過，再從還沒更新的畫面修改：不蓋掉旅伴', () async {
      await trip.client.flushQueue();
      trip.server.partner({'description': '旅伴的'});

      await expectLater(
        save(added, '我的'),
        throwsA(isA<ApiError>().having((e) => e.code, 'code', staleEntry)),
      );
      expect(trip.server.row, containsPair('description', '旅伴的'));
    });

    test('同步完後從還沒更新的畫面刪除：刪掉', () async {
      await trip.client.flushQueue();
      await trip.repo.deleteEntry(tripId: 't', entryId: added.id);
      expect(trip.server.row, isNull);
    });

    test('地點的臨時編號不會換成停留點的編號', () async {
      await trip.client.flushQueue();

      expect(trip.repo.currentId(added.id), 5);
      final sent = trip.client.patch(
        '/trips/t/entries/${added.id}/pois/${added.id}',
        body: {'note': '備註'},
      );
      await expectLater(
        sent,
        throwsA(isA<ApiError>().having((e) => e.status, 'status', 400)),
      );
    });

    test('同步完後從還沒更新的畫面排序：送出伺服器的編號', () async {
      final client = _MockApiClient();
      when(() => client.currentId(-8)).thenReturn(5);
      when(
        () => client.patch(any(), body: any(named: 'body')),
      ).thenAnswer((_) async => null);
      await TripRepository(client: client).reorderEntries(
        tripId: 't',
        updates: [(id: -8, sortOrder: 0, dayId: null)],
        time: (entryId: -8, start: '09:00', end: '10:00'),
      );

      verify(
        () => client.patch(
          '/trips/t/entries/batch',
          body: {
            'updates': [
              {
                'id': 5,
                'sort_order': 0,
                'start_time': '09:00',
                'end_time': '10:00',
              },
            ],
          },
        ),
      ).called(1);
    });

    test('登出再登入後，不沿用上一次的編號對照', () async {
      await trip.client.flushQueue();
      expect(trip.repo.currentId(added.id), 5);
      await trip.cache.clear();
      expect(trip.repo.currentId(added.id), added.id);
    });
  });

  group('離線新增筆記', () {
    late NoteRow added;

    Future<List<NoteRow>> rows() async =>
        (await trip.repo.watchNotes('t').last).rows(NoteSection.flights);

    Future<void> save(NoteRow row, String note) => trip.repo.updateNote(
      NoteSection.flights,
      tripId: 't',
      rowId: row.id,
      fields: {'note': note},
      expectedVersion: row.version,
      seen: row.fields,
    );

    Future<void> remove(NoteRow row) => trip.repo.deleteNote(
      NoteSection.flights,
      tripId: 't',
      rowId: row.id,
      expectedVersion: row.version,
      seen: row.fields,
    );

    setUp(() async {
      trip = TripServer(const NoteSubject());
      trip.server.row = null;
      await rows();
      await whileOffline(() async {
        await trip.repo.createNote(
          NoteSection.flights,
          tripId: 't',
          fields: {'note': '新的'},
        );
        added = (await rows()).single;
      });
    });

    for (final online in [true, false]) {
      test('同步完後從還沒更新的畫面${online ? '連線' : '離線'}修改再刪除：都生效', () async {
        await trip.client.flushQueue();
        trip.server.online = online;
        await save(added, '改過');
        trip.server.online = true;
        await trip.client.flushQueue();
        expect(trip.server.row, containsPair('note', '改過'));

        trip.server.online = online;
        await remove(added);
        trip.server.online = true;
        await trip.client.flushQueue();
        expect(trip.server.row, isNull);
        await expectSettled();
      });
    }

    test('同步完後旅伴改過，從還沒更新的畫面離線刪除：先問', () async {
      await trip.client.flushQueue();
      await whileOffline(() => remove(added));
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();

      expect(trip.server.row, containsPair('note', '旅伴的'));
      expect(
        (await trip.cache.readConflicts()).single.kind,
        ConflictKind.deleteStale,
      );
    });

    void refuseAdding() => trip.server.beforeRequest = (method) {
      if (method == 'POST') throw failure(403, permissionDenied);
    };

    test('改過又刪除，新增被拒絕：不留下要處理的項目', () async {
      await whileOffline(() async {
        await save(added, '改過');
        await remove((await rows()).single);
      });
      refuseAdding();
      final result = await trip.client.flushQueue();

      expect(result.conflicts, isEmpty);
      await expectSettled();
      expect(trip.requests.where((r) => r.contains('/-')), isEmpty);
    });

    test('新增被拒絕後才刪除：也不留下', () async {
      refuseAdding();
      await trip.client.flushQueue();
      expect(await trip.cache.readConflicts(), hasLength(1));

      await whileOffline(() => remove(added));
      await trip.client.flushQueue();
      await expectSettled();
    });

    test('沒有刪除時，被拒絕的新增仍留著讓人處理', () async {
      refuseAdding();
      await trip.client.flushQueue();
      expect(
        (await trip.cache.readConflicts()).single.kind,
        ConflictKind.rejected,
      );
    });
  });
}
