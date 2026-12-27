import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';

import 'sync_simulation.dart';

void main() {
  for (final subject in subjects) {
    group(subject.name, () {
      final [f, g, _] = subject.fields;
      late SyncSimulation sim;

      setUp(() async {
        sim = SyncSimulation(subject);
        await sim.look();
      });

      test('自動重送被拒絕：內容留下來，不會一直卡在佇列', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.partner({g: 'X'});
        var patches = 0;
        sim.beforeRequest = (method) {
          if (method == 'PATCH' && ++patches >= 2) {
            throw failure(400, 'DATA_VALIDATION');
          }
        };

        await sim.engine.flushQueue();

        expect(await sim.store.readQueue(), isEmpty);
        final conflict = (await sim.conflicts()).single;
        expect(conflict.kind, ConflictKind.rejected);
        expect(conflict.ours[f], 'A');
      });

      test('被伺服器拒絕的修改：內容留在衝突清單', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.beforeRequest = (_) => throw failure(400, 'DATA_VALIDATION');

        await sim.engine.flushQueue();

        final conflict = (await sim.conflicts()).single;
        expect(conflict.kind, ConflictKind.rejected);
        expect(conflict.ours[f], 'A');
      });

      test('改了又改回原值，兩次都會被拒絕：不留下要處理的內容', () async {
        final original = sim.row![f];
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: original});
        });
        var sent = 0;
        sim.beforeRequest = (method) {
          if (method != 'PATCH') return;
          sent++;
          throw failure(403, 'PERM_DENIED');
        };

        await sim.engine.flushQueue();

        expect(await sim.conflicts(), isEmpty);
        expect(await sim.store.readQueue(), isEmpty);
        expect(sent, 1);
      });

      test('改了兩欄、其中一欄改回原值後被拒絕：只留下另一欄', () async {
        final original = sim.row![f];
        await sim.whileOffline(() async {
          await sim.edit({f: 'A', g: 'B'});
          await sim.edit({f: original});
        });
        sim.beforeRequest = (method) {
          if (method == 'PATCH') throw failure(403, 'PERM_DENIED');
        };

        await sim.engine.flushQueue();

        expect((await sim.conflicts()).single.ours, {g: 'B'});
      });

      test('伺服器太忙（429）：留在佇列等下次', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.beforeRequest = (_) => throw failure(429, 'RATE_LIMITED');
        await sim.engine.flushQueue();
        expect(await sim.store.readQueue(), hasLength(1));

        sim.beforeRequest = null;
        await sim.engine.flushQueue();
        expect(sim.row![f], 'A');
      });

      test('刪除時那筆已經不在：當作刪除成功', () async {
        await sim.whileOffline(sim.remove);
        sim.row = null;

        final result = await sim.engine.flushQueue();

        expect(result.synced, 1);
        expect(await sim.conflicts(), isEmpty);
      });
    });
  }
}
