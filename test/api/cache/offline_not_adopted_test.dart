import 'package:flutter_test/flutter_test.dart';

import 'sync_simulation.dart';

void main() {
  for (final (name, mine, saved, dropped) in [
    (
      '同組裡沒再輸入的欄位和存好的不同：回報那一欄',
      {'amount': 1200, 'currency': 'USD'},
      {'amount': 1500},
      [
        ['currency'],
      ],
    ),
    (
      '全部重新輸入過：不回報',
      {'amount': 1200, 'currency': 'USD'},
      {'amount': 1500, 'currency': 'TWD'},
      <List<String>>[],
    ),
    ('只有重新輸入的欄位不同：不回報', {'amount': 1200}, {'amount': 1500}, <List<String>>[]),
  ]) {
    test('較早的衝突因後來的存檔收掉，$name', () async {
      final sim = SyncSimulation(const ExpenseSubject());
      final reported = <List<String>>[];
      sim.engine.notAdopted.listen((d) => reported.add(d.fields));
      final first = {...(await sim.look())!};
      await sim.whileOffline(() => sim.subject.patch(sim.engine, first, mine));
      sim.partner({'amount': 1300});
      await sim.engine.flushQueue();
      expect(await sim.conflicts(), hasLength(1));

      final latest = {...(await sim.look())!};
      await sim.subject.patch(sim.engine, latest, saved);
      await pumpEventQueue();

      expect(await sim.conflicts(), isEmpty);
      expect(sim.row, containsPair('amount', 1500));
      expect(reported, dropped);
    });
  }
}
