import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';

import 'stopping_store.dart';
import 'sync_simulation.dart';

void main() {
  for (final subject in subjects) {
    group(subject.name, () {
      final [f, g, _] = subject.fields;

      for (var writes = 0; writes < 8; writes++) {
        test('被拒絕時寫到第 ${writes + 1} 次被關掉：重開後不重複也不遺失', () async {
          final store = StoppingStore();
          final sim = SyncSimulation(subject, store: store);
          await sim.look();
          await sim.whileOffline(() async {
            await sim.edit({f: '壞的'});
            await sim.edit({g: '後來寫的'});
          });
          sim.partner({f: '旅伴'});
          sim.beforeRequest = (method) {
            if (method == 'PATCH') throw failure(400, 'DATA_VALIDATION');
          };
          store.writesLeft = writes;
          try {
            await sim.engine.flushQueue();
          } on StoppedApp {
            store.restart();
          }
          store.restart();
          sim.beforeRequest = null;
          sim.openEngine();
          await sim.engine.flushQueue();

          final conflicts = await sim.conflicts();
          expect(
            conflicts.map((c) => c.id).toSet(),
            hasLength(conflicts.length),
          );
          final kept = [
            sim.row.toString(),
            for (final c in conflicts) c.ours.toString(),
          ].join();
          expect(kept, contains('壞的'));
          expect(kept, contains('後來寫的'));

          final rejected = conflicts
              .where((c) => c.kind == ConflictKind.rejected)
              .firstOrNull;
          if (rejected == null) return;
          await sim.engine.resolveConflictKeepTheirs(rejected);
          expect(await sim.conflicts(), hasLength(conflicts.length - 1));
        });
      }
    });
  }

  test('升級前留下的衝突和佇列同編號：兩筆的編號不同，捨棄一筆不影響另一筆', () async {
    final sim = SyncSimulation(subjects.first);
    final f = sim.subject.fields.first;
    await sim.look();
    await sim.whileOffline(() => sim.edit({f: '我的'}));
    final queued = (await sim.store.readQueue()).single;
    await sim.store.appendConflict(
      ConflictRecord.of(
        queued,
        ours: {f: '我的'},
        kind: ConflictKind.rejected,
        errorCode: 'DATA_VALIDATION',
      ),
    );
    sim.partner({f: '旅伴'});

    await sim.engine.flushQueue();

    final [first, second] = await sim.conflicts();
    expect(first.id, isNot(second.id));
    await sim.engine.resolveConflictKeepTheirs(first);
    expect((await sim.conflicts()).single.id, second.id);
  });
}
