import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';

import 'scripted_send.dart';

void main() {
  const key = 'GET /trips/t/widgets';
  const path = '/trips/t/widgets/1';

  Map<String, dynamic>? pickWidget(
    Object? snapshot,
    Map<String, dynamic> args,
  ) {
    if (snapshot is! Map || snapshot['id'] != args['id']) return null;
    return {
      for (final field in const ['amount', 'currency', 'title', 'version'])
        if (snapshot.containsKey(field)) field: snapshot[field],
    };
  }

  final widgetUpdate = OfflineOpSpec(
    type: 'widget.update',
    cacheKey: (tripId) => 'GET /trips/$tripId/widgets',
    patch: (cached, args) => cached is Map && cached['id'] == args['id']
        ? {...cached, ...(args['fields'] as Map)}
        : cached,
    rebase: OfflineRebaseSpec(
      refetch: (tripId) => (path: '/trips/$tripId/widgets', query: null),
      pick: pickWidget,
      ours: (args) => (args['fields'] as Map).cast<String, dynamic>(),
      fieldGroups: const [
        {'amount', 'currency'},
      ],
    ),
  );

  late ScriptedSend adapter;
  late InMemoryCacheStore store;
  late OfflineSyncEngine engine;

  setUp(() async {
    adapter = ScriptedSend();
    store = InMemoryCacheStore();
    engine = OfflineSyncEngine(
      send: (method, path, {body, query}) =>
          adapter.send(method, path, body: body, query: query),
      store: store,
      registry: OfflineOpRegistry([widgetUpdate]),
    );
    await store.writeResponse(key, {
      'id': 1,
      'amount': 100,
      'currency': 'JPY',
      'title': 'A',
      'version': 1,
    });
    adapter.on('PATCH', path, const [Scripted.offline()]);
    await engine.sendMutation(
      'PATCH',
      path,
      body: const {'amount': 200, 'expectedVersion': 1},
      optimistic: OfflineOp(widgetUpdate, 't', const {
        'id': 1,
        'fields': {'amount': 200},
      }),
    );
    adapter = ScriptedSend();
  });

  test('註冊的操作類型離線時入佇列並套用規格的樂觀更新', () async {
    expect(await store.readQueue(), hasLength(1));
    final cached = (await engine.readStale(key))!.data as Map;
    expect(cached['amount'], 200);
  });

  test('重送撞 STALE 時依規格重抓並以欄位組判定衝突', () async {
    adapter.on('PATCH', path, const [
      Scripted.json(409, {
        'error': {'code': 'STALE_ENTRY', 'message': 'stale'},
      }),
    ]);
    adapter.on('GET', '/trips/t/widgets', const [
      Scripted.json(200, {
        'id': 1,
        'amount': 100,
        'currency': 'TWD',
        'title': 'A',
        'version': 2,
      }),
    ]);

    final result = await engine.flushQueue();

    expect(result.conflicts, hasLength(1));
    final conflict = (await store.readConflicts()).single;
    expect(conflict.conflictFields, unorderedEquals(['amount', 'currency']));
    expect(conflict.newVersion, 2);
  });

  test('欄位組外的變更自動 rebase 並帶新 version 重送', () async {
    adapter.on('PATCH', path, const [
      Scripted.json(409, {
        'error': {'code': 'STALE_ENTRY', 'message': 'stale'},
      }),
      Scripted.json(200, {'ok': true}),
    ]);
    adapter.on('GET', '/trips/t/widgets', const [
      Scripted.json(200, {
        'id': 1,
        'amount': 100,
        'currency': 'JPY',
        'title': 'B',
        'version': 2,
      }),
    ]);

    final result = await engine.flushQueue();

    expect(result.synced, 1);
    expect(await store.readConflicts(), isEmpty);
    final resent = adapter.recorded.last;
    expect(resent.data, {'amount': 200, 'expectedVersion': 2});
  });

  test('未註冊的操作類型不能送出', () {
    final other = OfflineOpSpec(
      type: 'gadget.add',
      cacheKey: (tripId) => 'GET /trips/$tripId/gadgets',
      patch: (cached, args) => cached,
    );
    expect(
      () => engine.sendMutation(
        'POST',
        '/trips/t/gadgets',
        optimistic: OfflineOp(other, 't', const {}),
      ),
      throwsArgumentError,
    );
  });
}
