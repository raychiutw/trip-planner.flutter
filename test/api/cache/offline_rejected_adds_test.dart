import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/drift_cache_store.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';
import 'package:tripline/api/cache/trip_offline_ops.dart';
import 'package:tripline/models/note_section.dart';

import 'sync_simulation.dart';

void main() {
  for (final drift in [false, true]) {
    group(drift ? 'Drift' : '記憶體', () {
      late CacheStore store;
      late OfflineSyncEngine engine;
      late File file;
      ApiError? failing;

      Future<void> open() async {
        store = drift
            ? DriftCacheStore(CacheDatabase(NativeDatabase(file)))
            : InMemoryCacheStore();
        engine = OfflineSyncEngine(
          store: store,
          registry: TripOfflineOps.registry,
          send: (method, path, {body, query}) async =>
              throw failing ?? offline(),
        );
      }

      setUp(() async {
        final dir = await Directory.systemTemp.createTemp('rejected_adds');
        addTearDown(() => dir.delete(recursive: true));
        file = File('${dir.path}/cache.sqlite');
        failing = null;
        await open();
      });

      tearDown(() async {
        if (store case final DriftCacheStore drift) await drift.close();
      });

      Future<void> addStop(String title) => engine.sendMutation(
        'POST',
        '/trips/A/days/1/entries',
        body: {'name': title},
        optimistic: OfflineOp(TripOfflineOps.entryAdd, 'A', {
          'dayNum': 1,
          'title': title,
        }),
      );

      Future<void> addNote(NoteSection section, String text) =>
          engine.sendMutation(
            'POST',
            '/trips/A/notes/${section.name}',
            body: {'note': text},
            optimistic: OfflineOp(TripOfflineOps.noteCreate, 'A', {
              'sectionKey': section.name,
              'fields': {'note': text},
            }),
          );

      Future<List<Object?>> kept() async => [
        for (final c in await store.readConflicts())
          c.args['title'] ?? (c.args['fields'] as Map)['note'],
      ];

      for (final (status, code) in [
        (403, 'PERM_DENIED'),
        (400, 'DATA_VALIDATION'),
      ]) {
        test('$code：同一天多個停留點、同類多則筆記全部留在清單', () async {
          for (final title in ['首里城', '牧志市場', '國際通']) {
            await addStop(title);
          }
          for (final section in NoteSection.values) {
            await addNote(section, '${section.name}一');
            await addNote(section, '${section.name}二');
          }
          failing = failure(status, code);
          await engine.flushQueue();

          expect(await store.readQueue(), isEmpty);
          final all = [
            '首里城',
            '牧志市場',
            '國際通',
            for (final s in NoteSection.values) ...['${s.name}一', '${s.name}二'],
          ];
          expect(await kept(), all);
          final conflicts = await store.readConflicts();
          expect(conflicts.map((c) => c.errorCode).toSet(), {code});
          expect(conflicts.map((c) => c.kind).toSet(), {ConflictKind.rejected});

          if (store case final DriftCacheStore closing) {
            await closing.close();
            await open();
            expect(await kept(), all);
          }
          await engine.resolveConflictKeepTheirs(
            (await store.readConflicts())[1],
          );
          expect(await kept(), [...all]..removeAt(1));
        });
      }
    });
  }
}
