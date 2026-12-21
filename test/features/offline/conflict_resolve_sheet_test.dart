import '../../helpers/semantics_flags.dart';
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

  testWidgets('取消衝突選擇只捨棄 pending choice，不呼叫解決 API', (tester) async {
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
    await tester.tap(find.byKey(const ValueKey('conflict-keep-theirs-c1')));
    await tester.pump();
    final theirs = find.byKey(const ValueKey('conflict-keep-theirs-c1'));
    final ours = find.byKey(const ValueKey('conflict-keep-ours-c1'));
    expect(tester.isSelectedOf(theirs), isTrue);
    expect(tester.isSelectedOf(ours), isFalse);
    // A20：已選項要有文字與勾選記號，不能只靠按鈕填色。
    final chosen = find.byKey(const ValueKey('conflict-chosen-c1'));
    expect(
      find.descendant(of: chosen, matching: find.text('已選：對方的')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: chosen,
        matching: find.byIcon(CupertinoIcons.checkmark_circle_fill),
      ),
      findsOneWidget,
    );
    // 輔助技術：「已選」整列是一個節點，label 就是文字，勾選圖示是裝飾不另念。
    final chosenNode = tester.getSemantics(chosen);
    expect(chosenNode.label, '已選：對方的');
    expect(
      find.descendant(
        of: chosen,
        matching: find.byWidgetPredicate(
          (w) => w is ExcludeSemantics && w.excluding,
        ),
      ),
      findsWidgets,
    );
    await tester.tap(ours);
    await tester.pump();
    expect(find.text('已選：你的'), findsOneWidget);
    expect(tester.getSemantics(chosen).label, '已選：你的');
    expect(find.text('已選：對方的'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.text('捨棄未儲存的變更？'), findsOneWidget);
    await tester.tap(find.text('捨棄'));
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
        {'id': 'm-b', 'name': '小美'},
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
          'version': 2,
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

    Future<void> open(WidgetTester tester, ConflictRecord conflict) async {
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      cache = InMemoryCacheStore();
      await cache.appendConflict(conflict);
      repo = _MockExpenseRepo();
      submitted = [];
      when(() => repo.watchLedger('t')).thenAnswer((_) => Stream.value(ledger));
      when(() => repo.submit(any(), any())).thenAnswer((inv) async {
        submitted.add(inv.positionalArguments[1] as LedgerOp);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheStoreProvider.overrideWithValue(cache),
            apiClientProvider.overrideWithValue(ApiClient(cacheStore: cache)),
            expenseRepositoryProvider.overrideWithValue(repo),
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

      expect(inCard('s1', '雙方都改到 · 支出'), findsOneWidget);
      expect(inCard('s1', '一蘭'), findsOneWidget);
      expect(inCard('s1', '金額與分攤（一起選）'), findsOneWidget);
      expect(inCard('s1', '¥2,000\n2 人均分'), findsOneWidget);
      expect(inCard('s1', '¥1,000\n1 人指定金額'), findsOneWidget);
      expect(inCard('s1', '名稱只有你改到，會自動合併。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('conflict-keep-theirs-s1')),
        findsOneWidget,
      );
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

      expect(inCard('r1', '被拒絕、請修正 · 支出'), findsOneWidget);
      expect(inCard('r1', '藥妝店'), findsOneWidget);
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
          ours: const {},
          theirs: const {},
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

      expect(inCard('d1', '刪除與修改衝突 · 支出'), findsOneWidget);
      expect(inCard('d1', '拉麵'), findsOneWidget);
      expect(inCard('d1', '刪除這筆'), findsOneWidget);
      expect(inCard('d1', '¥1,800\n2 人均分'), findsOneWidget);
      expect(inCard('d1', '仍要刪除'), findsOneWidget);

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

      expect(inCard('d2', '被拒絕、請修正 · 分帳成員'), findsOneWidget);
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
  });
}
