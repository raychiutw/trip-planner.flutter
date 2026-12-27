import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';

import 'sync_simulation.dart';

void main() {
  group('支出的金額與幣別', () {
    late SyncSimulation sim;

    setUp(() async {
      sim = SyncSimulation(const ExpenseSubject());
      await sim.look();
    });

    test('改金額再改幣別，旅伴改成同樣金額：先問，選「你的」是兩個都改', () async {
      await sim.whileOffline(() async {
        await sim.edit({'amount': 200});
        await sim.edit({'currency': 'TWD'});
      });
      sim.partner({'amount': 200});
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('currency', 'JPY'));
      final conflict = (await sim.conflicts()).single;
      expect(conflict.conflictFields, containsAll(['amount', 'currency']));
      await sim.engine.resolveConflictKeepOurs(conflict);
      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('currency', 'TWD'));
    });

    test('有未解的金額衝突時另外改金額存好：整組收尾，幣別不會自己送出', () async {
      await sim.whileOffline(
        () => sim.edit({'amount': 200, 'currency': 'TWD'}),
      );
      sim.partner({'amount': 300});
      await sim.engine.flushQueue();
      expect(await sim.conflicts(), hasLength(1));

      await sim.edit({'amount': 400});
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 400));
      expect(sim.row, containsPair('currency', 'JPY'));
      expect(await sim.conflicts(), isEmpty);
      expect(await sim.store.readQueue(), isEmpty);
    });

    for (final (how, mine) in [('你的', true), ('對方的', false)]) {
      test('標題有衝突時另外存好較新的金額，標題選「$how」：舊幣別不會一起送出', () async {
        await sim.whileOffline(() async {
          await sim.edit({'title': 'A'});
          await sim.edit({'amount': 150, 'currency': 'TWD'});
        });
        sim.partner({'title': 'B'});
        await sim.engine.flushQueue();
        await sim.edit({'amount': 200});
        final conflict = (await sim.conflicts()).single;
        await (mine
            ? sim.engine.resolveConflictKeepOurs(conflict)
            : sim.engine.resolveConflictMergeTheirs(conflict));
        await sim.engine.flushQueue();

        expect(sim.row, containsPair('title', mine ? 'A' : 'B'));
        expect(sim.row, containsPair('amount', 200));
        expect(sim.row, containsPair('currency', 'JPY'));
      });
    }

    test('刪除衝突時另外存好較新的金額，保留後恢復的修改不含舊幣別', () async {
      await sim.whileOffline(() async {
        await sim.edit({'amount': 150, 'currency': 'TWD', 'title': 'A'});
        await sim.remove();
      });
      sim.partner({'title': 'B'});
      await sim.engine.flushQueue();
      await sim.edit({'amount': 200});
      final conflict = (await sim.conflicts()).single;
      await sim.engine.resolveConflictMergeTheirs(conflict);
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('currency', 'JPY'));
    });

    test('較晚的輸入和雲端相同而不必送出：刪除待恢復的較舊輸入也不留', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'B'});
        await sim.remove();
      });
      sim.partner({'title': '旅伴'});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(() => sim.edit({'title': 'A', 'note': '我的'}));
      sim.partner({'title': 'A'});
      await sim.whileOffline(
        () async =>
            sim.engine.resolveConflictKeepOurs((await sim.conflicts()).single),
      );
      await sim.engine.flushQueue();

      final asking = (await sim.conflicts()).single;
      await sim.engine.resolveConflictMergeTheirs(asking);
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('title', 'A'));
      expect(await sim.conflicts(), isEmpty);
    });

    test('較晚改的被拒絕、又改回原值：不會退回衝突裡更早輸入的金額', () async {
      await sim.whileOffline(() => sim.edit({'amount': 200}));
      sim.partner({'currency': 'USD'});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(() async {
        await sim.edit({'amount': 300});
        await sim.edit({'amount': 100});
      });
      sim.partner({'amount': 500});
      sim.beforeRequest = (method) {
        sim.beforeRequest = null;
        throw failure(400, 'DATA_VALIDATION');
      };
      await sim.engine.flushQueue();
      final asking = (await sim.conflicts()).firstWhere(
        (c) => c.kind == ConflictKind.stale,
      );
      await sim.engine.resolveConflictKeepOurs(asking);
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 100));
    });

    test('問過還沒選的金額：另外存好名稱後仍要問，不會自己送出', () async {
      await sim.whileOffline(() => sim.edit({'title': 'A', 'amount': 200}));
      sim.partner({'title': '旅伴', 'currency': 'USD'});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(() => sim.edit({'currency': 'TWD'}));
      sim.partner({'note': '旅伴'});
      await sim.engine.flushQueue();
      expect(await sim.conflicts(), hasLength(1));

      await sim.look();
      await sim.edit({'title': 'B'});
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('title', 'B'));
      expect(sim.row, containsPair('amount', 100));
      expect(sim.row, containsPair('currency', 'USD'));
      final conflict = (await sim.conflicts()).single;
      expect(conflict.ours, containsPair('amount', 200));
      expect(conflict.ours, containsPair('currency', 'TWD'));
    });

    test('先存好金額再改幣別，旅伴改別欄：不用問', () async {
      await sim.whileOffline(() async {
        await sim.edit({'amount': 200});
        await sim.edit({'currency': 'TWD'});
      });
      sim.partner({'title': '旅伴'});
      await sim.engine.flushQueue();

      expect(await sim.conflicts(), isEmpty);
      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('currency', 'TWD'));
      expect(sim.row, containsPair('title', '旅伴'));
    });
  });

  for (final subject in subjects) {
    group(subject.name, () {
      final [f, g, _] = subject.fields;
      late SyncSimulation sim;

      setUp(() => sim = SyncSimulation(subject));

      Future<void> expectAsked(String mine) async {
        expect(sim.row, containsPair(f, 'A'));
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], mine);
        expect(conflict.theirs[f], 'A');
      }

      test('第一次改時不知道原值，旅伴改成我第一次輸入的值：先問', () async {
        await sim.whileOffline(
          () => subject.patch(sim.engine, subject.original, {f: 'A'}),
        );
        await sim.look();
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        sim.partner({f: 'A'});
        await sim.engine.flushQueue();
        await expectAsked('B');
      });

      test('已有衝突，用先前的畫面再改，旅伴改成我第一次輸入的值：先問', () async {
        await sim.look();
        late Row screen;
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          screen = (await sim.look())!;
        });
        sim.partner({f: 'C'});
        await sim.engine.flushQueue();
        expect(await sim.conflicts(), hasLength(1));

        await sim.whileOffline(
          () => subject.patch(sim.engine, screen, {f: 'B'}),
        );
        sim.partner({f: 'A'});
        await sim.engine.flushQueue();
        await expectAsked('B');
      });

      test('放棄衝突後用先前的畫面再改，旅伴改成我放棄的值：先問', () async {
        await sim.look();
        late Row screen;
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          screen = (await sim.look())!;
        });
        sim.partner({f: 'C'});
        await sim.engine.flushQueue();
        await sim.engine.resolveConflictMergeTheirs(
          (await sim.conflicts()).single,
        );

        await sim.whileOffline(
          () => subject.patch(sim.engine, screen, {f: 'B'}),
        );
        sim.partner({f: 'A'});
        await sim.engine.flushQueue();
        await expectAsked('B');
      });

      for (final again in ['A', 'B']) {
        Future<void> saveThenRestoreOnOldScreen() async {
          final old = (await sim.look())!;
          await subject.patch(sim.engine, old, {f: 'A'});
          await sim.whileOffline(() async {
            await subject.patch(sim.engine, old, {f: again});
            await subject.patch(
              sim.engine,
              {...old, f: again},
              {f: subject.original[f]},
            );
          });
        }

        test('自己存好 A 後，用舊畫面改成 $again 再改回原值：原值不會不見', () async {
          await saveThenRestoreOnOldScreen();
          sim.openEngine();
          await sim.engine.flushQueue();
          for (final c in await sim.conflicts()) {
            expect(c.ours[f], subject.original[f]);
            await sim.engine.resolveConflictKeepOurs(c);
          }
          expect(sim.row, containsPair(f, subject.original[f]));
        });

        test('自己存好 A 後，用舊畫面改成 $again 再改回原值，旅伴也改：先問', () async {
          await saveThenRestoreOnOldScreen();
          sim.partner({f: 'P'});
          await sim.engine.flushQueue();
          expect(sim.row, containsPair(f, 'P'));
          final conflict = (await sim.conflicts()).single;
          expect(conflict.ours[f], subject.original[f]);
          expect(conflict.theirs[f], 'P');
        });
      }

      for (final (status, code) in [
        (401, 'AUTH_REQUIRED'),
        (429, 'RATE_LIMITED'),
        (503, 'SYS_DB_ERROR'),
        (403, 'PERM_DENIED'),
        (404, 'DATA_NOT_FOUND'),
      ]) {
        test('存好了但沒收到回應、重送又被拒絕，重抓得到 $status：改回原值不會不見', () async {
          await sim.look();
          sim.loseResponse = () => true;
          await sim.edit({f: 'A'});
          sim.loseResponse = null;
          await sim.whileOffline(() => sim.edit({f: subject.original[f]}));
          final sent = <String>[];
          sim.beforeRequest = (method) {
            sent.add(method);
            if (method == 'GET') throw failure(status, code);
            if (status == 403) throw failure(403, 'PERM_DENIED');
            throw failure(400, 'DATA_VALIDATION');
          };
          await sim.engine.flushQueue();
          if (status == 403 || status == 404) {
            expect(await sim.store.readQueue(), isEmpty);
            final ours = (await sim.conflicts()).map((c) => c.ours[f]);
            expect(ours, contains(subject.original[f]));
            return;
          }
          expect(sent, ['PATCH', 'GET']);
          expect(await sim.store.readQueue(), hasLength(2));

          var rejected = false;
          sim.beforeRequest = (method) {
            if (method != 'PATCH' || rejected) return;
            rejected = true;
            throw failure(400, 'DATA_VALIDATION');
          };
          await sim.engine.flushQueue();
          final conflict = (await sim.conflicts()).single;
          expect(conflict.ours[f], subject.original[f]);
          expect(conflict.theirs[f], 'A');
        });
      }

      test('存好了但沒收到回應、重送又被拒絕，之後改回原值：先問，不會不見', () async {
        await sim.look();
        sim.loseResponse = () => true;
        await sim.edit({f: 'A'});
        sim.loseResponse = null;
        await sim.whileOffline(() => sim.edit({f: subject.original[f]}));
        var rejected = false;
        sim.beforeRequest = (method) {
          if (method != 'PATCH' || rejected) return;
          rejected = true;
          throw failure(400, 'DATA_VALIDATION');
        };
        await sim.engine.flushQueue();
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], subject.original[f]);
        expect(conflict.theirs[f], 'A');
        await sim.engine.resolveConflictKeepOurs(conflict);
        expect(sim.row, containsPair(f, subject.original[f]));
      });

      test('第一次的修改被拒絕，之後改回原值：不再送出，也不蓋掉旅伴', () async {
        await sim.look();
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: subject.original[f], g: 'G'});
        });
        var rejected = false;
        sim.beforeRequest = (method) {
          if (method != 'PATCH' || rejected) return;
          rejected = true;
          sim.partner({f: 'P'});
          throw failure(400, 'DATA_VALIDATION');
        };
        await sim.engine.flushQueue();
        expect(sim.row, containsPair(f, 'P'));
        expect(sim.row, containsPair(g, 'G'));
      });
    });
  }
}
