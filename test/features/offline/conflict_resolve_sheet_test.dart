import 'dart:async';
import 'dart:typed_data';

import '../../helpers/semantics_flags.dart';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/cache/cache_keys.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_providers.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/split_core.dart';
import 'package:tripline/features/offline/conflict_resolve_sheet.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/theme/app_theme.dart';

ConflictRecord _conflict() => ConflictRecord(
  id: 'c1',
  type: 'entry.update',
  path: '/trips/t/entries/7',
  body: const {'title': '我的標題'},
  args: const {'entryId': 7, 'title': '我的標題'},
  cacheKey: cacheKeyFor('GET', '/trips/t/days', const {'all': '1'}),
  ours: const {'title': '我的標題'},
  theirs: const {'title': '對方標題'},
  newVersion: 5,
  conflictFields: const ['title'],
  createdAt: 't',
);

class _OfflineClient extends ApiClient {
  _OfflineClient({super.cacheStore});

  @override
  Future<bool> resolveConflictKeepOurs(ConflictRecord c) async =>
      throw DioException(
        requestOptions: RequestOptions(path: c.path),
        type: DioExceptionType.connectionError,
      );
}

class _NoNetwork implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => throw DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
  );

  @override
  void close({bool force = false}) {}
}

class _NewConflictClient extends ApiClient {
  _NewConflictClient({required CacheStore cacheStore, required this.next})
    : _store = cacheStore,
      super(cacheStore: cacheStore);

  final CacheStore _store;
  final ConflictRecord next;

  @override
  Future<bool> resolveConflictKeepOurs(ConflictRecord c) async {
    await _store.replaceConflict(c.id, next);
    return true;
  }
}

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

void main() {
  testWidgets('解決衝突後重新讀取帳本', (tester) async {
    final cache = InMemoryCacheStore();
    await cache.appendConflict(_conflict());
    final repo = _MockExpenseRepo();
    var reads = 0;
    when(() => repo.watchLedger('t')).thenAnswer((_) {
      reads++;
      return Stream.value(
        ExpenseLedger.fromJson(const {'tripId': 't', 'canWrite': true}),
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheStoreProvider.overrideWithValue(cache),
          apiClientProvider.overrideWithValue(ApiClient(cacheStore: cache)),
          expenseRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(expenseLedgerProvider('t'));
              return Scaffold(
                body: FilledButton(
                  onPressed: () => showConflictResolveSheet(context, ref),
                  child: const Text('開啟'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);

    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-c1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('conflict-apply')));
    await tester.pumpAndSettle();

    expect(await cache.readConflicts(), isEmpty);
    expect(reads, 2);
  });

  testWidgets('衝突清單讀取失敗：說明並可重試，不說沒有衝突', (tester) async {
    final cache = InMemoryCacheStore();
    await cache.appendConflict(_conflict());
    var fails = true;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          cacheStoreProvider.overrideWithValue(cache),
          apiClientProvider.overrideWithValue(ApiClient(cacheStore: cache)),
          tripDaysProvider.overrideWith((ref, id) => Stream.value(const [])),
          syncConflictRecordsProvider.overrideWith(
            (ref) => fails
                ? Stream.error(StateError('讀不到'))
                : Stream.value([_conflict()]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: FilledButton(
                onPressed: () => showConflictResolveSheet(context, ref),
                child: const Text('開啟'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conflict-empty')), findsNothing);

    fails = false;
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conflict-card-c1')), findsOneWidget);
  });

  testWidgets('再點一次取消選擇；沒選任何一筆時關閉，衝突留著', (tester) async {
    final semantics = tester.ensureSemantics();
    final cache = InMemoryCacheStore();
    await cache.appendConflict(_conflict());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheStoreProvider.overrideWithValue(cache),
          apiClientProvider.overrideWithValue(ApiClient(cacheStore: cache)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: FilledButton(
                onPressed: () => showConflictResolveSheet(context, ref),
                child: const Text('開啟'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    expect(find.text('已選 0 / 1 筆'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-c1')));
    await tester.pump();
    final theirs = find.byKey(const ValueKey('conflict-keep-theirs-c1'));
    final ours = find.byKey(const ValueKey('conflict-keep-ours-c1'));
    expect(tester.isSelectedOf(theirs), isTrue);
    expect(tester.isSelectedOf(ours), isFalse);
    // A20：已選項要有勾選記號，不能只靠填色。
    Finder check(Finder row) => find.descendant(
      of: row,
      matching: find.byIcon(CupertinoIcons.checkmark),
    );
    expect(check(theirs), findsOneWidget);
    expect(check(ours), findsNothing);
    expect(find.text('已選 1 / 1 筆'), findsOneWidget);
    await tester.tap(ours);
    await tester.pump();
    expect(check(ours), findsOneWidget);
    expect(check(theirs), findsNothing);
    await tester.tap(ours);
    await tester.pump();
    expect(find.text('已選 0 / 1 筆'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('conflict-card-c1')), findsNothing);
    expect(await cache.readConflicts(), hasLength(1));
    semantics.dispose();
  });

  group('分帳的衝突', () {
    const ledgerKey = 'GET /trips/t/ledger';
    final ledger = ExpenseLedger.fromJson(const {
      'tripId': 't',
      'settings': {
        'tripId': 't',
        'homeCurrency': 'TWD',
        'travelCurrencies': ['JPY'],
        'version': 1,
      },
      'members': [
        {'id': 'm-a', 'name': '阿明'},
        {'id': 'm-b', 'name': '小美', 'userId': 'u-b'},
      ],
      'expenses': [
        {
          'id': 'e-1',
          'currency': 'JPY',
          'amount': 1800,
          'payerId': 'm-a',
          'splitMethod': 'equal',
          'splits': [
            {'memberId': 'm-a'},
            {'memberId': 'm-b'},
          ],
          'title': '拉麵',
          'date': '2027-03-12',
          'version': 2,
          'updatedBy': 'u-b',
        },
      ],
      'myMemberId': 'm-a',
      'canWrite': true,
    });
    late InMemoryCacheStore cache;
    late _MockExpenseRepo repo;
    late List<LedgerOp> submitted;

    setUpAll(() {
      registerFallbackValue(
        const LedgerOp.delete(LedgerCollection.expenses, 'x', 0),
      );
    });

    Future<void> open(
      WidgetTester tester,
      ConflictRecord conflict, {
      ApiClient Function(CacheStore cache)? client,
      Stream<ExpenseLedger>? ledgers,
    }) async {
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      cache = InMemoryCacheStore();
      await cache.appendConflict(conflict);
      repo = _MockExpenseRepo();
      submitted = [];
      when(
        () => repo.watchLedger('t'),
      ).thenAnswer((_) => ledgers ?? Stream.value(ledger));
      when(() => repo.submit(any(), any())).thenAnswer((inv) async {
        submitted.add(inv.positionalArguments[1] as LedgerOp);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheStoreProvider.overrideWithValue(cache),
            apiClientProvider.overrideWithValue(
              client?.call(cache) ?? ApiClient(cacheStore: cache),
            ),
            expenseRepositoryProvider.overrideWithValue(repo),
            tripDaysProvider.overrideWith(
              (ref, tripId) => Stream.value([
                TripDay.fromJson(const {
                  'id': 1,
                  'dayNum': 1,
                  'version': 1,
                  'timeline': [
                    {
                      'id': 7,
                      'sortOrder': 0,
                      'version': 1,
                      'displayTitle': '首里城',
                    },
                  ],
                }),
              ]),
            ),
            expenseCurrenciesProvider.overrideWithValue(const [
              Currency(code: 'JPY', decimals: 0, countries: []),
              Currency(code: 'TWD', decimals: 0, countries: []),
            ]),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: FilledButton(
                  onPressed: () => showConflictResolveSheet(context, ref),
                  child: const Text('開啟'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('開啟'));
      await tester.pumpAndSettle();
    }

    Finder inCard(String id, String text) => find.descendant(
      of: find.byKey(ValueKey('conflict-card-$id')),
      matching: find.text(text),
    );

    testWidgets('雙方都改到金額與分攤：一起選，金額依幣別格式化，分攤顯示人數與方式', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 's1',
          type: 'expense.patch',
          path: '/trips/t/expenses/e-1',
          body: const {'amount': 2000, 'title': '一蘭', 'expectedVersion': 1},
          args: const {
            'id': 'e-1',
            'body': {'amount': 2000, 'title': '一蘭'},
            'expectedVersion': 1,
          },
          cacheKey: ledgerKey,
          ours: const {'amount': 2000, 'title': '一蘭'},
          theirs: const {
            'amount': 1000,
            'currency': 'JPY',
            'splitMethod': 'exact',
            'splits': [
              {'memberId': 'm-b', 'value': 1000},
            ],
            'title': '拉麵',
          },
          base: const {
            'amount': 1800,
            'currency': 'JPY',
            'splitMethod': 'equal',
            'splits': [
              {'memberId': 'm-a'},
              {'memberId': 'm-b'},
            ],
            'title': '拉麵',
          },
          newVersion: 2,
          conflictFields: const ['amount', 'currency', 'splitMethod', 'splits'],
          createdAt: 't',
        ),
      );

      expect(inCard('s1', '一蘭 · 金額與分攤（一起選）'), findsOneWidget);
      expect(inCard('s1', '你的：¥2,000，2 人均分'), findsOneWidget);
      expect(inCard('s1', '小美的：¥1,000，1 人指定金額'), findsOneWidget);
      expect(inCard('s1', '每人：阿明、小美'), findsOneWidget);
      expect(inCard('s1', '每人：小美 ¥1,000'), findsOneWidget);
      expect(inCard('s1', '名稱只有你改到，會自動合併。'), findsOneWidget);
      expect(inCard('s1', '放棄這次修改'), findsOneWidget);
      expect(inCard('s1', '保留雲端版本，你的變更都不送出'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('conflict-discard-s1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();
      expect(await cache.readConflicts(), isEmpty);
    });

    testWidgets('離線時處理失敗：說明沒處理成功，選擇還在，之後可以直接關閉', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 's2',
          type: 'expense.patch',
          path: '/trips/t/expenses/e-1',
          body: const {'title': '一蘭', 'expectedVersion': 1},
          args: const {'id': 'e-1'},
          cacheKey: ledgerKey,
          ours: const {'title': '一蘭'},
          theirs: const {'title': '豚骨拉麵'},
          base: const {'title': '拉麵'},
          newVersion: 2,
          conflictFields: const ['title'],
          createdAt: 't',
        ),
        client: (cache) => _OfflineClient(cacheStore: cache),
      );
      expect(inCard('s2', '放棄這次修改'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('conflict-keep-ours-s2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();

      expect(find.text('有變更沒處理成功，請再試一次。'), findsOneWidget);
      expect(find.text('已選 1 / 1 筆'), findsOneWidget);
      expect(await cache.readConflicts(), hasLength(1));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('conflict-card-s2')), findsNothing);
      expect(await cache.readConflicts(), hasLength(1));
    });

    ConflictRecord stopConflict({
      Map<String, dynamic> ours = const {
        'description': '我的說明',
        'startTime': '10:00',
      },
      Map<String, dynamic> theirs = const {
        'description': '對方的說明',
        'startTime': '09:00',
      },
    }) => ConflictRecord(
      id: 'n1',
      type: 'entry.update',
      path: '/trips/t/entries/7',
      body: {
        'description': ours['description'],
        'start_time': ours['startTime'],
        'expectedVersion': 1,
      },
      args: {'entryId': 7, ...ours},
      cacheKey: cacheKeyFor('GET', '/trips/t/days', const {'all': '1'}),
      ours: ours,
      theirs: theirs,
      base: const {'description': '原本', 'startTime': '09:00'},
      newVersion: 2,
      conflictFields: const ['description'],
      createdAt: 't',
    );

    testWidgets('停留點選「對方的」：說明用對方的，只有我改到的時間照樣送出', (tester) async {
      await open(
        tester,
        stopConflict(),
        client: (cache) => ApiClient(
          cacheStore: cache,
          dio: Dio()..httpClientAdapter = _NoNetwork(),
        ),
      );

      expect(inCard('n1', '首里城 · 說明'), findsOneWidget);
      expect(inCard('n1', '開始時間只有你改到，會自動合併。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-n1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();

      expect(await cache.readConflicts(), isEmpty);
      expect((await cache.readQueue()).single.body, {
        'start_time': '10:00',
        'expectedVersion': 2,
      });
    });

    testWidgets('選好後內容被背景同步換掉：取消選擇並請使用者重選，不套用到沒看過的內容', (tester) async {
      await open(tester, stopConflict());
      await tester.tap(find.byKey(const ValueKey('conflict-keep-ours-n1')));
      await tester.pump();
      expect(find.text('已選 1 / 1 筆'), findsOneWidget);

      await cache.replaceConflict(
        'n1',
        stopConflict(
          theirs: const {'description': '對方又改了', 'startTime': '09:00'},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('內容剛有更新，請重新選擇。'), findsOneWidget);
      expect(find.text('已選 0 / 1 筆'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();
      expect(
        (await cache.readConflicts()).single.theirs['description'],
        '對方又改了',
      );
      expect(await cache.readQueue(), isEmpty);

      await tester.tap(find.byKey(const ValueKey('conflict-keep-ours-n1')));
      await tester.pumpAndSettle();
      expect(find.text('內容剛有更新，請重新選擇。'), findsNothing);
      expect(find.text('已選 1 / 1 筆'), findsOneWidget);
    });

    testWidgets('處理完一筆又產生新衝突：視窗留著並提示，不直接關閉', (tester) async {
      await open(
        tester,
        stopConflict(),
        client: (cache) => _NewConflictClient(
          cacheStore: cache,
          next: ConflictRecord.fromMap({...stopConflict().toMap(), 'id': 'n2'}),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('conflict-keep-ours-n1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();

      expect(find.text('處理完又有新的衝突，請再選一次。'), findsOneWidget);
      expect(find.byKey(const ValueKey('conflict-card-n2')), findsOneWidget);
      expect(find.text('已選 0 / 1 筆'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('conflict-keep-ours-n2')));
      await tester.pumpAndSettle();
      expect(find.text('處理完又有新的衝突，請再選一次。'), findsNothing);
    });

    ConflictRecord rejectedTitle() => ConflictRecord(
      id: 'r2',
      kind: ConflictKind.rejected,
      errorCode: 'DATA_VALIDATION',
      type: 'expense.patch',
      path: '/trips/t/expenses/e-1',
      body: const {'title': '一蘭', 'expectedVersion': 2},
      args: const {
        'id': 'e-1',
        'body': {'title': '一蘭'},
        'expectedVersion': 2,
      },
      cacheKey: ledgerKey,
      ours: const {'title': '一蘭'},
      theirs: const {},
      base: const {'title': '拉麵'},
      newVersion: null,
      conflictFields: const [],
      createdAt: 't',
    );

    group('被拒絕之後、打開修正之前旅伴就改過', () {
      ExpenseLedger changed({
        Map<String, Object?> expense = const {},
        Map<String, Object?> member = const {},
        Map<String, Object?> repayment = const {},
      }) => ExpenseLedger.fromJson({
        'tripId': 't',
        'canWrite': true,
        'myMemberId': 'm-a',
        'settings': const {
          'tripId': 't',
          'homeCurrency': 'TWD',
          'travelCurrencies': ['JPY'],
          'version': 1,
        },
        'members': [
          const {'id': 'm-a', 'name': '阿明'},
          {'id': 'm-b', 'name': '小美', 'version': 2, ...member},
        ],
        'expenses': [
          {
            'id': 'e-1',
            'currency': 'JPY',
            'amount': 1800,
            'payerId': 'm-a',
            'splitMethod': 'equal',
            'splits': const [
              {'memberId': 'm-a', 'value': null},
              {'memberId': 'm-b', 'value': null},
            ],
            'title': '拉麵',
            'date': '2027-03-12',
            'version': 3,
            ...expense,
          },
        ],
        'repayments': [
          {
            'id': 'r-1',
            'currency': 'JPY',
            'amount': 500,
            'fromId': 'm-b',
            'toId': 'm-a',
            'date': '2027-03-12',
            'note': '原本',
            'version': 3,
            ...repayment,
          },
        ],
      });

      ConflictRecord rejected(
        String type,
        String path,
        Map<String, dynamic> mine,
        Map<String, dynamic> base,
      ) => ConflictRecord(
        id: 'r2',
        kind: ConflictKind.rejected,
        errorCode: 'DATA_VALIDATION',
        type: type,
        path: '/trips/t/$path',
        body: {...mine, 'expectedVersion': 1},
        args: {'id': path.split('/').last, 'body': mine},
        cacheKey: ledgerKey,
        ours: mine,
        theirs: const {},
        base: base,
        newVersion: null,
        conflictFields: const [],
        createdAt: 't',
      );

      Future<void> openFix(
        WidgetTester tester,
        ConflictRecord record,
        ExpenseLedger now,
      ) async {
        await open(tester, record, ledgers: Stream.value(now));
        await tester.tap(find.byKey(const ValueKey('conflict-fix-r2')));
        await tester.pumpAndSettle();
      }

      Future<void> submit(WidgetTester tester, String key) async {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      for (final (name, record, now, submitKey, theirs, mine) in [
        (
          '支出',
          rejected(
            'expense.patch',
            'expenses/e-1',
            const {'title': '一蘭'},
            const {'title': '拉麵'},
          ),
          changed(expense: const {'title': '旅伴改的'}),
          'expense-form-submit',
          '旅伴改的',
          const {'title': '一蘭'},
        ),
        (
          '還款',
          rejected(
            'repayment.patch',
            'repayments/r-1',
            const {'note': '我的備註'},
            const {'note': '原本'},
          ),
          changed(repayment: const {'note': '旅伴備註'}),
          'repayment-form-submit',
          '旅伴備註',
          const {'note': '我的備註'},
        ),
        (
          '成員',
          rejected(
            'expenseMember.patch',
            'expense-members/m-b',
            const {'name': '美美'},
            const {'name': '小美'},
          ),
          changed(member: const {'name': '旅伴取的名字'}),
          'expense-member-submit',
          '旅伴取的名字',
          const {'name': '美美'},
        ),
      ]) {
        testWidgets('$name：同一欄都改過，存檔前先問並列出旅伴的內容', (tester) async {
          await openFix(tester, record, now);
          await submit(tester, submitKey);

          expect(find.text('保留你的版本？'), findsOneWidget);
          expect(find.textContaining(theirs), findsOneWidget);
          await tester.tap(find.text('繼續編輯'));
          await tester.pumpAndSettle();
          expect(submitted, isEmpty);
          expect(await cache.readConflicts(), hasLength(1));

          await submit(tester, submitKey);
          await tester.tap(find.text('保留我的版本'));
          await tester.pumpAndSettle();
          expect(submitted.single.body, mine);
          expect(await cache.readConflicts(), isEmpty);
        });
      }

      testWidgets('支出：旅伴改的是別欄，用雲端的而且不用問', (tester) async {
        await openFix(
          tester,
          rejected(
            'expense.patch',
            'expenses/e-1',
            const {'title': '一蘭', 'note': '原本備註'},
            const {'title': '拉麵', 'note': '原本備註'},
          ),
          changed(expense: const {'note': '旅伴備註'}),
        );
        expect(find.text('旅伴備註'), findsOneWidget);
        await submit(tester, 'expense-form-submit');
        expect(find.text('保留你的版本？'), findsNothing);
        expect(submitted.single.body, {'title': '一蘭'});
      });

      testWidgets('支出：我改金額、旅伴改分攤，整組先問，用我的那一組存', (tester) async {
        const splits = [
          {'memberId': 'm-a'},
          {'memberId': 'm-b'},
        ];
        await openFix(
          tester,
          rejected(
            'expense.patch',
            'expenses/e-1',
            const {'amount': 2000},
            const {
              'amount': 1800,
              'currency': 'JPY',
              'splitMethod': 'equal',
              'splits': splits,
            },
          ),
          changed(
            expense: const {
              'splits': [
                {'memberId': 'm-b'},
              ],
            },
          ),
        );
        await submit(tester, 'expense-form-submit');
        expect(find.text('保留你的版本？'), findsOneWidget);
        await tester.tap(find.text('保留我的版本'));
        await tester.pumpAndSettle();
        expect(submitted.single.body, {'amount': 2000, 'splits': splits});
      });

      testWidgets('支出：改回雲端的內容就不用問', (tester) async {
        await openFix(
          tester,
          rejected(
            'expense.patch',
            'expenses/e-1',
            const {'title': '一蘭'},
            const {'title': '拉麵'},
          ),
          changed(expense: const {'title': '旅伴改的'}),
        );
        await tester.enterText(
          find.byKey(const ValueKey('expense-title-field')),
          '旅伴改的',
        );
        await tester.pumpAndSettle();
        await submit(tester, 'expense-form-submit');
        expect(find.text('保留你的版本？'), findsNothing);
        expect(submitted, isEmpty);
        expect(await cache.readConflicts(), isEmpty);
      });
    });

    testWidgets('旅伴改過但本機還是舊內容，修正時改回原值：仍送出讓伺服器比對', (tester) async {
      await open(tester, rejectedTitle());
      await tester.tap(find.byKey(const ValueKey('conflict-fix-r2')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        ledger.expenses.first.title!,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.body, {'title': ledger.expenses.first.title});
      expect(op.recheck, {'title'});
    });

    testWidgets('修正到一半紀錄消失：打好的字還在，照樣可以儲存', (tester) async {
      await open(tester, rejectedTitle());
      await tester.tap(find.byKey(const ValueKey('conflict-fix-r2')));
      await tester.pumpAndSettle();
      final title = find.byKey(const ValueKey('expense-title-field'));
      await tester.enterText(title, '一蘭本店');

      await cache.removeConflict('r2');
      await tester.pumpAndSettle();

      expect(find.text('一蘭本店'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted.single.body, {'title': '一蘭本店'});
    });

    testWidgets('修正到一半旅伴又改了：帶打開時看到的版本送出，由伺服器擋下', (tester) async {
      final ledgers = StreamController<ExpenseLedger>();
      addTearDown(ledgers.close);
      ledgers.add(ledger);
      await open(tester, rejectedTitle(), ledgers: ledgers.stream);
      await tester.tap(find.byKey(const ValueKey('conflict-fix-r2')));
      await tester.pumpAndSettle();

      final json = {
        'tripId': 't',
        'canWrite': true,
        'members': const [
          {'id': 'm-a', 'name': '阿明'},
          {'id': 'm-b', 'name': '小美', 'userId': 'u-b'},
        ],
        'expenses': const [
          {
            'id': 'e-1',
            'currency': 'JPY',
            'amount': 9999,
            'payerId': 'm-a',
            'splitMethod': 'equal',
            'splits': [
              {'memberId': 'm-a'},
              {'memberId': 'm-b'},
            ],
            'title': '旅伴改的',
            'version': 3,
          },
        ],
      };
      ledgers.add(ExpenseLedger.fromJson(json));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.expectedVersion, 2);
      expect(op.body, {'title': '一蘭'});
    });

    testWidgets('被拒絕、請修正：說明原因，「修正…」打開編輯，送出後移除這筆衝突', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'r1',
          kind: ConflictKind.rejected,
          errorCode: 'DATA_VALIDATION',
          reason: 'CURRENCY_NOT_ALLOWED',
          method: 'PUT',
          type: 'expense.put',
          path: '/trips/t/expenses/e-9',
          body: const {
            'currency': 'KRW',
            'amount': 38000,
            'payerId': 'm-b',
            'splitMethod': 'equal',
            'splits': [
              {'memberId': 'm-a'},
              {'memberId': 'm-b'},
            ],
            'title': '藥妝店',
            'date': '2027-03-12',
          },
          args: const {'id': 'e-9'},
          cacheKey: ledgerKey,
          ours: const {},
          theirs: const {},
          newVersion: null,
          conflictFields: const [],
          createdAt: 't',
        ),
      );

      expect(inCard('r1', '藥妝店 · 被拒絕、請修正'), findsOneWidget);
      expect(inCard('r1', '你離線時記的'), findsOneWidget);
      expect(inCard('r1', '捨棄這筆'), findsOneWidget);
      expect(inCard('r1', 'KRW 38000 · 小美付 · 2 人均分'), findsOneWidget);
      expect(
        inCard('r1', '幣別「KRW」已不在這趟行程的旅行幣別裡，這筆沒有存進去。修正後再送出，或捨棄這筆。'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('conflict-fix-r1')));
      await tester.pumpAndSettle();
      expect(find.text('修正支出'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-currency-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JPY').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-form-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.put);
      expect(op.id, 'e-9');
      expect(op.body['currency'], 'JPY');
      expect(op.body['amount'], 38000);
      expect(op.body['title'], '藥妝店');
      expect(await cache.readConflicts(), isEmpty);
    });

    testWidgets('被拒絕的新增分帳成員：「修正…」打開成員表單，送出同一個 id 並移除衝突', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'rm1',
          kind: ConflictKind.rejected,
          errorCode: 'DATA_VALIDATION',
          method: 'PUT',
          type: 'expenseMember.put',
          path: '/trips/t/expense-members/m-new',
          body: const {
            'name': '阿嬤',
            'defaultIncluded': false,
            'defaultShares': 2,
          },
          args: const {'id': 'm-new'},
          cacheKey: ledgerKey,
          ours: const {},
          theirs: const {},
          newVersion: null,
          conflictFields: const [],
          createdAt: 't',
        ),
      );

      await tester.tap(find.byKey(const ValueKey('conflict-fix-rm1')));
      await tester.pumpAndSettle();
      expect(find.text('修正分帳成員'), findsOneWidget);
      expect(find.text('阿嬤'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('expense-member-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.put);
      expect(op.collection, LedgerCollection.members);
      expect(op.id, 'm-new');
      expect(op.body, {
        'name': '阿嬤',
        'defaultIncluded': false,
        'defaultShares': 2,
      });
      expect(await cache.readConflicts(), isEmpty);
    });

    testWidgets('被拒絕的修改分帳成員：「修正…」套在目前那位上，只送出改到的欄位', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'rm2',
          kind: ConflictKind.rejected,
          errorCode: 'EXPENSE_MEMBER_USER_TAKEN',
          method: 'PATCH',
          type: 'expenseMember.patch',
          path: '/trips/t/expense-members/m-b',
          body: const {'name': '小美美', 'expectedVersion': 0},
          args: const {'id': 'm-b'},
          cacheKey: ledgerKey,
          ours: const {'name': '小美美'},
          theirs: const {},
          base: const {'name': '小美'},
          newVersion: null,
          conflictFields: const [],
          createdAt: 't',
        ),
      );

      await tester.tap(find.byKey(const ValueKey('conflict-fix-rm2')));
      await tester.pumpAndSettle();
      expect(find.text('修正分帳成員'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-member-submit')));
      await tester.pumpAndSettle();

      final op = submitted.single;
      expect(op.action, LedgerAction.patch);
      expect(op.id, 'm-b');
      expect(op.body, {'name': '小美美'});
      expect(await cache.readConflicts(), isEmpty);
    });

    testWidgets('刪除與修改衝突：你的是刪除這筆，對方的是改過的金額；保留對方的只移除衝突', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'd1',
          kind: ConflictKind.deleteStale,
          errorCode: 'STALE_ENTRY',
          method: 'DELETE',
          type: 'expense.delete',
          path: '/trips/t/expenses/e-1',
          body: null,
          args: const {'id': 'e-1', 'expectedVersion': 1},
          cacheKey: ledgerKey,
          ours: const {},
          theirs: const {
            'id': 'e-1',
            'currency': 'JPY',
            'amount': 1800,
            'payerId': 'm-a',
            'splitMethod': 'equal',
            'splits': [
              {'memberId': 'm-a'},
              {'memberId': 'm-b'},
            ],
            'title': '拉麵',
            'version': 2,
          },
          newVersion: 2,
          conflictFields: const [],
          createdAt: 't',
        ),
      );

      expect(inCard('d1', '拉麵 · 刪除與修改衝突'), findsOneWidget);
      expect(inCard('d1', '仍要刪除'), findsOneWidget);
      expect(inCard('d1', '保留小美的'), findsOneWidget);
      expect(inCard('d1', '¥1,800，2 人均分'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-d1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();

      expect(await cache.readConflicts(), isEmpty);
    });

    testWidgets('右上是「完成」，沒選任何一筆時按下直接關閉', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'd2',
          kind: ConflictKind.rejected,
          errorCode: 'EXPENSE_MEMBER_IN_USE',
          method: 'DELETE',
          type: 'expenseMember.delete',
          path: '/trips/t/expense-members/m-b',
          body: null,
          args: const {'id': 'm-b'},
          cacheKey: ledgerKey,
          ours: const {},
          theirs: const {},
          newVersion: null,
          conflictFields: const [],
          createdAt: 't',
        ),
      );

      expect(inCard('d2', '小美 · 被拒絕、請修正'), findsOneWidget);
      expect(
        inCard('d2', '這位分帳成員已被支出或還款引用，不能刪除。不想再分到新支出，可以改用「取消新支出預設包含」。'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('conflict-fix-d2')), findsNothing);
      await tester.tap(find.bySemanticsLabel('完成'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('conflict-card-d2')), findsNothing);
      expect(await cache.readConflicts(), hasLength(1));
    });

    for (final (type, path, args, title, summary, message) in const [
      (
        'entry.update',
        '/trips/t/entries/7',
        {'entryId': 7, 'description': '改過的說明'},
        '首里城 · 被拒絕、請修正',
        '說明：改過的說明',
        '伺服器不接受這次修改，沒有存進去。',
      ),
      (
        'note.update',
        '/trips/t/notes/flights/9',
        {
          'rowId': 9,
          'fields': {'flight_no': 'NH1'},
        },
        '航班 · 被拒絕、請修正',
        '航班編號：NH1',
        '伺服器不接受這次修改，沒有存進去。',
      ),
    ]) {
      testWidgets('$type 被拒絕：說明原因並列出我改的內容，可以捨棄', (tester) async {
        await open(
          tester,
          ConflictRecord(
            id: 'x1',
            kind: ConflictKind.rejected,
            errorCode: 'DATA_VALIDATION',
            type: type,
            path: path,
            body: const {},
            args: args,
            cacheKey: 'GET /trips/t/x',
            ours: type == 'entry.update'
                ? const {'description': '改過的說明', 'startTime': '09:00'}
                : const {'flightNo': 'NH1', 'airline': 'ANA'},
            theirs: const {},
            base: type == 'entry.update'
                ? const {'description': '原本', 'startTime': '09:00'}
                : const {'flightNo': 'NH0', 'airline': 'ANA'},
            newVersion: null,
            conflictFields: const [],
            createdAt: 't',
          ),
        );

        expect(inCard('x1', title), findsOneWidget);
        expect(inCard('x1', summary), findsOneWidget);
        expect(inCard('x1', message), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('conflict-discard-x1')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('conflict-apply')));
        await tester.pumpAndSettle();
        expect(await cache.readConflicts(), isEmpty);
      });
    }

    for (final (type, path, args, summary) in const [
      (
        'entry.add',
        '/trips/t/days/1/entries',
        {'title': '牧志市場', 'startTime': '09:00', 'note': '買水果'},
        '新增停留點：標題：牧志市場，開始時間：09:00，備註：買水果',
      ),
      (
        'note.create',
        '/trips/t/notes/flights',
        {
          'fields': {'flight_no': 'NH1'},
        },
        '新增筆記：航班編號：NH1',
      ),
      (
        'note.create',
        '/trips/t/notes/flights',
        {'fields': <String, Object?>{}},
        '新增筆記',
      ),
    ]) {
      testWidgets('$summary 被拒絕：列出內容與原因，捨棄後才消失', (tester) async {
        await open(
          tester,
          ConflictRecord(
            id: 'x1',
            kind: ConflictKind.rejected,
            errorCode: 'DATA_VALIDATION',
            method: 'POST',
            type: type,
            path: path,
            body: const {},
            args: args,
            cacheKey: 'GET /trips/t/x',
            ours: const {},
            theirs: const {},
            newVersion: null,
            conflictFields: const [],
            createdAt: 't',
          ),
        );
        expect(inCard('x1', summary), findsOneWidget);
        expect(inCard('x1', '伺服器不接受這次新增，沒有存進去。'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('conflict-discard-x1')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('conflict-apply')));
        await tester.pumpAndSettle();
        expect(await cache.readConflicts(), isEmpty);
      });
    }

    for (final (type, method, path, args, title, summary) in const [
      (
        'entry.update',
        'PATCH',
        '/trips/t/entries/7',
        {'entryId': 7, 'description': '改過的說明'},
        '首里城 · 被拒絕、請修正',
        '說明：改過的說明',
      ),
      (
        'entry.add',
        'POST',
        '/trips/t/days/1/entries',
        {'title': '牧志市場', 'startTime': '09:00', 'note': null},
        '牧志市場 · 被拒絕、請修正',
        '新增停留點：標題：牧志市場，開始時間：09:00',
      ),
      (
        'note.create',
        'POST',
        '/trips/t/notes/flights',
        {
          'fields': {'flight_no': 'NH1'},
        },
        '航班 · 被拒絕、請修正',
        '新增筆記：航班編號：NH1',
      ),
      (
        'note.delete',
        'DELETE',
        '/trips/t/notes/flights/9',
        {'rowId': 9},
        '航班 · 被拒絕、請修正',
        '刪除這則筆記',
      ),
    ]) {
      testWidgets('$type 沒有權限：說明原因並列出內容', (tester) async {
        await open(
          tester,
          ConflictRecord(
            id: 'x1',
            kind: ConflictKind.rejected,
            errorCode: 'PERM_DENIED',
            method: method,
            type: type,
            path: path,
            body: const {},
            args: args,
            cacheKey: 'GET /trips/t/x',
            ours: type == 'entry.update'
                ? const {'description': '改過的說明'}
                : const {},
            theirs: const {},
            newVersion: null,
            conflictFields: const [],
            createdAt: 't',
          ),
        );
        expect(inCard('x1', title), findsOneWidget);
        expect(inCard('x1', summary), findsOneWidget);
        expect(inCard('x1', '你沒有編輯這趟行程的權限，這次的變更沒有存進去。'), findsOneWidget);
      });
    }

    testWidgets('刪除的筆記旅伴剛改過：顯示名稱與改了什麼，選仍要刪除或保留', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'x1',
          kind: ConflictKind.deleteStale,
          errorCode: 'STALE_ENTRY',
          method: 'DELETE',
          type: 'note.delete',
          path: '/trips/t/notes/flights/9',
          body: null,
          args: const {'sectionKey': 'flights', 'rowId': 9},
          cacheKey: 'GET /trips/t/x',
          ours: const {},
          theirs: const {'flightNo': 'NH1', 'note': '改過的', 'version': 2},
          base: const {'flightNo': 'NH1', 'note': '原本', 'version': 1},
          newVersion: 2,
          conflictFields: const [],
          createdAt: 't',
        ),
      );
      expect(inCard('x1', 'NH1 · 刪除與修改衝突'), findsOneWidget);
      expect(inCard('x1', '仍要刪除'), findsOneWidget);
      expect(inCard('x1', '保留對方的'), findsOneWidget);
      expect(inCard('x1', '備註：改過的'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-x1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('conflict-apply')));
      await tester.pumpAndSettle();
      expect(await cache.readConflicts(), isEmpty);
      expect(await cache.readQueue(), isEmpty);
    });

    testWidgets('支出沒有權限：說明原因', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'x1',
          kind: ConflictKind.rejected,
          errorCode: 'PERM_DENIED',
          type: 'expense.patch',
          path: '/trips/t/expenses/e-1',
          body: const {'title': '一蘭'},
          args: const {'id': 'e-1'},
          cacheKey: ledgerKey,
          ours: const {'title': '一蘭'},
          theirs: const {},
          newVersion: null,
          conflictFields: const [],
          createdAt: 't',
        ),
      );
      expect(inCard('x1', '你沒有編輯這趟行程的權限，這次的變更沒有存進去。'), findsOneWidget);
    });

    testWidgets('沒有衝突時說明都已同步', (tester) async {
      await open(
        tester,
        ConflictRecord(
          id: 'g1',
          type: 'expense.patch',
          path: '/trips/t/expenses/e-1',
          body: const {'title': '一蘭'},
          args: const {'id': 'e-1'},
          cacheKey: ledgerKey,
          ours: const {'title': '一蘭'},
          theirs: const {'title': '豚骨拉麵'},
          newVersion: 2,
          conflictFields: const ['title'],
          createdAt: 't',
        ),
      );
      await cache.removeConflict('g1');
      await tester.pumpAndSettle();

      expect(find.text('沒有待處理的衝突'), findsOneWidget);
      expect(find.text('所有變更都已同步。'), findsOneWidget);
    });
  });
}
