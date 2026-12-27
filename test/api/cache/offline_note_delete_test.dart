import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/trip_offline_ops.dart';
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';

import 'sync_simulation.dart';
import 'trip_server.dart';

void main() {
  late TripServer trip;

  setUp(() {
    trip = TripServer(const NoteSubject());
    trip.server.row!['version'] = 0;
  });

  Future<List<NoteRow>> rows() async =>
      (await trip.repo.watchNotes('t').last).rows(NoteSection.flights);

  Future<void> remove(NoteRow row) => trip.repo.deleteNote(
    NoteSection.flights,
    tripId: 't',
    rowId: row.id,
    expectedVersion: row.version,
    seen: row.fields,
  );

  Future<void> save(NoteRow row, Map<String, dynamic> fields) =>
      trip.repo.updateNote(
        NoteSection.flights,
        tripId: 't',
        rowId: row.id,
        fields: fields,
        expectedVersion: row.version,
        seen: row.fields,
      );

  Future<void> whileOffline(Future<void> Function() action) async {
    trip.server.online = false;
    await action();
    trip.server.online = true;
  }

  Future<ConflictRecord> asked() async =>
      (await trip.cache.readConflicts()).single;

  group('離線刪除', () {
    late NoteRow row;

    setUp(() async => row = (await rows()).single);

    test('沒有別人改過：帶看到的版本 0 刪除', () async {
      await whileOffline(() => remove(row));
      await trip.client.flushQueue();

      expect(trip.requests.last, 'DELETE /trips/t/notes/flights/9 0');
      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('旅伴剛改過：不刪除，列入同步衝突並附上旅伴的內容', () async {
      await whileOffline(() => remove(row));
      trip.server.partner({'note': '旅伴的'});
      final result = await trip.client.flushQueue();

      expect(result.conflicts, hasLength(1));
      expect(trip.server.row, containsPair('note', '旅伴的'));
      final conflict = await asked();
      expect(conflict.kind, ConflictKind.deleteStale);
      expect(conflict.theirs, containsPair('note', '旅伴的'));
      expect(conflict.newVersion, 1);
      expect(await trip.cache.readQueue(), isEmpty);
      expect((await rows()).single.fields['note'], '旅伴的');
    });

    test('選「仍要刪除」：刪掉；選之後只被排序過也不再問', () async {
      await whileOffline(() => remove(row));
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();
      final conflict = await asked();
      trip.server.partner({'sortOrder': 3});

      await trip.client.resolveConflictKeepOurs(conflict);

      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('選「仍要刪除」後旅伴又改：再問一次', () async {
      await whileOffline(() => remove(row));
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();
      final conflict = await asked();
      trip.server.partner({'note': '旅伴又改'});

      await trip.client.resolveConflictKeepOurs(conflict);

      expect(trip.server.row, containsPair('note', '旅伴又改'));
      expect((await asked()).theirs, containsPair('note', '旅伴又改'));
    });

    test('選保留：不刪除，衝突移除', () async {
      await whileOffline(() => remove(row));
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();

      await trip.client.resolveConflictMergeTheirs(await asked());

      expect(trip.server.row, containsPair('note', '旅伴的'));
      expect(await trip.cache.readConflicts(), isEmpty);
      expect(await trip.cache.readQueue(), isEmpty);
    });

    test('只被重新排序：內容沒變，用新版本直接刪除', () async {
      await whileOffline(() => remove(row));
      trip.server.partner({'sortOrder': 3});
      final result = await trip.client.flushQueue();

      expect(result.synced, 1);
      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('重抓時那則已經不在：算刪除完成', () async {
      await whileOffline(() => remove(row));
      trip.server
        ..partner({'note': '旅伴的'})
        ..beforeRequest = (method) {
          if (method == 'GET') trip.server.row = null;
        };
      final result = await trip.client.flushQueue();

      expect(result.synced, 1);
      expect(await trip.cache.readQueue(), isEmpty);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('重抓時又斷線：留著下次再送', () async {
      await whileOffline(() => remove(row));
      trip.server
        ..partner({'note': '旅伴的'})
        ..beforeRequest = (method) {
          if (method == 'GET') offline();
        };
      await trip.client.flushQueue();

      expect(await trip.cache.readQueue(), hasLength(1));
      expect(trip.server.row, isNotNull);
    });

    test('離線改完再刪，沒有別人改：依序送出後刪除', () async {
      await whileOffline(() async {
        await save(row, {'note': '我的'});
        await remove((await rows()).single);
      });
      await trip.client.flushQueue();

      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('離線改完再刪，期間只被重新排序：直接刪除', () async {
      await whileOffline(() async {
        await save(row, {'note': '我的'});
        await remove((await rows()).single);
      });
      trip.server.partner({'sortOrder': 3});
      await trip.client.flushQueue();

      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('離線改完再刪，旅伴改了別欄：先問', () async {
      await whileOffline(() async {
        await save(row, {'note': '我的'});
        await remove((await rows()).single);
      });
      trip.server.partner({'airline': '旅伴的'});
      await trip.client.flushQueue();

      expect(trip.server.row, containsPair('airline', '旅伴的'));
      expect((await asked()).kind, ConflictKind.deleteStale);
    });

    test('離線改完再刪，旅伴改同一欄：先問；選保留後自己的修改還在', () async {
      await whileOffline(() async {
        await save(row, {'note': '我的'});
        await remove((await rows()).single);
      });
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();
      final conflict = await asked();
      expect(conflict.kind, ConflictKind.deleteStale);

      await trip.client.resolveConflictMergeTheirs(conflict);

      expect(trip.server.row, containsPair('note', '旅伴的'));
      expect((await asked()).ours, containsPair('note', '我的'));
    });

    test('自己剛在線上存好、畫面還是舊的就離線刪除：不把自己的內容當成旅伴的', () async {
      await save(row, {'note': '我的'});
      await whileOffline(() => remove(row));
      await trip.client.flushQueue();

      expect(trip.server.row, isNull);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('更新前就排著、沒有版本的刪除：照舊送出', () async {
      await whileOffline(
        () => trip.client.sendMutation(
          'DELETE',
          '/trips/t/notes/flights/9',
          optimistic: OfflineOp(TripOfflineOps.noteDelete, 't', const {
            'sectionKey': 'flights',
            'rowId': 9,
          }),
        ),
      );
      trip.server.partner({'note': '旅伴的'});
      await trip.client.flushQueue();

      expect(trip.requests.last, 'DELETE /trips/t/notes/flights/9 null');
      expect(trip.server.row, isNull);
      expect(await trip.cache.readQueue(), isEmpty);
    });
  });

  group('離線新增後', () {
    setUp(() async {
      trip.server.row = null;
      await rows();
    });

    Future<NoteRow> add() async {
      await trip.repo.createNote(
        NoteSection.flights,
        tripId: 't',
        fields: {'note': '新的'},
      );
      return (await rows()).single;
    }

    test('又刪除：連線後雲端不留下那則', () async {
      await whileOffline(() async => remove(await add()));
      final result = await trip.client.flushQueue();

      expect(result.synced, 2);
      expect(trip.requests.last, 'DELETE /trips/t/notes/flights/9 0');
      expect(trip.server.row, isNull);
      expect(await trip.cache.readQueue(), isEmpty);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('改過再刪除：同樣不留下', () async {
      await whileOffline(() async {
        await save(await add(), {'note': '改過'});
        await remove((await rows()).single);
      });
      await trip.client.flushQueue();

      expect(trip.server.row, isNull);
      expect(await trip.cache.readQueue(), isEmpty);
      expect(await trip.cache.readConflicts(), isEmpty);
    });

    test('新增正在送出時刪除：存好後接著刪除', () async {
      late NoteRow added;
      await whileOffline(() async => added = await add());
      Future<void>? removing;
      trip.server.hold = (method) async {
        if (method == 'POST') removing = remove(added);
        await pumpEventQueue();
      };
      await trip.client.flushQueue();
      await removing;

      expect(trip.server.row, isNull);
      expect(await trip.cache.readQueue(), isEmpty);
    });
  });

  group('連線時直接刪除', () {
    late NoteRow row;

    setUp(() async => row = (await rows()).single);

    test('旅伴剛改過：不刪除並回報版本不符，看過新內容後再刪就會刪除', () async {
      trip.server.partner({'note': '旅伴的'});

      await expectLater(
        remove(row),
        throwsA(isA<ApiError>().having((e) => e.code, 'code', staleEntry)),
      );
      expect(trip.server.row, containsPair('note', '旅伴的'));

      await remove((await rows()).single);
      expect(trip.server.row, isNull);
    });

    test('只被重新排序：直接刪除', () async {
      trip.server.partner({'sortOrder': 3});
      await remove(row);
      expect(trip.server.row, isNull);
    });

    test('比對時那則已經不在：算刪除完成', () async {
      trip.server
        ..partner({'note': '旅伴的'})
        ..beforeRequest = (method) {
          if (method == 'GET') trip.server.row = null;
        };
      await remove(row);
      trip.server.beforeRequest = null;
      expect(await rows(), isEmpty);
    });

    test('比對時讀不到最新內容：不刪除，回報版本不符', () async {
      trip.server
        ..partner({'note': '旅伴的'})
        ..beforeRequest = (method) {
          if (method == 'GET') offline();
        };
      await expectLater(
        remove(row),
        throwsA(isA<ApiError>().having((e) => e.code, 'code', staleEntry)),
      );
      expect(trip.server.row, isNotNull);
      expect(await trip.cache.readQueue(), isEmpty);
    });
  });
}
