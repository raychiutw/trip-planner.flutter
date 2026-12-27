import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/expense_offline_ops.dart';
import 'package:tripline/models/expense_ledger.dart';

import 'sync_simulation.dart';

void main() {
  group('這個分支先前的格式：底含有自己先前輸入的值', () {
    late SyncSimulation sim;
    late Row old;

    Map<String, Object?> edit(
      String id,
      Row changes,
      Row base, {
      int entered = 0,
    }) => {
      'id': id,
      'path': sim.subject.path,
      'body': {...changes, 'expectedVersion': 1},
      'type': 'expense.patch',
      'cacheKey': sim.subject.cacheKey,
      'args': {'id': 'e1', 'body': changes, 'expectedVersion': 1},
      'createdAt': '2026-12-0${id}T00:00:00.000',
      'base': {...old, ...base},
      'entered': {for (final f in changes.keys) f: entered},
    };

    Future<void> append(Map<String, Object?> m) => sim.store.appendMutation(
      QueuedMutation.fromMap({...m, 'method': 'PATCH'}),
    );

    setUp(() {
      sim = SyncSimulation(const ExpenseSubject());
      old = {...sim.subject.original}..remove('id');
    });

    test('佇列裡改兩次，旅伴改成我第一次輸入的值：先問', () async {
      await append(edit('1', {'title': 'A'}, {}, entered: 1));
      await append(edit('2', {'title': 'B'}, {'title': 'A'}, entered: 2));
      sim.partner({'title': 'A'});
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('title', 'A'));
      final conflict = (await sim.conflicts()).single;
      expect(conflict.ours['title'], 'B');
      expect(conflict.theirs['title'], 'A');
    });

    test('已有衝突又改一次，旅伴改成我第一次輸入的值：先問', () async {
      await sim.store.appendConflict(
        ConflictRecord.fromMap({
          ...edit('1', {'title': 'A'}, {}, entered: 1),
          'ours': {'title': 'A'},
          'theirs': {'title': 'C'},
          'newVersion': 2,
          'conflictFields': ['title'],
        }),
      );
      await append(edit('2', {'title': 'B'}, {'title': 'A'}, entered: 2));
      sim
        ..partner({'title': 'C'})
        ..partner({'title': 'A'});
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('title', 'A'));
      expect((await sim.conflicts()).single.ours['title'], 'B');
    });

    test('只有衝突：選「你的」照樣存好', () async {
      sim.partner({'title': 'C'});
      await sim.store.appendConflict(
        ConflictRecord.fromMap({
          ...edit('1', {'title': 'A', 'amount': 200}, {}, entered: 1),
          'ours': {'title': 'A', 'amount': 200},
          'theirs': {...old, 'title': 'C'},
          'newVersion': 2,
          'conflictFields': ['title'],
        }),
      );
      await sim.engine.resolveConflictKeepOurs((await sim.conflicts()).single);

      expect(sim.row, containsPair('title', 'A'));
      expect(sim.row, containsPair('amount', 200));
      expect(await sim.conflicts(), isEmpty);
    });
  });

  group('從 0.55.4 升級：佇列裡的版本是猜的，已有同一筆的衝突', () {
    late SyncSimulation sim;
    late Row old;

    setUp(() async {
      sim = SyncSimulation(const ExpenseSubject());
      old = {...sim.subject.original}..remove('id');
      await sim.store.appendConflict(
        ConflictRecord.fromMap({
          'id': '1',
          'type': 'expense.patch',
          'path': sim.subject.path,
          'body': {'title': '我1', 'expectedVersion': 1},
          'args': {
            'id': 'e1',
            'body': {'title': '我1'},
            'expectedVersion': 1,
          },
          'cacheKey': sim.subject.cacheKey,
          'ours': {'title': '我1'},
          'theirs': {'title': '旅伴'},
          'newVersion': 2,
          'conflictFields': ['title'],
          'createdAt': '2026-12-01T00:00:00.000',
          'base': old,
        }),
      );
      sim.partner({'title': '旅伴'});
    });

    QueuedMutation secondEdit() => QueuedMutation.fromMap({
      'id': '2',
      'method': 'PATCH',
      'path': sim.subject.path,
      'body': {'title': '我2', 'expectedVersion': 2},
      'type': 'expense.patch',
      'cacheKey': sim.subject.cacheKey,
      'args': {
        'id': 'e1',
        'body': {'title': '我2'},
        'expectedVersion': 2,
      },
      'createdAt': '2026-12-02T00:00:00.000',
      'base': {...old, 'title': '我1', 'version': 2},
    });

    test('沒有改到任何欄位的修改：不送出，也不變成被拒絕的紀錄', () async {
      await sim.store.removeConflict('1');
      final edit = secondEdit().toMap();
      await sim.store.appendMutation(
        QueuedMutation.fromMap({
          ...edit,
          'base': {...old, 'title': '我2', 'version': 2},
        }),
      );
      await sim.engine.flushQueue();

      expect(sim.row!['title'], '旅伴');
      expect(await sim.conflicts(), isEmpty);
      expect(await sim.store.readQueue(), isEmpty);
    });

    test('修改：重新比對後先問，不直接蓋掉旅伴', () async {
      await sim.store.appendMutation(secondEdit());
      await sim.engine.flushQueue();

      expect(sim.row!['title'], '旅伴');
      final conflict = (await sim.conflicts()).single;
      expect(conflict.ours['title'], '我2');
      expect(conflict.theirs['title'], '旅伴');
    });

    test('刪除：先問，不直接刪掉旅伴改過的', () async {
      await sim.store.appendMutation(
        QueuedMutation.fromMap({
          'id': '2',
          'method': 'DELETE',
          'path': sim.subject.path,
          'query': {'expectedVersion': 2},
          'type': 'expense.delete',
          'cacheKey': sim.subject.cacheKey,
          'args': {'id': 'e1', 'expectedVersion': 2},
          'createdAt': '2026-12-02T00:00:00.000',
        }),
      );
      await sim.engine.flushQueue();

      expect(sim.row, isNotNull);
      expect((await sim.conflicts()).single.kind, ConflictKind.deleteStale);
    });

    test('離線先選「對方的」再連線：第二筆仍先問，不直接蓋掉旅伴', () async {
      await sim.store.appendMutation(secondEdit());
      await sim.whileOffline(
        () async => sim.engine.resolveConflictMergeTheirs(
          (await sim.conflicts()).single,
        ),
      );
      await sim.engine.flushQueue();

      expect(sim.row!['title'], '旅伴');
      final conflict = (await sim.conflicts()).single;
      expect(conflict.ours['title'], '我2');
      expect(conflict.theirs['title'], '旅伴');
    });

    group('第一筆被拒絕', () {
      setUp(() async {
        final stale = (await sim.conflicts()).single;
        await sim.store.replaceConflict(
          stale.id,
          ConflictRecord.fromMap({
            ...stale.toMap(),
            'kind': 'rejected',
            'errorCode': 'DATA_VALIDATION',
            'theirs': <String, Object?>{},
            'newVersion': null,
            'conflictFields': <String>[],
          }),
        );
      });

      test('第二筆先問，不直接蓋掉旅伴', () async {
        await sim.store.appendMutation(secondEdit());
        await sim.engine.flushQueue();

        expect(sim.row!['title'], '旅伴');
        final asking = (await sim.conflicts()).where(
          (c) => c.kind == ConflictKind.stale,
        );
        expect(asking.single.ours['title'], '我2');
      });

      test('先捨棄再連線：第二筆仍先問', () async {
        await sim.store.appendMutation(secondEdit());
        await sim.whileOffline(
          () async => sim.engine.resolveConflictKeepTheirs(
            (await sim.conflicts()).single,
          ),
        );
        await sim.engine.flushQueue();

        expect(sim.row!['title'], '旅伴');
        expect((await sim.conflicts()).single.ours['title'], '我2');
      });

      test('修正後存好、紀錄移除：第二筆仍先問', () async {
        await sim.store.appendMutation(secondEdit());
        await sim.engine.resolveConflictFixed((await sim.conflicts()).single);
        await sim.engine.flushQueue();

        expect(sim.row!['title'], '旅伴');
        expect((await sim.conflicts()).single.ours['title'], '我2');
      });

      test('刪除衝突選「仍要刪除」：帶看過的版本，不會一直重問', () async {
        await sim.store.appendConflict(
          ConflictRecord.fromMap({
            'id': '3',
            'kind': 'deleteStale',
            'errorCode': 'STALE_ENTRY',
            'method': 'DELETE',
            'type': 'expense.delete',
            'path': sim.subject.path,
            'body': null,
            'args': {'id': 'e1', 'expectedVersion': 1},
            'cacheKey': sim.subject.cacheKey,
            'ours': <String, Object?>{},
            'theirs': {'title': '旅伴', 'version': 2},
            'newVersion': 2,
            'conflictFields': <String>[],
            'createdAt': '2026-12-02T00:00:00.000',
          }),
        );
        await sim.engine.resolveConflictKeepOurs((await sim.conflicts()).last);
        expect(sim.row, isNull);
      });
    });
  });

  for (final subject in subjects) {
    group(subject.name, () {
      final [f, g, h] = subject.fields;
      late SyncSimulation sim;

      setUp(() async {
        sim = SyncSimulation(subject);
        await sim.look();
      });

      Future<ConflictRecord> conflictOver(String mine, String theirs) async {
        await sim.whileOffline(() => sim.edit({f: mine}));
        sim.partner({f: theirs});
        await sim.engine.flushQueue();
        return (await sim.conflicts()).single;
      }

      test('連改同一欄，旅伴也改：只有一筆衝突，選「你的」就是最後輸入的值', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: 'B'});
        });
        sim.partner({f: 'C'});

        await sim.engine.flushQueue();

        expect(sim.row![f], 'C');
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], 'B');
        expect(conflict.theirs[f], 'C');
        expect(conflict.base![f], '${f}0');

        await sim.engine.resolveConflictKeepOurs(conflict);
        expect(sim.row![f], 'B');
        expect(await sim.conflicts(), isEmpty);
        expect(await sim.store.readQueue(), isEmpty);
      });

      test('先後改不同欄，只有一欄衝突：併成一筆，選「對方的」時另一欄照樣送出', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({g: 'B'});
        });
        sim.partner({f: 'C'});

        await sim.engine.flushQueue();
        final conflict = (await sim.conflicts()).single;
        await sim.engine.resolveConflictMergeTheirs(conflict);

        expect(sim.row, containsPair(f, 'C'));
        expect(sim.row, containsPair(g, 'B'));
        expect(await sim.conflicts(), isEmpty);
      });

      test('連改又改回原值，旅伴也改：不算衝突，保留旅伴的', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: '${f}0'});
        });
        sim.partner({f: 'C'});

        await sim.engine.flushQueue();

        expect(sim.row![f], 'C');
        expect(await sim.conflicts(), isEmpty);
        expect(await sim.store.readQueue(), isEmpty);
      });

      test('雙方改成一樣：直接當作存好，不留下沒有內容可比的衝突', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.partner({f: 'A'});

        final result = await sim.engine.flushQueue();

        expect(result.synced, 1);
        expect(sim.row, containsPair('version', 2));
        expect(await sim.conflicts(), isEmpty);
      });

      test('舊衝突還沒選，之後又離線改同一欄：選舊的「你的」不會蓋掉較新的', () async {
        final old = await conflictOver('A', 'C');
        await sim.look();
        await sim.whileOffline(() => sim.edit({f: 'B'}));

        await sim.engine.resolveConflictKeepOurs(old);
        await sim.engine.flushQueue();

        expect(sim.row![f], 'B');
        expect(await sim.conflicts(), isEmpty);
        expect(await sim.store.readQueue(), isEmpty);
      });

      test('較新的修改被拒絕：選舊衝突的「你的」不會清掉被拒絕的內容', () async {
        final old = await conflictOver('A', 'C');
        await sim.look();
        await sim.whileOffline(() => sim.edit({g: 'B'}));
        sim.beforeRequest = (method) {
          if (method == 'PATCH') throw failure(400, 'DATA_VALIDATION');
        };
        await sim.engine.flushQueue();
        sim.beforeRequest = null;
        expect(await sim.conflicts(), hasLength(2));

        await sim.engine.resolveConflictKeepOurs(old);

        expect(sim.row![f], 'A');
        final left = (await sim.conflicts()).single;
        expect(left.kind, ConflictKind.rejected);
        expect(left.ours[g], 'B');
      });

      test('同一欄之後存好了：舊衝突跟著消失', () async {
        await conflictOver('A', 'C');

        await sim.edit({f: 'D'});

        expect(sim.row![f], 'D');
        expect(await sim.conflicts(), isEmpty);
      });

      test('只存好其中一欄：另一欄的衝突還在', () async {
        await sim.whileOffline(() => sim.edit({f: 'A', g: 'B'}));
        sim.partner({f: 'C', g: 'D'});
        await sim.engine.flushQueue();

        await sim.edit({f: 'E'});

        final left = (await sim.conflicts()).single;
        expect(left.conflictFields, [g]);
        expect(left.ours, isNot(contains(f)));
        expect(left.ours[g], 'B');
        await sim.engine.resolveConflictKeepOurs(left);
        expect(sim.row, containsPair(f, 'E'));
        expect(sim.row, containsPair(g, 'B'));
      });

      test('衝突在畫面開著時換了內容：選擇不套用', () async {
        final seen = await conflictOver('A', 'C');
        await sim.look();
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        sim.partner({f: 'D'});
        await sim.engine.flushQueue();
        expect((await sim.conflicts()).single.theirs[f], 'D');

        await sim.engine.resolveConflictKeepOurs(seen);

        expect(sim.row![f], 'D');
        final now = (await sim.conflicts()).single;
        expect(now.ours[f], 'B');
        expect(now.theirs[f], 'D');
      });

      test('同一筆衝突的內容在畫面開著時變少：照舊畫面選的不套用', () async {
        await sim.whileOffline(() => sim.edit({f: 'A', g: 'B'}));
        sim.partner({f: 'C', g: 'D'});
        await sim.engine.flushQueue();
        final seen = (await sim.conflicts()).single;
        await sim.edit({f: 'E'});

        expect(await sim.engine.resolveConflictKeepOurs(seen), isFalse);

        expect(sim.row, containsPair(f, 'E'));
        expect(sim.row, containsPair(g, 'D'));
        expect(await sim.conflicts(), hasLength(1));
      });

      test('還沒選的欄位，旅伴改回原值：仍然要問，不會趁機送出', () async {
        await conflictOver('A', 'C');
        await sim.look();
        await sim.whileOffline(() => sim.edit({g: 'B'}));
        sim.partner({f: '${f}0', g: 'D'});

        await sim.engine.flushQueue();

        expect(sim.row, containsPair(f, '${f}0'));
        final conflict = (await sim.conflicts()).single;
        expect(conflict.conflictFields, unorderedEquals([f, g]));
      });

      test('前一次修改被拒絕，同一欄後來的修改不會被誤判成衝突', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: 'B'});
        });
        sim.partner({h: 'X'});
        var refused = false;
        sim.beforeRequest = (method) {
          if (method == 'PATCH' && !refused) {
            refused = true;
            throw failure(400, 'DATA_VALIDATION');
          }
        };

        await sim.engine.flushQueue();

        expect(sim.row, containsPair(f, 'B'));
        expect(sim.row, containsPair(h, 'X'));
        expect(await sim.conflicts(), isEmpty);
      });

      test('看著自己還沒送出的內容時旅伴改了同一欄：存檔不會直接蓋掉', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.partner({f: 'C'});
        final screen = (await sim.look())!;
        expect(screen[f], 'A');
        await sim.engine.flushQueue();

        await expectLater(
          sim.subject.patch(sim.engine, screen, {f: 'B'}),
          throwsA(isA<ApiError>()),
        );

        expect(sim.row![f], 'C');
      });

      test('選了「你的」還沒送出就關閉 App：重開後照樣送出', () async {
        final conflict = await conflictOver('A', 'C');
        sim.online = false;
        expect(await sim.engine.resolveConflictKeepOurs(conflict), isTrue);
        sim.openEngine();
        sim.online = true;

        await sim.engine.flushQueue();

        expect(sim.row![f], 'A');
        expect(await sim.conflicts(), isEmpty);
      });

      test('已經存好但沒收到回應就關閉 App：重開後不重複送，也不變成衝突', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.loseResponse = () => true;
        await sim.engine.flushQueue();
        sim.loseResponse = null;
        sim.openEngine();

        await sim.engine.flushQueue();

        expect(sim.row, containsPair('version', 2));
        expect(await sim.conflicts(), isEmpty);
        expect(await sim.store.readQueue(), isEmpty);
      });

      test('修正存好後移除看過的內容，之後才併進來的修改留著', () async {
        final seen = await conflictOver('A', 'C');
        final now = ConflictRecord.fromMap({
          ...seen.toMap(),
          'ours': {f: 'A', g: 'B'},
          'body': {f: 'A', g: 'B', 'expectedVersion': 1},
          'args': {
            ...seen.args,
            if (seen.args.containsKey('body')) 'body': {f: 'A', g: 'B'},
            if (seen.args.containsKey('fields')) 'fields': {f: 'A', g: 'B'},
            if (seen.type == 'entry.update') g: 'B',
          },
          'theirs': {...seen.theirs, f: 'C', g: 'D'},
          'conflictFields': [f, g],
          'entered': {...seen.entered!, g: seen.entered![f]! + 1},
        });
        await sim.store.replaceConflict(seen.id, now);

        await sim.engine.resolveConflictFixed(seen);

        final left = (await sim.conflicts()).single;
        expect(left.ours, {g: 'B'});
        expect(left.conflictFields, [g]);
      });

      test('連改同一欄，旅伴剛好改成我第一次輸入的值：還是要問，不無聲蓋掉', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({f: 'B'});
        });
        sim.partner({f: 'A'});

        await sim.engine.flushQueue();

        expect(sim.row![f], 'A');
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], 'B');
        expect(conflict.theirs[f], 'A');
        expect(await sim.store.readQueue(), isEmpty);
      });

      for (final reopened in [false, true]) {
        final when = reopened ? '重開 App 後' : '';
        test('$when快取已清空時把衝突的欄位改回最初的值：最後輸入的是最初的值', () async {
          await sim.whileOffline(() => sim.edit({f: 'A'}));
          final screen = (await sim.look())!;
          sim.partner({f: 'C'});
          await sim.engine.flushQueue();
          await sim.store.evictByPrefix('GET ');
          if (reopened) sim.openEngine();

          await sim.whileOffline(
            () => sim.subject.patch(sim.engine, screen, {f: '${f}0'}),
          );
          await sim.engine.flushQueue();

          expect(sim.row![f], 'C');
          final conflict = (await sim.conflicts()).single;
          expect(conflict.ours[f], '${f}0');
          expect(conflict.theirs[f], 'C');
        });

        test('$when快取已清空時連線存別的欄位：被拒絕的欄位還留著', () async {
          await sim.whileOffline(() => sim.edit({f: 'A'}));
          sim.beforeRequest = (method) {
            if (method == 'PATCH') throw failure(400, 'DATA_VALIDATION');
          };
          await sim.engine.flushQueue();
          sim.beforeRequest = null;
          final screen = (await sim.look())!;
          await sim.store.evictByPrefix('GET ');
          if (reopened) sim.openEngine();

          await sim.subject.patch(sim.engine, screen, {g: 'B'});

          expect(sim.row, containsPair(g, 'B'));
          final left = (await sim.conflicts()).single;
          expect(left.kind, ConflictKind.rejected);
          expect(left.ours, containsPair(f, 'A'));
        });
      }

      test('快取已清空時連續連線存兩次別的欄位：被拒絕的欄位還留著', () async {
        await sim.whileOffline(() => sim.edit({g: '被拒絕的'}));
        sim.beforeRequest = (method) {
          if (method == 'PATCH') throw failure(400, 'DATA_VALIDATION');
        };
        await sim.engine.flushQueue();
        sim.beforeRequest = null;

        final seen = (await sim.look())!;
        final first = await subject.patch(sim.engine, seen, {f: '一'}) as Map;
        await subject.patch(
          sim.engine,
          {...seen, f: '一', 'version': first['version']},
          {h: '二'},
        );

        expect((await sim.conflicts()).single.ours, containsPair(g, '被拒絕的'));
      });

      test('表單開著時連存兩次，再選「對方的」：只問旅伴改過的，備註用後來輸入的', () async {
        final form = (await sim.look())!;
        await sim.whileOffline(
          () => subject.patch(sim.engine, form, {f: '我的', g: '舊的'}),
        );
        sim.partner({f: '旅伴'});
        await sim.engine.flushQueue();

        await sim.whileOffline(() async {
          await subject.patch(sim.engine, form, {g: '新的'});
          await sim.store.writeResponse(
            subject.cacheKey,
            subject.snapshot({...form, g: '新的'}),
          );
          await sim.engine.resolveConflictMergeTheirs(
            (await sim.conflicts()).single,
          );
          await subject.patch(sim.engine, form, {f: '再改'});
        });
        sim.partner({f: '旅伴又改'});
        await sim.engine.flushQueue();

        final conflict = (await sim.conflicts()).single;
        expect(conflict.conflictFields, [f]);
        await sim.engine.resolveConflictKeepOurs(conflict);
        expect(sim.row, containsPair(f, '再改'));
        expect(sim.row, containsPair(g, '新的'));
      });

      test('快取已清空時離線改一欄，旅伴改別欄：畫面看過原本的內容，不用問', () async {
        final screen = (await sim.look())!;
        await sim.store.evictByPrefix('GET ');

        await sim.whileOffline(
          () => sim.subject.patch(sim.engine, screen, {g: 'B'}),
        );
        sim.partner({f: 'C'});
        await sim.engine.flushQueue();

        expect(await sim.conflicts(), isEmpty);
        expect(sim.row, containsPair(f, 'C'));
        expect(sim.row, containsPair(g, 'B'));
      });

      test('背景同步進行中選擇：等那一輪連同新衝突都處理完才回來', () async {
        final old = await conflictOver('A', 'C');
        await sim.look();
        await sim.whileOffline(() => sim.edit({g: 'B'}));
        final reached = Completer<void>();
        final release = Completer<void>();
        sim.hold = (_) {
          if (!reached.isCompleted) reached.complete();
          return release.future;
        };
        final background = sim.engine.flushQueue();
        await reached.future;
        sim.partner({g: 'D'});

        var returned = false;
        final resolving = sim.engine
            .resolveConflictKeepOurs(old)
            .whenComplete(() => returned = true);
        await pumpEventQueue();
        expect(returned, isFalse);
        release.complete();
        await resolving;

        expect(await sim.store.readQueue(), isEmpty);
        expect((await sim.conflicts()).single.conflictFields, contains(g));
        await background;
      });

      test('舊版 App 把後面修改的版本先加一：前一筆沒存成時不會因此蓋掉旅伴的', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({g: 'B'});
        });
        final later = (await sim.store.readQueue()).last;
        await sim.store.replaceMutation(later.withExpectedVersion(2));
        sim.partner({g: 'D'});
        var refused = false;
        sim.beforeRequest = (method) {
          if (method == 'PATCH' && !refused) {
            refused = true;
            throw failure(400, 'DATA_VALIDATION');
          }
        };

        await sim.engine.flushQueue();

        expect(sim.row, containsPair(g, 'D'));
      });

      test('舊版 App 留下的佇列與衝突沒有輸入時間：照建立時間分先後', () async {
        final old = await conflictOver('A', 'C');
        await sim.store.replaceConflict(
          old.id,
          ConflictRecord.fromMap({...old.toMap()}..remove('entered')),
        );
        await sim.look();
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        final queued = (await sim.store.readQueue()).single;
        await sim.store.replaceMutation(
          QueuedMutation.fromMap({...queued.toMap()}..remove('entered')),
        );
        sim.partner({f: 'D'});

        await sim.engine.flushQueue();

        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], 'B');
        expect(conflict.theirs[f], 'D');
      });

      test('自動重送途中旅伴又改同一欄：不蓋掉旅伴的，留著下次再比', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        sim.partner({g: 'X'});
        var patches = 0;
        sim.beforeRequest = (method) {
          if (method == 'PATCH' && ++patches == 2) sim.partner({f: 'C'});
        };
        await sim.engine.flushQueue();
        sim.beforeRequest = null;
        await sim.engine.flushQueue();

        expect(sim.row![f], 'C');
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], 'A');
        expect(conflict.theirs[f], 'C');
      });

      test('看過旅伴的值才改，旅伴又改回最初的值：還是要先問', () async {
        await conflictOver('A', 'C');
        sim.partner({f: 'A'});
        await sim.look();
        await sim.whileOffline(() => sim.edit({f: 'B'}));
        sim.partner({f: '${f}0'});

        await sim.engine.flushQueue();

        expect(sim.row![f], '${f}0');
        final conflict = (await sim.conflicts()).single;
        expect(conflict.ours[f], 'B');
        expect(conflict.theirs[f], '${f}0');
      });

      test('要改的那筆已被刪除：連改兩次也只留一筆，內容都在', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({g: 'B'});
        });
        sim.row = null;

        await sim.engine.flushQueue();

        final conflict = (await sim.conflicts()).single;
        expect(conflict.kind, ConflictKind.rejected);
        expect(conflict.errorCode, 'DATA_NOT_FOUND');
        expect(conflict.ours, containsPair(f, 'A'));
        expect(conflict.ours, containsPair(g, 'B'));
      });

      test('刪除成功後，同一筆的舊衝突一併移除', () async {
        await conflictOver('A', 'C');

        await sim.remove();

        expect(sim.row, isNull);
        expect(await sim.conflicts(), isEmpty);
      });

      test('第一次修改被拒絕，第二次照樣送出', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A'});
          await sim.edit({g: 'B'});
        });
        var patches = 0;
        sim.beforeRequest = (method) {
          if (method == 'PATCH' && ++patches == 1) {
            throw failure(400, 'DATA_VALIDATION');
          }
        };

        await sim.engine.flushQueue();

        expect(sim.row![g], 'B');
        final conflict = (await sim.conflicts()).single;
        expect(conflict.kind, ConflictKind.rejected);
        expect(conflict.ours[f], 'A');
      });

      test('沒有原始內容可比的舊資料：和雲端不同就先問', () async {
        await sim.whileOffline(() => sim.edit({f: 'A'}));
        final queued = (await sim.store.readQueue()).single;
        await sim.store.removeMutation(queued.id);
        await sim.store.appendMutation(
          QueuedMutation.fromMap({...queued.toMap(), 'base': null}),
        );
        sim.partner({f: 'C'});

        await sim.engine.flushQueue();

        expect(sim.row![f], 'C');
        expect((await sim.conflicts()).single.conflictFields, contains(f));
      });

      test('三欄各自先後修改，旅伴改了其中一欄：只有那一欄要問，其餘都不會不見', () async {
        await sim.whileOffline(() async {
          await sim.edit({f: 'A', g: 'B'});
          await sim.edit({h: 'E'});
          await sim.edit({g: 'B2'});
        });
        sim.partner({g: 'C'});

        await sim.engine.flushQueue();
        final conflict = (await sim.conflicts()).single;
        expect(conflict.conflictFields, [g]);
        await sim.engine.resolveConflictKeepOurs(conflict);

        expect(sim.row, containsPair(f, 'A'));
        expect(sim.row, containsPair(g, 'B2'));
        expect(sim.row, containsPair(h, 'E'));
      });
    });
  }

  group('支出', () {
    late SyncSimulation sim;

    setUp(() async {
      sim = SyncSimulation(const ExpenseSubject());
      await sim.look();
    });

    void refuse(String method, [String reason = 'EXPENSE_MEMBER_IN_USE']) =>
        sim.beforeRequest = (m) {
          if (m == method) throw failure(409, reason, {'reason': reason});
        };

    const partnerSplit = {
      'splitMethod': 'exact',
      'splits': [
        {'memberId': 'm2', 'value': 100},
      ],
    };

    test('金額衝突選「你的」：金額、分攤方式、分攤成員整組採用我看到的那組', () async {
      await sim.whileOffline(() => sim.edit({'amount': 200}));
      sim.partner(partnerSplit);
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictKeepOurs((await sim.conflicts()).single);

      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      expect(sim.row!['splits'], sim.subject.original['splits']);
    });

    test('金額衝突選「你的」：帶進來的分攤不算我剛輸入的，另一筆被拒絕的分攤修改還在', () async {
      await sim.whileOffline(() => sim.edit(partnerSplit));
      sim.beforeRequest = (method) {
        if (method == 'PATCH') throw failure(400, 'DATA_VALIDATION');
      };
      await sim.engine.flushQueue();
      sim.beforeRequest = null;
      await sim.look();
      await sim.whileOffline(() => sim.edit({'amount': 200}));
      sim.partner({'splitMethod': 'shares'});
      await sim.engine.flushQueue();
      final stale = (await sim.conflicts()).singleWhere(
        (c) => c.kind == ConflictKind.stale,
      );

      await sim.engine.resolveConflictKeepOurs(stale);

      expect(sim.row, containsPair('amount', 200));
      expect(sim.row, containsPair('splitMethod', 'equal'));
      final left = (await sim.conflicts()).single;
      expect(left.kind, ConflictKind.rejected);
      expect(left.ours, partnerSplit);
    });

    for (final (what, change) in [
      ('同一欄', {'title': 'C'}),
      ('別的欄', {'note': 'C'}),
    ]) {
      test('畫面還是我待送的修改、快取已有旅伴改的$what時按刪除：先問，不直接刪', () async {
        await sim.whileOffline(() => sim.edit({'title': 'A'}));
        sim.partner(change);
        final screen = (await sim.look())!;
        expect(screen['title'], 'A');

        await sim.subject.delete(sim.engine, screen);
        await sim.engine.flushQueue();

        expect(sim.row, isNotNull);
        expect((await sim.conflicts()).single.kind, ConflictKind.deleteStale);
      });
    }

    test('刪除衝突選保留，先前的修改帶版本重送並存好', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'A'});
        await sim.remove();
      });
      sim.partner({'title': 'C'});
      await sim.engine.flushQueue();
      final deletion = (await sim.conflicts()).single;
      expect(deletion.editToRestore!.expectedVersion, isNotNull);

      await sim.engine.resolveConflictMergeTheirs(deletion);
      final again = (await sim.conflicts()).single;
      expect(again.kind, ConflictKind.stale);
      await sim.engine.resolveConflictKeepOurs(again);

      expect(sim.row, containsPair('title', 'A'));
      expect(await sim.conflicts(), isEmpty);
    });

    test('金額衝突選「對方的」：整組都是對方的，其他欄照樣送出', () async {
      await sim.whileOffline(() => sim.edit({'amount': 200, 'title': 'A'}));
      sim.partner(partnerSplit);
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictMergeTheirs(
        (await sim.conflicts()).single,
      );

      expect(sim.row, containsPair('amount', 100));
      expect(sim.row, containsPair('splitMethod', 'exact'));
      expect(sim.row, containsPair('title', 'A'));
    });

    test('看過旅伴的金額才改分攤，旅伴又把金額改回：還是要先問', () async {
      await sim.whileOffline(() => sim.edit({'amount': 200}));
      sim.partner({'amount': 300});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(() => sim.edit(partnerSplit));
      sim.partner({'amount': 100});

      await sim.engine.flushQueue();

      expect(sim.row, containsPair('splitMethod', 'equal'));
      final conflict = (await sim.conflicts()).single;
      expect(conflict.conflictFields, contains('splits'));
    });

    test('改完又刪除，刪除被拒絕：先前的修改還在', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'A'});
        await sim.remove();
      });
      sim.partner({'title': 'C'});
      refuse('DELETE');

      await sim.engine.flushQueue();
      await sim.engine.flushQueue();

      expect(sim.row, containsPair('title', 'C'));
      final conflicts = await sim.conflicts();
      expect(conflicts, hasLength(2));
      expect(
        conflicts.where((c) => c.kind == ConflictKind.stale).single.ours,
        containsPair('title', 'A'),
      );
    });

    test('改完又刪除，旅伴也改同一欄：先問要不要刪；選保留後，修改還在', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'A'});
        await sim.remove();
      });
      sim.partner({'title': 'C'});

      await sim.engine.flushQueue();

      expect(sim.row, isNotNull);
      final deletion = (await sim.conflicts()).single;
      expect(deletion.kind, ConflictKind.deleteStale);
      await sim.engine.resolveConflictMergeTheirs(deletion);

      expect(sim.row, containsPair('title', 'C'));
      final conflict = (await sim.conflicts()).single;
      expect(conflict.kind, ConflictKind.stale);
      expect(conflict.ours, containsPair('title', 'A'));
      expect(conflict.theirs, containsPair('title', 'C'));
    });

    test('改完又刪除，選仍要刪除：刪掉，不留下任何衝突', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'A'});
        await sim.remove();
      });
      sim.partner({'title': 'C'});
      await sim.engine.flushQueue();

      await sim.engine.resolveConflictKeepOurs((await sim.conflicts()).single);

      expect(sim.row, isNull);
      expect(await sim.conflicts(), isEmpty);
    });

    test('改完又刪除，旅伴沒有改：直接刪掉', () async {
      await sim.whileOffline(() async {
        await sim.edit({'title': 'A'});
        await sim.edit({'note': 'B'});
        await sim.remove();
      });

      await sim.engine.flushQueue();

      expect(sim.row, isNull);
      expect(await sim.conflicts(), isEmpty);
    });

    test('已有修改衝突時離線刪除，旅伴又改過：只問要不要刪除', () async {
      await sim.whileOffline(() => sim.edit({'title': 'A'}));
      sim.partner({'title': 'C'});
      await sim.engine.flushQueue();
      await sim.look();
      await sim.whileOffline(sim.remove);
      sim.partner({'title': 'D'});

      await sim.engine.flushQueue();

      final conflict = (await sim.conflicts()).single;
      expect(conflict.kind, ConflictKind.deleteStale);
      await sim.engine.resolveConflictMergeTheirs(conflict);
      final left = (await sim.conflicts()).single;
      expect(left.ours, containsPair('title', 'A'));
      expect(left.theirs, containsPair('title', 'D'));
    });

    test('離線新增後再改，新增被拒絕：只留一筆新增，帶著最後的內容', () async {
      const put = LedgerOp.put(LedgerCollection.expenses, 'e2', {
        'title': '午餐',
        'amount': 100,
      });
      const path = '/trips/t/expenses/e2';
      sim.online = false;
      await sim.engine.sendMutation(
        'PUT',
        path,
        body: put.body,
        optimistic: ExpenseOfflineOps.forOp('t', put),
      );
      const patch = LedgerOp.patch(LedgerCollection.expenses, 'e2', 1, {
        'title': '晚餐',
      });
      await sim.engine.sendMutation(
        'PATCH',
        path,
        body: {...patch.body, 'expectedVersion': 1},
        optimistic: ExpenseOfflineOps.forOp('t', patch),
      );
      sim.online = true;
      sim.beforeRequest = (method) {
        if (method == 'PUT') throw failure(400, 'DATA_VALIDATION');
      };

      await sim.engine.flushQueue();

      final conflict = (await sim.conflicts()).single;
      expect(conflict.method, 'PUT');
      expect(conflict.errorCode, 'DATA_VALIDATION');
      expect(conflict.body, {'title': '晚餐', 'amount': 100});
    });

    group('新增被拒絕，之後看著還沒更新的畫面又改', () {
      const path = '/trips/t/expenses/e2';
      Future<void> put(Row body) {
        final op = LedgerOp.put(LedgerCollection.expenses, 'e2', body);
        return sim.whileOffline(
          () => sim.engine.sendMutation(
            'PUT',
            path,
            body: op.body,
            optimistic: ExpenseOfflineOps.forOp('t', op),
          ),
        );
      }

      Future<void> patch(Row body) {
        final op = LedgerOp.patch(LedgerCollection.expenses, 'e2', 1, body);
        return sim.whileOffline(
          () => sim.engine.sendMutation(
            'PATCH',
            path,
            body: {...op.body, 'expectedVersion': 1},
            optimistic: ExpenseOfflineOps.forOp('t', op),
          ),
        );
      }

      Future<ConflictRecord> onlyOne() async {
        await sim.engine.flushQueue();
        final left = (await sim.conflicts()).single;
        expect(left.method, 'PUT');
        expect(left.errorCode, 'DATA_VALIDATION');
        return left;
      }

      setUp(() async {
        sim.beforeRequest = (method) {
          if (method == 'PUT') throw failure(400, 'DATA_VALIDATION');
          if (method == 'PATCH') throw failure(404, 'DATA_NOT_FOUND');
        };
        await put({'title': '午餐', 'amount': 100});
        await sim.engine.flushQueue();
        await patch({'title': '晚餐'});
      });

      test('修改找不到那筆：併進新增，只列一筆', () async {
        expect((await onlyOne()).body, {'title': '晚餐', 'amount': 100});
      });

      Future<void> shift(ConflictRecord c, {required bool withoutOrder}) =>
          sim.store.replaceConflict(
            c.id,
            ConflictRecord.fromMap({
              ...c.toMap(),
              'createdAt': DateTime.now()
                  .add(const Duration(hours: 16))
                  .toIso8601String(),
              if (withoutOrder) 'entered': const <String, int>{},
              if (!withoutOrder && c.method == 'PATCH')
                'entered': {
                  for (final MapEntry(:key, :value) in c.entered!.entries)
                    key: value + const Duration(hours: 16).inMicroseconds,
                },
            }),
          );

      for (final withoutOrder in [false, true]) {
        test('新增後時區往西或時鐘往回調${withoutOrder ? '（舊紀錄）' : ''}：較晚的修改不會不見', () async {
          await shift(
            (await sim.conflicts()).single,
            withoutOrder: withoutOrder,
          );
          expect((await onlyOne()).body, {'title': '晚餐', 'amount': 100});
          await patch({'title': '宵夜'});
          expect((await onlyOne()).body, {'title': '宵夜', 'amount': 100});
        });
      }

      test('修改紀錄之後時鐘往回調，再重新新增：內容是最後一次輸入', () async {
        await sim.store.removeConflict((await sim.conflicts()).single.id);
        await sim.engine.flushQueue();
        await shift((await sim.conflicts()).single, withoutOrder: false);
        await put({'title': '宵夜', 'amount': 200});
        expect((await onlyOne()).body, {'title': '宵夜', 'amount': 200});
      });

      test('舊的新增沒有輸入順序、清單已有修改紀錄：分不出先後就兩筆都留', () async {
        await sim.store.removeConflict((await sim.conflicts()).single.id);
        await sim.engine.flushQueue();
        await put({'title': '宵夜', 'amount': 200});
        final queued = (await sim.store.readQueue()).single;
        await sim.store.replaceMutation(queued.copyWith(entered: const {}));
        await sim.engine.flushQueue();
        expect((await sim.conflicts()).map((c) => c.method).toSet(), {
          'PATCH',
          'PUT',
        });
      });

      test('按「修正」重存又被拒絕：只列一筆，內容是最後一次輸入', () async {
        await sim.engine.flushQueue();
        final adding = (await sim.conflicts()).firstWhere(
          (c) => c.method == 'PUT',
        );
        await put({'title': '宵夜', 'amount': 200});
        await sim.engine.resolveConflictFixed(adding);
        expect((await onlyOne()).body, {'title': '宵夜', 'amount': 200});
      });

      test('清單已有找不到的修改紀錄，新增才被拒絕：只列一筆，內容是最後一次輸入', () async {
        final adding = (await sim.conflicts()).single;
        await sim.store.removeConflict(adding.id);
        await sim.engine.flushQueue();
        expect((await sim.conflicts()).single.method, 'PATCH');
        await put({'title': '宵夜', 'amount': 200});
        expect((await onlyOne()).body, {'title': '宵夜', 'amount': 200});
      });
    });

    test('離線新增後又刪除，新增被拒絕：不留下任何東西', () async {
      const put = LedgerOp.put(LedgerCollection.expenses, 'e2', {
        'title': '午餐',
        'amount': 100,
      });
      const path = '/trips/t/expenses/e2';
      sim.online = false;
      await sim.engine.sendMutation(
        'PUT',
        path,
        body: put.body,
        optimistic: ExpenseOfflineOps.forOp('t', put),
      );
      await sim.engine.sendMutation(
        'DELETE',
        path,
        query: const {'expectedVersion': 1},
        optimistic: ExpenseOfflineOps.forOp(
          't',
          const LedgerOp.delete(LedgerCollection.expenses, 'e2', 1),
        ),
      );
      sim.online = true;
      sim.beforeRequest = (method) {
        if (method == 'PUT') throw failure(400, 'DATA_VALIDATION');
      };

      await sim.engine.flushQueue();

      expect(await sim.conflicts(), isEmpty);
      expect(await sim.store.readQueue(), isEmpty);
    });
  });
}
