import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';

import 'sync_simulation.dart';

void main() {
  late SyncSimulation sim;

  setUp(() async {
    sim = SyncSimulation(const ExpenseSubject());
    await sim.look();
  });

  Future<void> asQueuedByOldApp() async {
    final queue = await sim.store.readQueue();
    for (final (i, m) in queue.indexed) {
      await sim.store.replaceMutation(m.withExpectedVersion(1 + i));
    }
  }

  for (final oldApp in [false, true]) {
    group(oldApp ? '舊版 App 留下的佇列' : '這一版排的佇列', () {
      test('離線連改兩次，旅伴剛好也改了一次：不會蓋掉旅伴的', () async {
        await sim.whileOffline(() async {
          await sim.edit({'title': 'A'});
          await sim.edit({'title': 'B'});
        });
        if (oldApp) await asQueuedByOldApp();
        sim.partner({'title': 'C'});

        await sim.engine.flushQueue();

        expect(sim.row!['title'], 'C');
        expect(await sim.conflicts(), isNotEmpty);
      });

      test('離線改完又刪除，旅伴剛好也改了一次：不會直接刪掉', () async {
        await sim.whileOffline(() async {
          await sim.edit({'title': 'A'});
          await sim.remove();
        });
        if (oldApp) await asQueuedByOldApp();
        sim.partner({'title': 'C'});

        await sim.engine.flushQueue();

        expect(sim.row, containsPair('title', 'C'));
        expect(
          (await sim.conflicts()).map((c) => c.kind),
          contains(ConflictKind.deleteStale),
        );
      });

      test('離線改兩次再刪除，沒有別人改：依序送出，不出現衝突', () async {
        await sim.whileOffline(() async {
          await sim.edit({'title': 'A'});
          await sim.edit({'note': 'B'});
          await sim.remove();
        });
        if (oldApp) await asQueuedByOldApp();

        final result = await sim.engine.flushQueue();

        expect(result.synced, 3);
        expect(sim.row, isNull);
        expect(await sim.conflicts(), isEmpty);
      });
    });
  }

  test('離線修改後，畫面上的版本仍是伺服器給的', () async {
    await sim.whileOffline(() => sim.edit({'title': 'A'}));

    sim.online = false;
    expect(await sim.look(), containsPair('version', 1));
    expect((await sim.store.readQueue()).single.expectedVersion, 1);
  });

  test('前一筆自動合併過旅伴的修改，再刪除時仍要先問', () async {
    await sim.whileOffline(() async {
      await sim.edit({'title': 'A'});
      await sim.remove();
    });
    sim.partner({'note': 'C'});

    await sim.engine.flushQueue();

    expect(sim.row, containsPair('title', 'A'));
    expect(sim.row, containsPair('note', 'C'));
    expect((await sim.conflicts()).single.kind, ConflictKind.deleteStale);
  });
}
