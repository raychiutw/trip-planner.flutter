import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/cache/expense_offline_ops.dart';
import 'package:tripline/api/cache/offline_op.dart';
import 'package:tripline/api/cache/offline_sync_engine.dart';
import 'package:tripline/api/cache/optimistic_patchers.dart' show snakeToCamel;
import 'package:tripline/api/cache/trip_offline_ops.dart';
import 'package:tripline/models/expense_ledger.dart';

typedef Row = Map<String, dynamic>;

abstract class Subject {
  const Subject();

  String get name;
  String get path;
  String get listPath;
  Map<String, dynamic>? get listQuery => null;
  Row get original;
  List<String> get fields;
  bool get needsVersion => false;

  /// 刪除時雲端已被改過會先問。
  bool get asksBeforeDelete => needsVersion;
  List<Set<String>> get groups => const [];

  /// 伺服器是否接受存成 [row]。
  bool accepts(Row row) => true;

  String get cacheKey => listQuery == null
      ? 'GET $listPath'
      : 'GET $listPath?${listQuery!.entries.map((e) => '${e.key}=${e.value}').join('&')}';

  /// 新增後伺服器回的那一筆。
  Row created(Map<dynamic, dynamic> body) => {
    ...original,
    for (final e in body.entries) snakeToCamel(e.key as String): e.value,
    'version': 0,
  };

  Object snapshot(Row? row);
  Row? rowIn(Object? snapshot);

  /// [knowsScreen] 為 false 時不告訴引擎畫面上的內容。
  Future<Object?> patch(
    OfflineSyncEngine engine,
    Row seen,
    Row changes, {
    bool knowsScreen = true,
  });
  Future<Object?> delete(OfflineSyncEngine engine, Row seen);
}

abstract class LedgerSubject extends Subject {
  const LedgerSubject(this.collection, this.id);

  final LedgerCollection collection;
  final String id;

  @override
  List<Set<String>> get groups => collection.fieldGroups;
  @override
  bool get needsVersion => true;
  @override
  String get path => '/trips/t/${collection.path}/$id';
  @override
  String get listPath => '/trips/t/ledger';

  @override
  Object snapshot(Row? row) => {
    'tripId': 't',
    'members': <Object>[],
    'expenses': <Object>[],
    'repayments': <Object>[],
    collection.field: [?row],
  };

  @override
  Row? rowIn(Object? snapshot) =>
      ((snapshot as Map?)?[collection.field] as List?)?.firstOrNull as Row?;

  @override
  Future<Object?> patch(
    OfflineSyncEngine engine,
    Row seen,
    Row changes, {
    bool knowsScreen = true,
  }) {
    final version = seen['version'] as int;
    return engine.sendMutation(
      'PATCH',
      path,
      body: {...changes, 'expectedVersion': version},
      optimistic: ExpenseOfflineOps.forOp(
        't',
        LedgerOp.patch(
          collection,
          id,
          version,
          changes,
          seen: knowsScreen ? seen : null,
        ),
      ),
    );
  }

  @override
  Future<Object?> delete(OfflineSyncEngine engine, Row seen) {
    final version = seen['version'] as int;
    return engine.sendMutation(
      'DELETE',
      path,
      query: {'expectedVersion': version},
      optimistic: ExpenseOfflineOps.forOp(
        't',
        LedgerOp.delete(collection, id, version, seen: seen),
      ),
    );
  }
}

class ExpenseSubject extends LedgerSubject {
  const ExpenseSubject() : super(LedgerCollection.expenses, 'e1');

  @override
  bool accepts(Row row) {
    final values = [for (final s in row['splits'] as List) s['value']];
    return row['splitMethod'] == 'equal' ||
        !values.contains(null) &&
            (row['splitMethod'] != 'exact' ||
                values.fold<num>(0, (sum, v) => sum + (v as num)) ==
                    row['amount']);
  }

  @override
  String get name => '支出';
  @override
  List<String> get fields => const ['title', 'category', 'note'];
  @override
  Row get original => {
    'id': 'e1',
    'currency': 'JPY',
    'amount': 100,
    'payerId': 'm1',
    'splitMethod': 'equal',
    'splits': [
      {'memberId': 'm1'},
      {'memberId': 'm2'},
    ],
    'title': 'title0',
    'date': '2027-01-01',
    'category': 'category0',
    'note': 'note0',
    'version': 1,
  };
}

class EntrySubject extends Subject {
  const EntrySubject();

  static const _wire = {
    'description': 'description',
    'startTime': 'start_time',
    'endTime': 'end_time',
  };

  @override
  String get name => '停留點';
  @override
  String get path => '/trips/t/entries/5';
  @override
  String get listPath => '/trips/t/days';
  @override
  Map<String, dynamic> get listQuery => const {'all': '1'};
  @override
  List<String> get fields => const ['description', 'startTime', 'endTime'];
  @override
  Row get original => {
    'id': 5,
    'sortOrder': 0,
    'title': '首里城',
    'description': 'description0',
    'startTime': 'startTime0',
    'endTime': 'endTime0',
    'version': 1,
  };

  @override
  Object snapshot(Row? row) => [
    {
      'id': 1,
      'dayNum': 1,
      'timeline': [?row],
    },
  ];

  @override
  Row? rowIn(Object? snapshot) =>
      (((snapshot as List?)?.first as Map?)?['timeline'] as List?)?.firstOrNull
          as Row?;

  @override
  Future<Object?> patch(
    OfflineSyncEngine engine,
    Row seen,
    Row changes, {
    bool knowsScreen = true,
  }) {
    return engine.sendMutation(
      'PATCH',
      path,
      body: {
        for (final MapEntry(:key, :value) in changes.entries)
          _wire[key]!: value,
        'expectedVersion': seen['version'],
      },
      optimistic: OfflineOp(TripOfflineOps.entryUpdate, 't', {
        'entryId': 5,
        ...changes,
      }, seen: knowsScreen ? seen : null),
    );
  }

  @override
  Future<Object?> delete(OfflineSyncEngine engine, Row seen) =>
      engine.sendMutation(
        'DELETE',
        path,
        optimistic: OfflineOp(TripOfflineOps.entryDelete, 't', const {
          'entryId': 5,
        }),
      );
}

class NoteSubject extends Subject {
  const NoteSubject();

  static const _wire = {
    'note': 'note',
    'flightNo': 'flight_no',
    'airline': 'airline',
  };

  @override
  String get name => '筆記';
  @override
  bool get asksBeforeDelete => true;
  @override
  String get path => '/trips/t/notes/flights/9';
  @override
  String get listPath => '/trips/t/notes';
  @override
  List<String> get fields => const ['note', 'flightNo', 'airline'];
  @override
  Row get original => {
    'id': 9,
    'note': 'note0',
    'flightNo': 'flightNo0',
    'airline': 'airline0',
    'version': 1,
  };

  @override
  Object snapshot(Row? row) => {
    'flights': [?row],
  };

  @override
  Row? rowIn(Object? snapshot) =>
      ((snapshot as Map?)?['flights'] as List?)?.firstOrNull as Row?;

  @override
  Future<Object?> patch(
    OfflineSyncEngine engine,
    Row seen,
    Row changes, {
    bool knowsScreen = true,
  }) {
    final body = {for (final e in changes.entries) _wire[e.key]!: e.value};
    return engine.sendMutation(
      'PATCH',
      path,
      body: {...body, 'expectedVersion': seen['version']},
      optimistic: OfflineOp(TripOfflineOps.noteUpdate, 't', {
        'sectionKey': 'flights',
        'rowId': 9,
        'fields': body,
      }, seen: knowsScreen ? seen : null),
    );
  }

  @override
  Future<Object?> delete(OfflineSyncEngine engine, Row seen) =>
      engine.sendMutation(
        'DELETE',
        path,
        query: {'expectedVersion': seen['version']},
        optimistic: OfflineOp(TripOfflineOps.noteDelete, 't', const {
          'sectionKey': 'flights',
          'rowId': 9,
        }, seen: seen),
      );
}

const subjects = <Subject>[ExpenseSubject(), EntrySubject(), NoteSubject()];

Never offline() => throw OfflineSendFailure(
  cause: Exception('離線'),
  stackTrace: StackTrace.current,
  isOffline: true,
);

ApiError failure(int status, String code, [Row extra = const {}]) =>
    ApiError.fromResponse(status, {
      'error': {'code': code, 'message': code, ...extra},
    });

class SyncSimulation {
  SyncSimulation(this.subject, {CacheStore? store})
    : store = store ?? InMemoryCacheStore() {
    row = {...subject.original};
    engine = openEngine();
  }

  final Subject subject;
  final CacheStore store;
  late OfflineSyncEngine engine;
  Row? row;
  bool online = true;
  final List<Row> saved = [];

  /// 正在送出的修改內容。
  Row sending = const {};

  void Function(String method)? beforeRequest;
  void Function(Row changes)? onSave;
  bool Function()? loseResponse;
  Future<void> Function(String method)? hold;
  void Function(Row row)? onRefused;

  static final registry = OfflineOpRegistry([
    ...TripOfflineOps.specs,
    ...ExpenseOfflineOps.specs,
  ]);

  OfflineSyncEngine openEngine() =>
      engine = OfflineSyncEngine(send: send, store: store, registry: registry);

  Future<Object?> send(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
  }) async {
    if (!online) offline();
    await hold?.call(method);
    sending = body is Map ? body.cast<String, dynamic>() : const {};
    beforeRequest?.call(method);
    if (method == 'GET') {
      return subject.snapshot(row == null ? null : {...row!});
    }
    if (method == 'POST') return row = subject.created(body! as Map);
    if (path.contains('/-')) throw failure(400, 'DATA_VALIDATION');
    final now = row;
    if (now == null) throw failure(404, 'DATA_NOT_FOUND');
    if (path != subject.path) throw failure(404, 'DATA_NOT_FOUND');
    if (method == 'DELETE') {
      final expected = query?['expectedVersion'];
      if (expected == null && subject.needsVersion) {
        throw failure(400, 'DATA_VALIDATION');
      }
      if (expected != null && expected != now['version']) throw stale(now);
      row = null;
      if (loseResponse?.call() ?? false) offline();
      return {'ok': true};
    }
    final changes = <String, dynamic>{
      for (final e in (body as Map).entries)
        if (e.key != 'expectedVersion') snakeToCamel(e.key as String): e.value,
    };
    final expected = body['expectedVersion'];
    if (changes.isEmpty || expected == null && subject.needsVersion) {
      throw failure(400, 'DATA_VALIDATION');
    }
    if (expected != null && expected != now['version']) throw stale(now);
    if (!subject.accepts({...now, ...changes})) {
      onRefused?.call({...now, ...changes});
      throw failure(400, 'DATA_VALIDATION');
    }
    onSave?.call(changes);
    saved.add(changes);
    final next = row = {
      ...now,
      ...changes,
      'version': (now['version'] as int) + 1,
    };
    if (loseResponse?.call() ?? false) offline();
    return {...next};
  }

  ApiError stale(Row now) => failure(409, 'STALE_ENTRY', {
    if (subject is LedgerSubject) 'current': {...now},
  });

  void partner(Row changes) =>
      row = {...row!, ...changes, 'version': (row!['version'] as int) + 1};

  Future<Row?> look() async => subject.rowIn(
    online
        ? await engine.reconcileFresh(
            subject.cacheKey,
            await send('GET', subject.listPath),
          )
        : (await engine.readStale(subject.cacheKey))?.data,
  );

  Future<void> edit(Row changes) async {
    final seen = await look();
    await subject.patch(engine, seen!, changes);
  }

  Future<void> remove() async => subject.delete(engine, (await look())!);

  Future<void> whileOffline(Future<void> Function() action) async {
    online = false;
    await action();
    online = true;
  }

  Future<List<ConflictRecord>> conflicts() => store.readConflicts();
}
