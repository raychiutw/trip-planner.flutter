import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/cache/cache_keys.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/models/expense_ledger.dart';

import 'fake_ledger_server.dart';

Map<String, dynamic> _member(String id, String name, {int version = 0}) => {
  'id': id,
  'name': name,
  'userId': null,
  'defaultIncluded': true,
  'defaultShares': 1,
  'sortOrder': 0,
  'version': version,
};

Map<String, dynamic> _expenseBody({int amount = 1000, String title = '拉麵'}) => {
  'currency': 'JPY',
  'amount': amount,
  'payerId': 'm-a',
  'splitMethod': 'equal',
  'splits': [
    {'memberId': 'm-a'},
    {'memberId': 'm-b'},
  ],
  'title': title,
  'date': null,
  'category': null,
  'note': null,
};

void main() {
  late FakeLedgerServer server;
  late InMemoryCacheStore cache;
  late ExpenseRepository repo;
  late ApiClient client;

  setUp(() {
    server = FakeLedgerServer(
      members: [_member('m-a', '阿明'), _member('m-b', '小美')],
    );
    cache = InMemoryCacheStore();
    final dio = Dio()..httpClientAdapter = server;
    client = ApiClient(dio: dio, cacheStore: cache);
    repo = ExpenseRepository(client: client);
  });

  Future<ExpenseLedger> current() => repo.watchLedger('t').last;

  test('watchLedger：GET /trips/:id/ledger 轉成帳本', () async {
    final ledger = await current();
    expect(ledger.members.map((m) => m.name), ['阿明', '小美']);
    expect(ledger.canWrite, isTrue);
    expect(server.requests, ['GET /trips/t/ledger']);
  });

  test('從沒在線上打開過的帳本，離線時讀取失敗且是離線錯誤', () async {
    server.online = false;
    await expectLater(
      repo.watchLedger('t'),
      emitsError(
        isA<DioException>().having(isOfflineError, 'isOfflineError', isTrue),
      ),
    );
  });

  test('線上寫入只失效帳本快取，不清行程天數與筆記的快取', () async {
    await current();
    final daysKey = cacheKeyFor('GET', '/trips/t/days', const {'all': '1'});
    final notesKey = cacheKeyFor('GET', '/trips/t/notes');
    final tripKey = cacheKeyFor('GET', '/trips/t');
    await cache.writeResponse(daysKey, const []);
    await cache.writeResponse(notesKey, const {});
    await cache.writeResponse(tripKey, const {'id': 't'});

    await repo.submit(
      't',
      LedgerOp.put(LedgerCollection.expenses, 'e-1', _expenseBody()),
    );

    expect(
      await cache.readResponse(cacheKeyFor('GET', '/trips/t/ledger')),
      isNull,
    );
    expect(await cache.readResponse(daysKey), isNotNull);
    expect(await cache.readResponse(notesKey), isNotNull);
    expect(await cache.readResponse(tripKey), isNotNull);
    expect(server.expenses.single['id'], 'e-1');
  });

  test('離線先新增再修改：本機帳本立即反映，連線後依序同步成功', () async {
    await current();
    server.online = false;

    await repo.submit(
      't',
      LedgerOp.put(LedgerCollection.expenses, 'e-1', _expenseBody()),
    );
    final added = (await current()).expenses.single;
    await repo.submit(
      't',
      LedgerOp.patch(LedgerCollection.expenses, 'e-1', added.version, {
        'title': '一蘭拉麵',
      }),
    );
    expect((await current()).expenses.single.title, '一蘭拉麵');

    server.online = true;
    final result = await client.flushQueue();

    expect(result.synced, 2);
    expect(result.conflicts, isEmpty);
    expect(server.expenses.single['title'], '一蘭拉麵');
    expect(server.expenses.single['version'], 2);
    expect((await current()).expenses.single.title, '一蘭拉麵');
  });

  test('離線先新增再刪除：連線後兩筆都同步，伺服器上沒有這筆', () async {
    await current();
    server.online = false;

    await repo.submit(
      't',
      LedgerOp.put(LedgerCollection.expenses, 'e-1', _expenseBody()),
    );
    final added = (await current()).expenses.single;
    await repo.submit(
      't',
      LedgerOp.delete(LedgerCollection.expenses, 'e-1', added.version),
    );
    expect((await current()).expenses, isEmpty);

    server.online = true;
    final result = await client.flushQueue();

    expect(result.synced, 2);
    expect(server.expenses, isEmpty);
  });

  test('離線新增分帳成員再改名，連線後同步', () async {
    await current();
    server.online = false;

    await repo.submit(
      't',
      LedgerOp.put(LedgerCollection.members, 'm-c', {'name': '阿嬤'}),
    );
    final added = (await current()).members.firstWhere((m) => m.id == 'm-c');
    await repo.submit(
      't',
      LedgerOp.patch(LedgerCollection.members, 'm-c', added.version, {
        'name': '外婆',
      }),
    );

    server.online = true;
    await client.flushQueue();

    expect(server.members.last['name'], '外婆');
  });

  test('自動帶入的成員（版本 0）離線改名，連線後帶 expectedVersion 0 同步', () async {
    await current();
    server.online = false;
    await repo.submit(
      't',
      LedgerOp.patch(LedgerCollection.members, 'm-b', 0, {'name': '小美美'}),
    );
    expect((await current()).members.last.name, '小美美');

    server.online = true;
    final result = await client.flushQueue();

    expect(result.synced, 1);
    expect(server.members.last['name'], '小美美');
  });

  group('支出的金額、幣別、分攤方式與分攤值視為一組', () {
    setUp(() {
      server.expenses.add({..._expenseBody(), 'id': 'e-1', 'version': 1});
    });

    test('我改金額、別人改分攤：整組列為衝突，不自動送出', () async {
      await current();
      server.online = false;
      await repo.submit(
        't',
        LedgerOp.patch(LedgerCollection.expenses, 'e-1', 1, {'amount': 2000}),
      );
      server.expenses.single
        ..['splits'] = [
          {'memberId': 'm-a'},
        ]
        ..['version'] = 2;

      server.online = true;
      final result = await client.flushQueue();

      expect(result.conflicts, hasLength(1));
      final conflict = (await cache.readConflicts()).single;
      expect(conflict.conflictFields.toSet(), {
        'amount',
        'currency',
        'splitMethod',
        'splits',
      });
      expect(server.expenses.single['amount'], 1000);
    });

    test('我改名稱、別人改金額：自動合併後只送名稱', () async {
      await current();
      server.online = false;
      await repo.submit(
        't',
        LedgerOp.patch(LedgerCollection.expenses, 'e-1', 1, {'title': '晚餐'}),
      );
      server.expenses.single
        ..['amount'] = 3000
        ..['version'] = 2;

      server.online = true;
      final result = await client.flushQueue();

      expect(result.synced, 1);
      expect(server.expenses.single['title'], '晚餐');
      expect(server.expenses.single['amount'], 3000);
    });
  });

  group('還款', () {
    Map<String, Object?> repayment({String currency = 'JPY'}) => {
      'currency': currency,
      'amount': 500,
      'fromId': 'm-b',
      'toId': 'm-a',
      'date': '2027-03-14',
      'note': null,
    };

    test('離線記還款：本機帳本立即有這筆，連線後送到伺服器', () async {
      await current();
      server.online = false;

      await repo.submit(
        't',
        LedgerOp.put(LedgerCollection.repayments, 'r-1', repayment()),
      );
      final local = (await current()).repayments.single;
      expect(local.amount, 500);
      expect(local.fromId, 'm-b');

      server.online = true;
      final result = await client.flushQueue();

      expect(result.synced, 1);
      expect(server.repayments.single['id'], 'r-1');
      expect(server.requests, contains('PUT /trips/t/repayments/r-1'));
    });
  });

  group('被拒絕時存進衝突待處理', () {
    test('離線記的支出被伺服器拒絕：不丟掉，連同原因與送出內容存進衝突待處理', () async {
      await current();
      server.online = false;
      await repo.submit(
        't',
        LedgerOp.put(LedgerCollection.expenses, 'e-1', {
          ..._expenseBody(),
          'currency': 'KRW',
        }),
      );

      server.online = true;
      final result = await client.flushQueue();

      expect(result.conflicts, hasLength(1));
      final conflict = (await cache.readConflicts()).single;
      expect(conflict.kind, ConflictKind.rejected);
      expect(conflict.errorCode, 'EXPENSE_INVALID');
      expect(conflict.reason, 'CURRENCY_NOT_ALLOWED');
      expect(conflict.method, 'PUT');
      expect((conflict.body as Map)['currency'], 'KRW');
      expect(server.expenses, isEmpty);
    });

    test('離線記的還款被拒絕也存進衝突待處理', () async {
      await current();
      server.online = false;
      await repo.submit(
        't',
        LedgerOp.put(LedgerCollection.repayments, 'r-1', {
          'currency': 'KRW',
          'amount': 500,
          'fromId': 'm-b',
          'toId': 'm-a',
          'date': '2027-03-14',
        }),
      );

      server.online = true;
      await client.flushQueue();

      expect((await cache.readConflicts()).single.type, 'repayment.put');
    });
  });

  group('離線刪除時那筆已被別人改過', () {
    setUp(() {
      server.expenses.add({..._expenseBody(), 'id': 'e-1', 'version': 1});
    });

    Future<ConflictRecord> deleteWhileEdited() async {
      await current();
      server.online = false;
      await repo.submit(
        't',
        const LedgerOp.delete(LedgerCollection.expenses, 'e-1', 1),
      );
      server.expenses.single
        ..['amount'] = 1800
        ..['version'] = 2;
      server.online = true;
      final result = await client.flushQueue();
      expect(result.conflicts, hasLength(1));
      return (await cache.readConflicts()).single;
    }

    test('進衝突待處理，附上對方改過的版本', () async {
      final conflict = await deleteWhileEdited();

      expect(conflict.kind, ConflictKind.deleteStale);
      expect(conflict.method, 'DELETE');
      expect(conflict.theirs['amount'], 1800);
      expect(conflict.newVersion, 2);
      expect(server.expenses, hasLength(1));
    });

    test('選「仍要刪除」：帶對方的版本重送刪除', () async {
      final conflict = await deleteWhileEdited();

      await client.resolveConflictKeepOurs(conflict);

      expect(server.expenses, isEmpty);
      expect(await cache.readConflicts(), isEmpty);
    });

    test('選保留對方的：不刪除，衝突移除', () async {
      final conflict = await deleteWhileEdited();

      await client.resolveConflictKeepTheirs(conflict);

      expect(server.expenses.single['amount'], 1800);
      expect(await cache.readConflicts(), isEmpty);
    });
  });
}
