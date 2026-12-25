import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/drift_cache_store.dart';

import 'cache_store_contract.dart';

void main() {
  // 跑與 InMemoryCacheStore 一字不差的同一份契約 —— 這是 drop-in 替換的證明。
  cacheStoreContract(
    'DriftCacheStore',
    () => DriftCacheStore(CacheDatabase(NativeDatabase.memory())),
    dispose: (store) => (store as DriftCacheStore).close(),
  );

  test('舊版留下的重複編號：重開後各自獨立，刪除與取代只動到那一筆', () async {
    final dir = await Directory.systemTemp.createTemp('drift_duplicate');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/cache.sqlite');
    ConflictRecord conflict(String mine) => ConflictRecord(
      id: 'same',
      type: 'note.update',
      path: '/trips/t/notes/flights/1',
      body: const {},
      args: const {},
      cacheKey: 'GET /trips/t/notes',
      ours: {'note': mine},
      theirs: const {},
      newVersion: 1,
      conflictFields: const [],
      createdAt: 't',
    );
    final first = DriftCacheStore(CacheDatabase(NativeDatabase(file)));
    for (final mine in ['一', '二', '三']) {
      await first.appendConflict(conflict(mine));
    }
    await first.close();

    final reopened = DriftCacheStore(CacheDatabase(NativeDatabase(file)));
    addTearDown(reopened.close);
    final [a, b, c] = await reopened.readConflicts();
    expect({a.id, b.id, c.id}, hasLength(3));
    await reopened.replaceConflict(b.id, conflict('改過'));
    await reopened.removeConflict(c.id);
    expect((await reopened.readConflicts()).map((c) => c.ours['note']), [
      '一',
      '改過',
    ]);
  });

  test('被拒絕的衝突在重開資料庫後仍在', () async {
    final dir = await Directory.systemTemp.createTemp('drift_conflict');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/cache.sqlite');

    final first = DriftCacheStore(CacheDatabase(NativeDatabase(file)));
    await first.appendConflict(
      const ConflictRecord(
        id: 'r1',
        kind: ConflictKind.rejected,
        errorCode: 'DATA_NOT_FOUND',
        method: 'DELETE',
        type: 'expense.delete',
        path: '/trips/t1/expenses/9',
        body: null,
        args: {'id': 9},
        cacheKey: 'GET /trips/t1/expenses',
        ours: {},
        theirs: {},
        newVersion: null,
        conflictFields: [],
        createdAt: '2026-12-20T00:00:00.000Z',
      ),
    );
    await first.close();

    final reopened = DriftCacheStore(CacheDatabase(NativeDatabase(file)));
    addTearDown(reopened.close);
    final c = (await reopened.readConflicts()).single;
    expect(c.kind, ConflictKind.rejected);
    expect(c.errorCode, 'DATA_NOT_FOUND');
    expect(c.method, 'DELETE');
  });
}
