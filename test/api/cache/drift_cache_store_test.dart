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
