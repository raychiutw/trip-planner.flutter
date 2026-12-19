import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';

import 'scripted_send.dart';

void main() {
  const listPath = '/trips/t/widgets';
  const key = 'GET /trips/t/widgets';

  Map<String, dynamic>? pickWidget(
    Object? snapshot,
    Map<String, dynamic> args,
  ) {
    if (snapshot is! List) return null;
    for (final row in snapshot) {
      if (row is Map && row['id'] == args['id']) {
        return {'amount': row['amount'], 'version': row['version']};
      }
    }
    return null;
  }

  OfflineOpSpec widgetSpec(String type, {required bool keepWhenRejected}) =>
      OfflineOpSpec(
        type: type,
        cacheKey: (tripId) => 'GET /trips/$tripId/widgets',
        patch: (cached, args) => cached,
        keepWhenRejected: keepWhenRejected,
        rebase: OfflineRebaseSpec(
          refetch: (tripId) => (path: '/trips/$tripId/widgets', query: null),
          pick: pickWidget,
          ours: (args) => {'amount': args['amount']},
        ),
      );

  final widgetAdd = widgetSpec('widget.add', keepWhenRejected: true);
  final widgetUpdate = widgetSpec('widget.update', keepWhenRejected: true);
  final widgetDelete = widgetSpec('widget.delete', keepWhenRejected: true);
  final legacyUpdate = widgetSpec('legacy.update', keepWhenRejected: false);

  late ScriptedSend server;
  late InMemoryCacheStore store;
  late OfflineSyncEngine engine;

  setUp(() async {
    server = ScriptedSend();
    store = InMemoryCacheStore();
    engine = OfflineSyncEngine(
      send: server.send,
      store: store,
      registry: OfflineOpRegistry([
        widgetAdd,
        widgetUpdate,
        widgetDelete,
        legacyUpdate,
      ]),
    );
    await store.writeResponse(key, [
      {'id': 1, 'amount': 100, 'version': 1},
    ]);
  });

  Future<void> queueOffline(
    OfflineOpSpec spec,
    String method,
    String path, {
    Object? body,
    Map<String, dynamic> args = const {},
  }) async {
    server.on(method, path, const [Scripted.offline()]);
    await engine.sendMutation(
      method,
      path,
      body: body,
      optimistic: OfflineOp(spec, 't', args),
    );
  }

  test('宣告被拒絕時入庫的類型撞 400 → 存成被拒絕衝突，帶錯誤碼與原 method', () async {
    await queueOffline(
      widgetAdd,
      'POST',
      listPath,
      body: const {'amount': -1},
      args: const {'amount': -1},
    );
    server.on('POST', listPath, const [
      Scripted.json(400, {
        'error': {'code': 'VALIDATION_ERROR', 'message': '金額不合法'},
      }),
    ]);

    final result = await engine.flushQueue();

    expect(result.conflicts, hasLength(1));
    expect(await store.readQueue(), isEmpty);
    final c = (await store.readConflicts()).single;
    expect(c.kind, ConflictKind.rejected);
    expect(c.errorCode, 'VALIDATION_ERROR');
    expect(c.method, 'POST');
    expect(c.body, {'amount': -1});
    expect(c.type, 'widget.add');
  });

  test('離線修改時對方已刪除（重抓後找不到該筆）→ 存成被拒絕衝突，錯誤碼 DATA_NOT_FOUND', () async {
    await queueOffline(
      widgetUpdate,
      'PATCH',
      '$listPath/1',
      body: const {'amount': 200, 'expectedVersion': 1},
      args: const {'id': 1, 'amount': 200},
    );
    server.on('PATCH', '$listPath/1', const [
      Scripted.json(409, {
        'error': {'code': 'STALE_ENTRY', 'message': 'stale'},
      }),
    ]);
    server.on('GET', listPath, const [Scripted.json(200, <Object>[])]);

    final result = await engine.flushQueue();

    expect(result.conflicts, hasLength(1));
    expect(await store.readQueue(), isEmpty);
    final c = (await store.readConflicts()).single;
    expect(c.kind, ConflictKind.rejected);
    expect(c.errorCode, 'DATA_NOT_FOUND');
    expect(c.method, 'PATCH');
    expect(c.ours, {'amount': 200});
  });

  test('未宣告的類型撞 400 → 照舊上報並丟棄，不進衝突區', () async {
    await queueOffline(
      legacyUpdate,
      'PATCH',
      '$listPath/1',
      body: const {'amount': -1, 'expectedVersion': 1},
      args: const {'id': 1, 'amount': -1},
    );
    server.on('PATCH', '$listPath/1', const [
      Scripted.json(400, {
        'error': {'code': 'VALIDATION_ERROR', 'message': 'bad'},
      }),
    ]);

    final result = await engine.flushQueue();

    expect(result.conflicts, hasLength(1));
    expect(await store.readQueue(), isEmpty);
    expect(await store.readConflicts(), isEmpty);
  });

  test('被拒絕衝突選保留我的版本 → 依原 method 送原 body，成功後移除', () async {
    await queueOffline(
      widgetDelete,
      'DELETE',
      '$listPath/1',
      args: const {'id': 1},
    );
    server.on('DELETE', '$listPath/1', const [
      Scripted.json(409, {
        'error': {'code': 'EXPENSE_LOCKED', 'message': 'locked'},
      }),
    ]);
    await engine.flushQueue();
    final rejected = (await store.readConflicts()).single;
    expect(rejected.errorCode, 'EXPENSE_LOCKED');

    server = ScriptedSend()
      ..on('DELETE', '$listPath/1', const [
        Scripted.json(200, {'ok': true}),
      ]);
    engine = OfflineSyncEngine(
      send: server.send,
      store: store,
      registry: OfflineOpRegistry([widgetDelete]),
    );
    await engine.resolveConflictKeepOurs(rejected);

    expect(server.recorded.map((r) => '${r.method} ${r.path}'), [
      'DELETE $listPath/1',
    ]);
    expect(await store.readConflicts(), isEmpty);
  });
}
