import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_draft.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/split_core.dart';

const _currencies = [
  Currency(code: 'JPY', decimals: 0, countries: ['JP']),
  Currency(code: 'TWD', decimals: 0, countries: ['TW']),
  Currency(code: 'USD', decimals: 2, countries: ['US']),
];

ExpenseLedger _ledger({
  List<Map<String, dynamic>>? members,
  List<Map<String, dynamic>> expenses = const [],
}) => ExpenseLedger.fromJson({
  'tripId': 't',
  'settings': {
    'tripId': 't',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY', 'USD'],
    'version': 1,
  },
  'members':
      members ??
      [
        {'id': 'a', 'name': '阿明', 'userId': 'u-a', 'version': 0},
        {'id': 'b', 'name': '小美', 'userId': 'u-b', 'version': 0},
        {
          'id': 'c',
          'name': '阿嬤',
          'defaultIncluded': false,
          'defaultShares': 2,
          'version': 1,
        },
      ],
  'expenses': expenses,
  'myMemberId': 'b',
  'canWrite': true,
});

ExpenseDraft _draft(
  ExpenseLedger ledger, {
  String amount = '900',
  String currency = 'JPY',
  String method = 'equal',
  Map<String, String> values = const {},
  Set<String>? included,
}) {
  final base = newExpenseDraft(ledger, id: 'e-1', today: '2027-03-12');
  return base.copyWith(
    amount: amount,
    currency: currency,
    splitMethod: parseSplitMethod(method),
    rows: [
      for (final r in base.rows)
        r.copyWith(
          included: included?.contains(r.memberId) ?? r.included,
          exact: method == 'exact' ? values[r.memberId] ?? '' : null,
          percent: method == 'percent' ? values[r.memberId] ?? '' : null,
          shares: method == 'shares' ? values[r.memberId] : null,
        ),
    ],
  );
}

void main() {
  group('記支出的預設日期', () {
    final now = DateTime(2027, 3, 14, 23, 30);

    test('今天在行程期間內（含頭尾）就是今天', () {
      expect(
        defaultExpenseDate(now, startDate: '2027-03-12', endDate: '2027-03-15'),
        '2027-03-14',
      );
      expect(
        defaultExpenseDate(now, startDate: '2027-03-14', endDate: '2027-03-14'),
        '2027-03-14',
      );
    });

    test('行前或行後是行程第一天', () {
      expect(
        defaultExpenseDate(now, startDate: '2027-04-01', endDate: '2027-04-05'),
        '2027-04-01',
      );
      expect(
        defaultExpenseDate(now, startDate: '2027-03-01', endDate: '2027-03-05'),
        '2027-03-01',
      );
    });

    test('不知道行程日期就是今天', () {
      expect(defaultExpenseDate(now), '2027-03-14');
      expect(defaultExpenseDate(now, startDate: '2027-04-01'), '2027-04-01');
      expect(defaultExpenseDate(now, startDate: 'not-a-date'), '2027-03-14');
    });
  });

  group('新支出的預設值', () {
    test('付款人是我、幣別是第一個旅行幣別、依成員預設包含與份數', () {
      final draft = newExpenseDraft(_ledger(), id: 'e-1', today: '2027-03-12');
      expect(draft.payerId, 'b');
      expect(draft.currency, 'JPY');
      expect(draft.splitMethod, SplitMethod.equal);
      expect(draft.date, '2027-03-12');
      expect(draft.rows.map((r) => (r.memberId, r.included, r.shares)), [
        ('a', true, '1'),
        ('b', true, '1'),
        ('c', false, '2'),
      ]);
    });

    test('已被存著的成員對應走的自動帶入成員不出現', () {
      final ledger = _ledger(
        members: [
          {'id': 'auto', 'name': 'Ray', 'userId': 'u-1', 'version': 0},
          {'id': 'kept', 'name': '雷', 'userId': 'u-1', 'version': 2},
        ],
      );
      expect(visibleMembers(ledger).map((m) => m.id), ['kept']);
    });

    test('可用幣別是旅行幣別加本國幣別，不重複', () {
      expect(allowedCurrencies(_ledger()), ['JPY', 'USD', 'TWD']);
    });
  });

  group('evaluateDraft', () {
    test('均分：每人預覽金額，送出的分攤不帶值', () {
      final result = evaluateDraft(
        _draft(_ledger(), included: {'a', 'b', 'c'}),
        _ledger(),
        _currencies,
      );
      expect(result.error, isNull);
      expect(result.preview, {'a': 300, 'b': 300, 'c': 300});
      expect(result.expense!.splits.map((s) => s.value), [null, null, null]);
    });

    test('金額可以有千分位；美元依兩位小數換成最小單位', () {
      expect(
        evaluateDraft(
          _draft(_ledger(), amount: '1,200'),
          _ledger(),
          _currencies,
        ).expense!.amount,
        1200,
      );
      expect(
        evaluateDraft(
          _draft(_ledger(), amount: '12.5', currency: 'USD'),
          _ledger(),
          _currencies,
        ).expense!.amount,
        1250,
      );
    });

    test('金額格式不對或是 0：AMOUNT_FORMAT', () {
      for (final input in ['', 'abc', '0', '1.5']) {
        expect(
          evaluateDraft(
            _draft(_ledger(), amount: input),
            _ledger(),
            _currencies,
          ).error,
          'AMOUNT_FORMAT',
          reason: input,
        );
      }
    });

    test('沒有日期：DATE_MISSING、不能送出，但分攤預覽照算', () {
      for (final date in ['', '2027/03/12']) {
        final result = evaluateDraft(
          _draft(_ledger()).copyWith(date: date),
          _ledger(),
          _currencies,
        );
        expect(result.error, 'DATE_MISSING', reason: date);
        expect(result.expense, isNull, reason: date);
        expect(
          result.preview.values.whereType<int>(),
          isNotEmpty,
          reason: date,
        );
      }
    });

    test('指定金額加總不符：回報還差多少', () {
      final result = evaluateDraft(
        _draft(
          _ledger(),
          amount: '1000',
          method: 'exact',
          values: {'a': '600', 'b': '300'},
        ),
        _ledger(),
        _currencies,
      );
      expect(result.remaining, 100);
      expect(result.error, 'SPLIT_SUM_MISMATCH');
      expect(result.expense, isNull);
    });

    test('比例：兩位小數換成萬分比', () {
      final result = evaluateDraft(
        _draft(
          _ledger(),
          amount: '1000',
          method: 'percent',
          values: {'a': '33.33', 'b': '66.67'},
        ),
        _ledger(),
        _currencies,
      );
      expect(result.error, isNull);
      expect(result.remaining, 0);
      expect(result.expense!.splits.map((s) => s.value), [3333, 6667]);
    });

    test('份數：依份數分攤', () {
      final result = evaluateDraft(
        _draft(
          _ledger(),
          amount: '900',
          method: 'shares',
          values: {'a': '1', 'b': '2'},
          included: {'a', 'b'},
        ),
        _ledger(),
        _currencies,
      );
      expect(result.preview, {'a': 300, 'b': 600, 'c': null});
    });

    test('分攤值格式不對：SPLIT_VALUE_FORMAT', () {
      final result = evaluateDraft(
        _draft(
          _ledger(),
          method: 'shares',
          values: {'a': '0', 'b': '1'},
          included: {'a', 'b'},
        ),
        _ledger(),
        _currencies,
      );
      expect(result.error, 'SPLIT_VALUE_FORMAT');
    });

    test('沒有人分攤：SPLIT_EMPTY', () {
      final result = evaluateDraft(
        _draft(_ledger(), included: const {}),
        _ledger(),
        _currencies,
      );
      expect(result.error, 'SPLIT_EMPTY');
    });
  });

  group('編輯既有支出', () {
    final expense = LedgerExpense.fromJson({
      'id': 'e-9',
      'currency': 'USD',
      'amount': 1250,
      'payerId': 'a',
      'splitMethod': 'percent',
      'splits': [
        {'memberId': 'a', 'value': 5000},
        {'memberId': 'b', 'value': 1250},
        {'memberId': 'gone', 'value': 3750},
      ],
      'title': '早餐',
      'date': null,
      'category': 'food',
      'version': 3,
    });

    test('草稿帶回金額、比例文字與不在名單上的分攤成員', () {
      final draft = draftFromExpense(expense, _ledger(), _currencies);
      expect(draft.amount, '12.50');
      expect(draft.title, '早餐');
      expect(draft.date, '');
      expect(draft.rows.map((r) => (r.memberId, r.included, r.percent)), [
        ('a', true, '50'),
        ('b', true, '12.5'),
        ('c', false, ''),
        ('gone', true, '37.5'),
      ]);
    });

    test('changedFields 只留改到的欄位', () {
      final before = expenseBody(
        draftFromExpense(expense, _ledger(), _currencies),
        expense.core,
      );
      final after = {...before, 'title': '早午餐'};
      expect(changedFields(before, after), {'title': '早午餐'});
      expect(changedFields(before, {...before}), isEmpty);
    });
  });

  group('呈現', () {
    test('formatMoney：幣別符號、千分位、最小單位', () {
      expect(formatMoney(4800, 'JPY', _currencies), '¥4,800');
      expect(formatMoney(123456, 'USD', _currencies), 'US\$1,234.56');
      expect(formatMoney(1500, 'TWD', _currencies), 'NT\$1,500');
      expect(formatMoney(-100, 'JPY', _currencies), '−¥100');
    });

    test('myPart：我付的是借出，別人付的是我的份', () {
      final ledger = _ledger();
      LedgerExpense expense(String payer, List<String> ids) =>
          LedgerExpense.fromJson({
            'id': 'x',
            'currency': 'JPY',
            'amount': 900,
            'payerId': payer,
            'splitMethod': 'equal',
            'splits': [
              for (final id in ids) {'memberId': id},
            ],
          });
      expect(
        myPart(expense('b', ['a', 'b', 'c']), ledger.myMemberId),
        const MyPart.lent(600),
      );
      expect(
        myPart(expense('a', ['a', 'b', 'c']), ledger.myMemberId),
        const MyPart.share(300),
      );
      expect(myPart(expense('a', ['a', 'c']), ledger.myMemberId), isNull);
      expect(myPart(expense('a', ['a', 'b']), null), isNull);
    });

    test('dateLabel 與分攤摘要', () {
      expect(dateLabel('2027-03-12'), '3/12（五）');
      expect(dateLabel(null), '沒有日期');
      expect(
        splitSummary(
          LedgerExpense.fromJson({
            'id': 'x',
            'currency': 'JPY',
            'amount': 1,
            'payerId': 'a',
            'splitMethod': 'shares',
            'splits': [
              {'memberId': 'a', 'value': 1},
              {'memberId': 'b', 'value': 2},
            ],
          }),
        ),
        '2 人依份數',
      );
    });
  });

  test('correctedExpense：被拒絕的送出內容套在目前那筆上，沒有那筆時當新增', () {
    final fixed = correctedExpense('e-9', const {
      'currency': 'KRW',
      'amount': 38000,
      'payerId': 'm-b',
      'splits': [
        {'memberId': 'm-b'},
      ],
      'title': '藥妝店',
    }, null);

    expect(fixed.id, 'e-9');
    expect(fixed.currency, 'KRW');
    expect(fixed.splitMethod, SplitMethod.equal);
    expect(fixed.splits.single.memberId, 'm-b');
    expect(fixed.version, 0);
  });
}
