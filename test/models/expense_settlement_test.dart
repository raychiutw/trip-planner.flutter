import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';
import 'package:tripline/models/expense_settlement.dart';
import 'package:tripline/models/split_core.dart';

const _currencies = [
  Currency(code: 'JPY', decimals: 0, countries: []),
  Currency(code: 'TWD', decimals: 0, countries: []),
];

Map<String, dynamic> _expense(
  String id,
  String currency,
  int amount,
  String payerId,
  List<String> splits,
) => {
  'id': id,
  'currency': currency,
  'amount': amount,
  'payerId': payerId,
  'splitMethod': 'equal',
  'splits': [
    for (final m in splits) {'memberId': m},
  ],
  'version': 1,
};

ExpenseLedger _ledger({
  List<Map<String, dynamic>> expenses = const [],
  List<Map<String, dynamic>> repayments = const [],
  String? settlementCurrency,
  Map<String, String> rates = const {},
  String? myMemberId = 'm-a',
}) => ExpenseLedger.fromJson({
  'tripId': 't',
  'settings': {
    'tripId': 't',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY'],
    'settlementCurrency': settlementCurrency,
    'rates': rates,
    'version': 1,
  },
  'members': [
    {'id': 'm-a', 'name': '阿明'},
    {'id': 'm-b', 'name': '小美'},
    {'id': 'm-c', 'name': '大雄'},
  ],
  'expenses': expenses,
  'repayments': repayments,
  'myMemberId': myMemberId,
  'canWrite': true,
});

final _dinner = _expense('e-1', 'JPY', 3000, 'm-a', ['m-a', 'm-b', 'm-c']);
final _taxi = _expense('e-2', 'TWD', 600, 'm-b', ['m-a', 'm-b']);
const _bPaysA = {
  'id': 'r-1',
  'currency': 'JPY',
  'amount': 1000,
  'fromId': 'm-b',
  'toId': 'm-a',
  'date': '2027-03-13',
  'version': 1,
};

void main() {
  group('ledgerSettlement', () {
    test('各幣別分開算，還款沖抵同幣別的債', () {
      final s = ledgerSettlement(
        _ledger(expenses: [_dinner, _taxi], repayments: [_bPaysA]),
        _currencies,
      );

      expect(s.byCurrency.map((c) => c.currency), ['JPY', 'TWD']);
      final jpy = s.byCurrency.first;
      expect(
        {for (final b in jpy.balances) b.memberId: b.net},
        {'m-a': 1000, 'm-b': 0, 'm-c': -1000},
      );
      expect(jpy.transfers.single.fromId, 'm-c');
      expect(jpy.transfers.single.toId, 'm-a');
      expect(jpy.transfers.single.amount, 1000);
      expect(s.combined, isNull);
    });

    test('有結算幣別且匯率齊全時合併成一份', () {
      final s = ledgerSettlement(
        _ledger(
          expenses: [_dinner, _taxi],
          repayments: [_bPaysA],
          settlementCurrency: 'TWD',
          rates: {'JPY': '0.2'},
        ),
        _currencies,
      );

      final combined = s.combined!;
      expect(combined.currency, 'TWD');
      expect(
        {for (final b in combined.balances) b.memberId: b.net},
        {'m-a': -100, 'm-b': 300, 'm-c': -200},
      );
      expect(
        [
          for (final t in combined.transfers)
            '${t.fromId}>${t.toId}:${t.amount}',
        ],
        ['m-c>m-b:200', 'm-a>m-b:100'],
      );
    });

    test('缺匯率時不合併並列出缺哪些幣別', () {
      final s = ledgerSettlement(
        _ledger(expenses: [_dinner, _taxi], settlementCurrency: 'TWD'),
        _currencies,
      );

      expect(s.combined, isNull);
      expect(s.missingRates, ['JPY']);
    });

    test('被刪掉的成員仍出現在舊支出裡時照算，不丟錯', () {
      final s = ledgerSettlement(
        _ledger(
          expenses: [
            _expense('e-3', 'JPY', 1000, 'm-gone', ['m-a', 'm-gone']),
          ],
        ),
        _currencies,
      );

      expect(s.byCurrency.single.transfers.single.toId, 'm-gone');
    });

    test('幣別清單還沒讀到時仍分開算，但不合併', () {
      final s = ledgerSettlement(
        _ledger(
          expenses: [_dinner],
          settlementCurrency: 'TWD',
          rates: {'JPY': '0.2'},
        ),
        const <Currency>[],
      );

      expect(s.byCurrency.single.currency, 'JPY');
      expect(s.combined, isNull);
      expect(s.missingRates, isEmpty);
    });
  });

  group('我的收支', () {
    test('我在各幣別的淨額，以及合併後的約略值', () {
      final ledger = _ledger(
        expenses: [_dinner, _taxi],
        settlementCurrency: 'TWD',
        rates: {'JPY': '0.2'},
      );
      final position = myPosition(ledgerSettlement(ledger, _currencies), 'm-a');

      expect(
        [for (final p in position.byCurrency) '${p.currency}:${p.amount}'],
        ['JPY:2000', 'TWD:-300'],
      );
      expect(position.combined!.currency, 'TWD');
      expect(position.combined!.amount, 100);
    });

    test('跟我有關的轉帳只列我付或我收的，沒指定人時列全部', () {
      final s = ledgerSettlement(
        _ledger(expenses: [_dinner, _taxi]),
        _currencies,
      );

      expect(
        [
          for (final t in transfersFor(s, 'm-c'))
            '${t.currency}:${t.fromId}>${t.toId}:${t.amount}',
        ],
        ['JPY:m-c>m-a:1000'],
      );
      expect(transfersFor(s, null), hasLength(3));
    });

    test('這趟總花費依旅行幣別、本國幣別的順序加總', () {
      final totals = totalSpend(
        _ledger(
          expenses: [
            _taxi,
            _dinner,
            _expense('e-4', 'JPY', 500, 'm-c', ['m-c']),
          ],
        ),
      );

      expect(
        [for (final t in totals) '${t.currency}:${t.amount}'],
        ['JPY:3500', 'TWD:600'],
      );
    });
  });

  group('我付了與我的份', () {
    test('依幣別加總我付的金額與我分到的份，沒有份也沒付的幣別不列', () {
      final mine = mySpending(
        _ledger(
          expenses: [
            _taxi,
            _dinner,
            _expense('e-4', 'JPY', 500, 'm-c', ['m-c']),
            _expense('e-5', 'TWD', 90, 'm-b', ['m-b', 'm-c']),
          ],
        ),
        'm-a',
      );

      expect(
        [for (final m in mine) '${m.currency}:${m.paid}/${m.share}'],
        ['JPY:3000/1000', 'TWD:0/300'],
      );
    });

    test('不可整除時用分帳核心的分攤，不是平均數', () {
      final mine = mySpending(
        _ledger(
          expenses: [
            _expense('e-9', 'JPY', 100, 'm-b', ['m-a', 'm-b', 'm-c']),
          ],
        ),
        'm-a',
      );
      final shares = [
        for (final id in ['m-a', 'm-b', 'm-c'])
          mySpending(
            _ledger(
              expenses: [
                _expense('e-9', 'JPY', 100, 'm-b', ['m-a', 'm-b', 'm-c']),
              ],
            ),
            id,
          ).single.share,
      ];

      expect(shares.fold(0, (a, b) => a + b), 100);
      expect(mine.single.share, anyOf(33, 34));
    });
  });

  group('匯率', () {
    test('大於 0、整數最多 12 位、小數最多 8 位', () {
      expect(rateValid('0.2'), isTrue);
      expect(rateValid(' 21.12345678 '), isTrue);
      expect(rateValid('0'), isFalse);
      expect(rateValid('0.123456789'), isFalse);
      expect(rateValid('-1'), isFalse);
      expect(rateValid('abc'), isFalse);
      expect(rateValid(''), isFalse);
    });

    test('存匯率的 PATCH：帶版本與結算幣別，只留這趟的幣別、去掉結算幣別本身與空白', () {
      const settings = ExpenseSettings(
        tripId: 't',
        homeCurrency: 'TWD',
        travelCurrencies: ['JPY', 'USD'],
        settlementCurrency: null,
        rates: {'KRW': '0.02'},
        version: 3,
      );

      expect(
        settlementRatesPatch(settings, 'TWD', const {
          'JPY': ' 0.21 ',
          'USD': '',
          'TWD': '1',
          'KRW': '0.02',
        }),
        {
          'expectedVersion': 3,
          'settlementCurrency': 'TWD',
          'rates': {'JPY': '0.21'},
        },
      );
    });
  });

  group('已記帳（對齊 Web tripSpentText）', () {
    test('沒有支出時是本國幣別 0', () {
      expect(tripSpentText(_ledger(), _currencies), 'NT\$0');
    });

    test('單一幣別顯示合計', () {
      expect(
        tripSpentText(
          _ledger(
            expenses: [
              _dinner,
              _expense('e-3', 'JPY', 1500, 'm-b', ['m-a']),
            ],
          ),
          _currencies,
        ),
        '¥4,500',
      );
    });

    test('多幣別只顯示第一個幣別（旅行幣別優先）加「等」', () {
      expect(
        tripSpentText(_ledger(expenses: [_taxi, _dinner]), _currencies),
        '¥3,000 等',
      );
    });
  });
}
