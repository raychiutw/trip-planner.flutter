import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';

import 'sync_simulation.dart';

const _equal = [
  {'memberId': 'm1'},
  {'memberId': 'm2'},
];
List<Map<String, dynamic>> _split(int a, int b) => [
  {'memberId': 'm1', 'value': a},
  {'memberId': 'm2', 'value': b},
];

void main() {
  group('支出的金額與分攤', () {
    late SyncSimulation sim;

    setUp(() => sim = SyncSimulation(const ExpenseSubject()));

    Future<Row> form() async => {...(await sim.look())!};
    Future<void> save(Row form, Row changes) =>
        sim.subject.patch(sim.engine, form, changes);
    Future<ConflictRecord> asked() async => (await sim.conflicts()).single;

    test('兩次輸入之間旅伴改過分攤，湊不起來：整組用最後一次輸入時畫面上的', () async {
      sim.row = {...sim.row!, 'splitMethod': 'exact', 'splits': _split(60, 40)};
      final first = await form();
      await sim.whileOffline(
        () => save(first, {'amount': 200, 'splits': _split(120, 80)}),
      );
      sim.partner({'splitMethod': 'equal', 'splits': _equal, 'amount': 100});
      await sim.engine.flushQueue();
      final second = await form();
      await sim.whileOffline(() => save(second, {'amount': 300}));
      sim.partner({'title': '旅伴', 'amount': 150});
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictKeepOurs(await asked());
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('amount', 300));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      expect(sim.row, containsPair('splits', _equal));
    });

    test('湊不起來時，同一版畫面上的其他輸入仍保留', () async {
      sim.row = {...sim.row!, 'splitMethod': 'exact', 'splits': _split(60, 40)};
      final first = await form();
      await sim.whileOffline(
        () => save(first, {'amount': 200, 'splits': _split(120, 80)}),
      );
      sim.partner({'splitMethod': 'equal', 'splits': _equal});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(() async {
        await save(await form(), {'currency': 'TWD'});
        await save(await form(), {'amount': 300});
      });
      sim.partner({'amount': 150});
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictKeepOurs(await asked());
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('amount', 300));
      expect(sim.row, containsPair('currency', 'TWD'));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      expect(sim.row, containsPair('splits', _equal));
    });

    test('衝突合併後，再看著同一版改另一欄：同一版改的幣別仍保留', () async {
      sim.row = {...sim.row!, 'splitMethod': 'exact', 'splits': _split(60, 40)};
      final first = await form();
      await sim.whileOffline(
        () => save(first, {'amount': 200, 'splits': _split(120, 80)}),
      );
      sim.partner({'splitMethod': 'equal', 'splits': _equal});
      await sim.engine.flushQueue();
      final second = await form();
      await sim.whileOffline(() => save(second, {'currency': 'USD'}));
      sim.partner({'amount': 150});
      await sim.engine.flushQueue();
      sim.openEngine();
      await sim.whileOffline(() => save(second, {'amount': 300}));
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictKeepOurs(await asked());
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('amount', 300));
      expect(sim.row, containsPair('currency', 'USD'));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      expect(sim.row, containsPair('splits', _equal));
    });

    test('固定種子的隨機操作：衝突合併後看著同一版改的每一欄都保留', () async {
      for (var seed = 1; seed <= 300; seed++) {
        final random = Random(seed);
        sim = SyncSimulation(const ExpenseSubject());
        final isExact = random.nextBool();
        final exact = {'splitMethod': 'exact', 'splits': _split(60, 40)};
        final equal = {'splitMethod': 'equal', 'splits': _equal};
        sim.row = {...sim.row!, ...isExact ? equal : exact};
        final first = await form();
        await sim.whileOffline(
          () => save(
            first,
            isExact
                ? random.nextBool()
                      ? {'amount': 200}
                      : {'currency': 'EUR'}
                : {
                    'amount': 200,
                    'splits': _split(120, 80),
                    if (random.nextBool()) 'currency': 'EUR',
                  },
          ),
        );
        sim.partner(isExact ? exact : equal);
        await sim.engine.flushQueue();
        final second = await form();
        final typed = <String, Object?>{};
        final log = <String>['v2 $second'];
        for (var i = 0; i < 4; i++) {
          final Row next = switch (random.nextInt(3)) {
            0 => {'currency': 'C$i'},
            1 => {'title': 'T$i'},
            _ when isExact => {'splits': _split(10 + i, 90 - i)},
            _ => {'amount': 300 + i},
          };
          log.add('$next');
          final seen = {...second, if (random.nextBool()) ...typed};
          await sim.whileOffline(() => save(seen, next));
          typed.addAll(next);
          if (i == 0 || random.nextBool()) {
            sim.partner({
              if (isExact)
                'splits': _split(45 + i, 55 - i)
              else
                'amount': 500 + i,
            });
            log.add('旅伴 ${sim.row}');
          }
          if (random.nextBool()) await sim.engine.flushQueue();
        }
        await sim.engine.flushQueue();
        for (var i = 0; i < 3; i++) {
          for (final c in await sim.conflicts()) {
            await sim.engine.resolveConflictKeepOurs(c);
          }
          await sim.engine.flushQueue();
        }
        for (final MapEntry(:key, :value) in typed.entries) {
          expect(
            sim.row,
            containsPair(key, value),
            reason: '種子 $seed\n${log.join('\n')}',
          );
        }
      }
    });

    test('改幣別被拒絕後，看著那個幣別改的金額不會配上原本的幣別', () async {
      sim.beforeRequest = (method) {
        if (method == 'PATCH' && sim.sending['currency'] == 'USD') {
          throw failure(400, 'DATA_VALIDATION');
        }
      };
      await sim.look();
      await sim.whileOffline(() async {
        await save(await form(), {'currency': 'USD', 'amount': 50});
        await save(await form(), {'amount': 60});
      });
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 100));
      expect(sim.row, containsPair('currency', 'JPY'));
      expect((await sim.conflicts()).last.ours, {
        'amount': 60,
        'currency': 'USD',
      });
    });

    test('改幣別被拒絕，連線時才存先前打開的表單：不會配上原本的幣別', () async {
      sim.beforeRequest = (method) {
        if (method == 'PATCH' && sim.sending['currency'] == 'USD') {
          throw failure(400, 'DATA_VALIDATION');
        }
      };
      await sim.look();
      late Row open;
      await sim.whileOffline(() async {
        await save(await form(), {'currency': 'USD', 'amount': 50});
        open = await form();
      });
      await sim.engine.flushQueue();
      await sim.look();
      await expectLater(save(open, {'amount': 60}), throwsA(isA<ApiError>()));

      expect(sim.row, containsPair('amount', 100));
    });

    test('自己改成均分、旅伴改指定金額，先前表單只改每人金額：分攤方式與金額取自同一個畫面', () async {
      sim.row = {...sim.row!, 'splitMethod': 'exact', 'splits': _split(60, 40)};
      final open = await form();
      await sim.whileOffline(() async {
        await save(await form(), {'splitMethod': 'equal', 'splits': _equal});
        await save(open, {'splits': _split(70, 30)});
      });
      sim.partner({'title': '旅伴'});
      await sim.engine.flushQueue();
      for (final c in await sim.conflicts()) {
        await sim.engine.resolveConflictKeepOurs(c);
      }
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('splitMethod', 'exact'));
      expect(sim.row, containsPair('splits', _split(70, 30)));
    });

    test('先前打開的表單不含自己剛改的幣別，只改金額：先問', () async {
      final open = await form();
      await sim.whileOffline(() async {
        await save(await form(), {'currency': 'USD', 'amount': 50});
        await save(open, {'amount': 20000});
      });
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 50));
      expect(sim.row, containsPair('currency', 'USD'));
      final conflict = await asked();
      expect(conflict.ours, containsPair('amount', 20000));
      expect(conflict.conflictFields, containsAll(['amount', 'currency']));
      await sim.engine.resolveConflictKeepOurs(conflict);
      expect(sim.row, containsPair('amount', 20000));
      expect(sim.row, containsPair('currency', 'JPY'));
    });

    test('表單上只是自己還沒同步的修改：同步後直接存，不問', () async {
      await sim.look();
      late Row open;
      await sim.whileOffline(() async {
        await save(await form(), {'amount': 120});
        open = await form();
        await save(open, {'currency': 'TWD'});
      });
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 120));
      expect(sim.row, containsPair('currency', 'TWD'));
      expect(await sim.conflicts(), isEmpty);
    });

    for (final (what, changes) in [
      (
        '分攤',
        {
          'splits': [
            {'memberId': 'm1'},
          ],
        },
      ),
      ('幣別', {'currency': 'TWD'}),
      ('金額', {'amount': 130}),
    ]) {
      test('表單上的金額是自己被拒絕又放棄的，再改$what：先問', () async {
        await sim.look();
        late Row open;
        await sim.whileOffline(() async {
          await save(await form(), {'amount': 120});
          open = await form();
        });
        sim.beforeRequest = (method) {
          sim.beforeRequest = null;
          throw failure(400, 'DATA_VALIDATION');
        };
        await sim.engine.flushQueue();
        await sim.engine.resolveConflictKeepTheirs(await asked());
        await sim.look();
        await sim.whileOffline(() => save(open, changes));
        await sim.engine.flushQueue();

        expect(sim.row, containsPair('version', 1));
        expect((await asked()).kind, ConflictKind.stale);
      });

      test('表單上的金額是自己後來選「對方的」放棄的，再改$what：先問', () async {
        await sim.look();
        late Row open;
        await sim.whileOffline(() async {
          await save(await form(), {'amount': 120});
          open = await form();
        });
        sim.partner({'amount': 150});
        await sim.engine.flushQueue();
        await sim.engine.resolveConflictMergeTheirs(await asked());
        await sim.look();
        await sim.whileOffline(() => save(open, changes));
        await sim.engine.flushQueue();

        expect(sim.row, containsPair('amount', 150));
        expect((await asked()).kind, ConflictKind.stale);
      });
    }

    test('捨棄的紀錄裡有已經存好的分攤，之後改金額：直接存，不問', () async {
      sim.row = {...sim.row!, 'splitMethod': 'shares', 'splits': _split(1, 1)};
      sim.beforeRequest = (method) {
        if (method == 'PATCH' && sim.sending['amount'] == 101) {
          throw failure(400, 'DATA_VALIDATION');
        }
      };
      await sim.look();
      await sim.whileOffline(() async {
        await save(await form(), {'splits': _split(2, 3)});
        await save(await form(), {'amount': 101});
      });
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('splits', _split(2, 3)));
      final rejected = await asked();
      expect(rejected.kind, ConflictKind.rejected);
      await sim.engine.resolveConflictKeepTheirs(rejected);

      await save(await form(), {'amount': 500});
      expect(sim.row, containsPair('amount', 500));
      await sim.look();
      await sim.whileOffline(() async => save(await form(), {'amount': 600}));
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('amount', 600));
      expect(await sim.conflicts(), isEmpty);
    });

    test('被拒絕又放棄的幣別，旅伴剛好也改成一樣，先前打開的表單再改金額：先問', () async {
      await sim.look();
      late Row open;
      await sim.whileOffline(() async {
        await save(await form(), {'currency': 'USD'});
        open = await form();
      });
      sim.beforeRequest = (method) {
        sim.beforeRequest = null;
        throw failure(400, 'DATA_VALIDATION');
      };
      await sim.engine.flushQueue();
      await sim.engine.resolveConflictKeepTheirs(await asked());
      sim.partner({'currency': 'USD'});
      await sim.look();
      await sim.whileOffline(() => save(open, {'amount': 200}));
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 100));
      expect((await asked()).kind, ConflictKind.stale);
    });

    test('畫面上的名稱是自己被拒絕又放棄的，直接刪除：先問', () async {
      await sim.look();
      late Row open;
      await sim.whileOffline(() async {
        await save(await form(), {'title': 'A'});
        open = await form();
      });
      sim.beforeRequest = (method) {
        sim.beforeRequest = null;
        throw failure(400, 'DATA_VALIDATION');
      };
      await sim.engine.flushQueue();
      await sim.engine.resolveConflictKeepTheirs(await asked());
      await sim.look();
      await sim.whileOffline(() => sim.subject.delete(sim.engine, open));
      await sim.engine.flushQueue();

      expect(sim.row, isNotNull);
      expect((await asked()).kind, ConflictKind.deleteStale);
      await sim.engine.resolveConflictKeepOurs(await asked());
      expect(sim.row, isNull);
    });

    test('看著更新的內容改的，不會因為較早的衝突選「你的」退回舊的底', () async {
      await sim.look();
      await sim.whileOffline(() => sim.edit({'amount': 120}));
      sim.partner({'amount': 130});
      await sim.engine.flushQueue();
      sim.partner({'amount': 150});
      await sim.look();
      await sim.whileOffline(() async {
        await sim.edit({'currency': 'TWD'});
        await sim.engine.resolveConflictKeepOurs(await asked());
      });

      final later = (await sim.store.readQueue()).first;
      expect(later.base, containsPair('amount', 150));
    });

    test('衝突還沒選又離線改同一組，選「你的」後：不會存成沒看過的組合，先問', () async {
      final open = await form();
      await sim.whileOffline(() => save(open, {'currency': 'USD'}));
      sim.partner({'splitMethod': 'exact', 'splits': _split(60, 40)});
      await sim.engine.flushQueue();
      final conflict = await asked();
      await sim.whileOffline(() async {
        await save({...open, 'currency': 'USD'}, {'amount': 200});
        await sim.engine.resolveConflictKeepOurs(conflict);
      });
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 100));
      expect(sim.row, containsPair('splitMethod', 'exact'));
      final again = await asked();
      expect(again.ours, containsPair('amount', 200));
      expect(again.ours, containsPair('currency', 'USD'));

      await sim.engine.resolveConflictKeepOurs(again);
      await sim.engine.flushQueue();
      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      expect(await sim.conflicts(), isEmpty);
    });

    test('兩張先後打開的表單各改幣別與金額，合起來沒在畫面上出現過：先問', () async {
      final older = await form();
      sim.partner({'amount': 150});
      final newer = await form();
      await sim.whileOffline(() async {
        await save(older, {'currency': 'USD'});
        await save(newer, {'amount': 300});
      });
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('amount', 150));
      expect(sim.row, containsPair('currency', 'JPY'));
      final conflict = await asked();
      expect(conflict.ours, containsPair('amount', 300));
      expect(conflict.ours, containsPair('currency', 'USD'));
    });

    test('刪除自己還沒同步的那筆：同步後直接刪除，不問', () async {
      await sim.look();
      await sim.whileOffline(() async {
        await save(await form(), {'title': 'A', 'amount': 120});
        await sim.subject.delete(sim.engine, await form());
      });
      await sim.engine.flushQueue();

      expect(sim.row, isNull);
      expect(await sim.conflicts(), isEmpty);
    });

    test('刪除還在等我選，旅伴改回原值後用先前的畫面改同一欄：併進同一筆先問', () async {
      final open = await form();
      sim.partner({'title': '旅伴'});
      await sim.whileOffline(() => sim.subject.delete(sim.engine, open));
      await sim.engine.flushQueue();
      expect((await asked()).kind, ConflictKind.deleteStale);
      sim.partner({'title': 'title0'});
      await sim.whileOffline(() => save(open, {'title': '我的'}));
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('title', 'title0'));
      final conflict = await asked();
      expect(conflict.kind, ConflictKind.deleteStale);
      expect(conflict.editToRestore, isNotNull);
    });

    test('同一筆又刪除一次：刪除衝突只有一筆', () async {
      final open = await form();
      sim.partner({'title': '旅伴'});
      for (var i = 0; i < 2; i++) {
        await sim.whileOffline(() => sim.subject.delete(sim.engine, open));
        await sim.engine.flushQueue();
      }

      expect((await asked()).kind, ConflictKind.deleteStale);
    });
  });

  for (final subject in subjects) {
    group(subject.name, () {
      final f = subject.fields.first;
      late SyncSimulation sim;
      late Row open;

      setUp(() async {
        sim = SyncSimulation(subject);
        open = {...(await sim.look())!};
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        sim.partner({f: 'C'});
        await sim.engine.flushQueue();
      });

      test('別處選了「對方的」，先前打開的表單再改同一欄：先問', () async {
        await sim.engine.resolveConflictMergeTheirs(
          (await sim.conflicts()).single,
        );
        await sim.whileOffline(() => subject.patch(sim.engine, open, {f: 'D'}));
        await sim.engine.flushQueue();

        expect(sim.row, containsPair(f, 'C'));
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours, containsPair(f, 'D'));
        expect(conflict.theirs, containsPair(f, 'C'));
      });

      test('別處選了「你的」，先前打開的表單改成和對方一樣：不會被丟掉', () async {
        await sim.engine.resolveConflictKeepOurs(
          (await sim.conflicts()).single,
        );
        expect(sim.row, containsPair(f, 'B'));
        await sim.whileOffline(() => subject.patch(sim.engine, open, {f: 'C'}));
        await sim.engine.flushQueue();
        final conflicts = await sim.conflicts();
        for (final c in conflicts) {
          expect(c.ours, containsPair(f, 'C'));
          await sim.engine.resolveConflictKeepOurs(c);
        }

        expect(sim.row, containsPair(f, 'C'));
      });

      test('版本相同，但畫面上旅伴的內容不同：先問', () async {
        final g = subject.fields[1];
        sim = SyncSimulation(subject);
        final before = {...(await sim.look())!};
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        sim.partner({g: 'P'});
        await sim.look();
        await sim.whileOffline(
          () => subject.patch(sim.engine, before, {g: 'M'}),
        );
        await sim.engine.flushQueue();

        expect(sim.row, containsPair(g, 'P'));
        expect((await sim.conflicts()).single.ours, containsPair(g, 'M'));
      });
    });
  }
}
