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

  /// 離線改了金額與幣別，旅伴改了 [partner]，同步後留下一筆衝突。
  Future<(SyncSimulation, List<List<String>>)> conflicted(
    Map<String, dynamic> partner,
  ) async {
    final sim = SyncSimulation(const ExpenseSubject());
    final reported = <List<String>>[];
    sim.engine.notAdopted.listen((d) => reported.add(d.fields));
    final first = {...(await sim.look())!};
    await sim.whileOffline(
      () => sim.subject.patch(sim.engine, first, {
        'amount': 1200,
        'currency': 'USD',
      }),
    );
    sim.partner(partner);
    await sim.engine.flushQueue();
    expect(await sim.conflicts(), hasLength(1));
    return (sim, reported);
  }

  test('後來的存檔是離線排入、同步後才存好：也回報', () async {
    final (sim, reported) = await conflicted({'amount': 1300});
    final latest = {...(await sim.look())!};
    await sim.whileOffline(
      () => sim.subject.patch(sim.engine, latest, {'amount': 1500}),
    );
    expect(reported, isEmpty);
    await sim.engine.flushQueue();
    await pumpEventQueue();
    expect(sim.row, containsPair('amount', 1500));
    expect(reported, [
      ['currency'],
    ]);
  });

  test('雲端的幣別已經和較早輸入的相同：不回報', () async {
    final (sim, reported) = await conflicted({
      'amount': 1300,
      'currency': 'USD',
    });
    final latest = {...(await sim.look())!};
    await sim.subject.patch(sim.engine, latest, {'amount': 1500});
    await pumpEventQueue();
    expect(sim.row, containsPair('amount', 1500));
    expect(reported, isEmpty);
  });

  for (final keepOurs in [true, false]) {
    test('在衝突頁選${keepOurs ? '我的' : '對方的'}：不回報', () async {
      final (sim, reported) = await conflicted({'amount': 1300});
      final conflict = (await sim.conflicts()).single;
      await (keepOurs
          ? sim.engine.resolveConflictKeepOurs(conflict)
          : sim.engine.resolveConflictKeepTheirs(conflict));
      await sim.engine.flushQueue();
      await pumpEventQueue();
      expect(sim.row, containsPair('amount', keepOurs ? 1200 : 1300));
      expect(reported, isEmpty);
    });
  }
}
