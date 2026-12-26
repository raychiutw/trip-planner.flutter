import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/expense_offline_ops.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';
import 'package:tripline/api/cache/trip_offline_ops.dart';
import 'package:tripline/models/expense_ledger.dart';

import 'sync_simulation.dart';

void main() {
  group('一個行程送不出去', () {
    late InMemoryCacheStore store;
    late OfflineSyncEngine engine;
    late List<String> sent;
    var online = false;
    late ApiError Function() failing;

    Future<void> save(String trip, String title) => engine.sendMutation(
      'PATCH',
      '/trips/$trip/expenses/e1',
      body: {'title': title, 'expectedVersion': 1},
      optimistic: ExpenseOfflineOps.forOp(
        trip,
        LedgerOp.patch(LedgerCollection.expenses, 'e1', 1, {'title': title}),
      ),
    );

    setUp(() async {
      store = InMemoryCacheStore();
      sent = [];
      online = false;
      engine = OfflineSyncEngine(
        store: store,
        registry: OfflineOpRegistry(ExpenseOfflineOps.specs),
        send: (method, path, {body, query}) async {
          if (!online) offline();
          sent.add(path);
          if (path.startsWith('/trips/A')) throw failing();
          return {'version': 2};
        },
      );
      await save('A', '一');
      await save('A', '二');
      await save('B', '三');
      online = true;
    });

    Future<List<String>> left() async => [
      for (final q in await store.readQueue()) q.path,
    ];

    for (final (status, code) in [
      (503, 'SYS_DB_ERROR'),
      (429, 'SYS_RATE_LIMIT'),
      (403, 'UNKNOWN'),
    ]) {
      test('$status $code：同行程後面的先不送，其他行程照送', () async {
        failing = () => failure(status, code);
        await engine.flushQueue();
        expect(sent, ['/trips/A/expenses/e1', '/trips/B/expenses/e1']);
        expect(await left(), ['/trips/A/expenses/e1', '/trips/A/expenses/e1']);
        expect(await store.readConflicts(), isEmpty);
      });
    }

    test('沒有權限：留在被拒絕清單，不卡在佇列，其他行程照送', () async {
      failing = () => failure(403, 'PERM_DENIED');
      await engine.flushQueue();
      expect(await left(), isEmpty);
      final conflicts = await store.readConflicts();
      expect(conflicts.map((c) => c.ours['title']), ['一', '二']);
      expect(conflicts.map((c) => c.kind).toSet(), {ConflictKind.rejected});
      expect(conflicts.map((c) => c.errorCode).toSet(), {'PERM_DENIED'});
    });

    for (final (method, op) in [
      (
        'POST',
        OfflineOp(TripOfflineOps.entryAdd, 'A', const {
          'dayNum': 1,
          'title': '首里城',
        }),
      ),
      (
        'POST',
        OfflineOp(TripOfflineOps.noteCreate, 'A', const {
          'sectionKey': 'flights',
          'fields': {'flight_no': 'NH1'},
        }),
      ),
      (
        'DELETE',
        OfflineOp(TripOfflineOps.noteDelete, 'A', const {
          'sectionKey': 'flights',
          'rowId': 9,
        }),
      ),
    ]) {
      test('${op.type} 沒有權限：同樣留在被拒絕清單', () async {
        store = InMemoryCacheStore();
        online = false;
        engine = OfflineSyncEngine(
          store: store,
          registry: TripOfflineOps.registry,
          send: (method, path, {body, query}) async =>
              online ? throw failure(403, 'PERM_DENIED') : offline(),
        );
        await engine.sendMutation(method, '/trips/A/x', optimistic: op);
        online = true;
        await engine.flushQueue();
        expect(await left(), isEmpty);
        final conflict = (await store.readConflicts()).single;
        expect(conflict.type, op.type);
        expect(conflict.args, {...conflict.args, ...op.args});
        expect(conflict.errorCode, 'PERM_DENIED');
      });
    }

    test('登入過期（401）：整輪停止，全部留著', () async {
      failing = () => failure(401, 'AUTH_EXPIRED');
      await engine.flushQueue();
      expect(sent, ['/trips/A/expenses/e1']);
      expect(await left(), hasLength(3));
    });
  });

  for (final subject in subjects) {
    group(subject.name, () {
      final [f, g, _] = subject.fields;
      late SyncSimulation sim;

      setUp(() async {
        sim = SyncSimulation(subject);
        await sim.look();
      });

      for (final (status, code) in [
        (429, 'SYS_RATE_LIMIT'),
        (503, 'SYS_DB_ERROR'),
      ]) {
        test('重抓最新資料時 $status：留在佇列，下次照樣存好', () async {
          await sim.whileOffline(() => sim.edit({f: '我'}));
          sim.partner({g: '旅伴'});
          sim.beforeRequest = (method) {
            if (method == 'GET') throw failure(status, code);
          };
          await sim.engine.flushQueue();
          expect(await sim.store.readQueue(), hasLength(1));

          sim.beforeRequest = null;
          await sim.engine.flushQueue();
          expect(sim.row, containsPair(f, '我'));
          expect(sim.row, containsPair(g, '旅伴'));
        });
      }

      for (final (status, code) in [
        (403, 'PERM_DENIED'),
        (404, 'DATA_NOT_FOUND'),
      ]) {
        test('重抓最新資料時 $status：內容留在被拒絕清單', () async {
          await sim.whileOffline(() => sim.edit({f: '我'}));
          sim.partner({g: '旅伴'});
          sim.beforeRequest = (method) {
            if (method == 'GET') throw failure(status, code);
          };
          await sim.engine.flushQueue();
          expect(await sim.store.readQueue(), isEmpty);
          final conflict = (await sim.conflicts()).single;
          expect(conflict.kind, ConflictKind.rejected);
          expect(conflict.errorCode, code);
          expect(conflict.ours, containsPair(f, '我'));
        });
      }

      for (final outcome in ['存好', '被拒絕', '版本過期', '連不上']) {
        test('同步途中登出，之後才知道$outcome：不留下前一個帳號的內容', () async {
          await sim.whileOffline(() async {
            await sim.edit({f: '甲的內容'});
            await sim.edit({g: '甲的內容'});
          });
          sim.partner({f: '旅伴'});
          final reached = Completer<void>();
          final release = Completer<void>();
          sim.hold = (_) {
            if (!reached.isCompleted) reached.complete();
            return release.future;
          };
          sim.beforeRequest = (_) {
            if (outcome == '存好') sim.row = {...subject.original};
            if (outcome == '被拒絕') throw failure(400, 'DATA_VALIDATION');
            if (outcome == '連不上') offline();
          };
          final flushing = sim.engine.flushQueue();
          await reached.future;
          await sim.store.clear();
          release.complete();
          await flushing;

          expect(await sim.store.readQueue(), isEmpty);
          expect(await sim.conflicts(), isEmpty);
          expect(sim.saved.length, lessThanOrEqualTo(1));
        });
      }

      test('登出後的修改不以前一個帳號看過的畫面為底', () async {
        await sim.look();
        await sim.store.clear();
        await sim.whileOffline(
          () => subject.patch(sim.engine, subject.original, {
            f: '乙的內容',
          }, knowsScreen: false),
        );
        expect((await sim.store.readQueue()).single.base, isNull);
      });

      test('連線儲存途中登出又斷線：不排進下一個帳號的佇列', () async {
        final seen = (await sim.look())!;
        sim.hold = (_) => sim.store.clear();
        sim.beforeRequest = (_) => offline();

        await expectLater(
          subject.patch(sim.engine, seen, {f: '甲的內容'}),
          throwsA(isA<Exception>()),
        );
        expect(await sim.store.readQueue(), isEmpty);
        expect(await sim.store.readResponse(subject.cacheKey), isNull);
      });

      test('讀取途中登出：讀到的內容不寫進快取', () async {
        final generation = sim.store.generation;
        await sim.store.clear();
        await sim.engine.reconcileFresh(
          subject.cacheKey,
          subject.snapshot(subject.original),
          generation: generation,
        );
        expect(await sim.store.readResponse(subject.cacheKey), isNull);
      });
    });
  }
}
