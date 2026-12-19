import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settlement.dart';
import 'package:tripline/models/repayment_draft.dart';
import 'package:tripline/models/split_core.dart';

const _currencies = [
  Currency(code: 'JPY', decimals: 0, countries: []),
  Currency(code: 'TWD', decimals: 0, countries: []),
  Currency(code: 'USD', decimals: 2, countries: []),
];

ExpenseLedger _ledger({String? myMemberId = 'm-b'}) => ExpenseLedger.fromJson({
  'tripId': 't',
  'settings': {
    'tripId': 't',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY', 'USD'],
    'version': 1,
  },
  'members': [
    {'id': 'm-a', 'name': '阿明'},
    {'id': 'm-b', 'name': '小美'},
  ],
  'myMemberId': myMemberId,
  'canWrite': true,
});

void main() {
  group('新還款的預設值', () {
    test('從「⋯」打開：我付錢給另一位，幣別是第一個旅行幣別，日期是今天', () {
      final draft = newRepaymentDraft(
        _ledger(),
        id: 'r-1',
        today: '2027-03-14',
      );

      expect(draft.fromId, 'm-b');
      expect(draft.toId, 'm-a');
      expect(draft.currency, 'JPY');
      expect(draft.amount, '');
      expect(draft.date, '2027-03-14');
    });

    test('從建議轉帳打開：付錢與收錢的人、幣別與金額全部帶入', () {
      final draft = newRepaymentDraft(
        _ledger(),
        id: 'r-1',
        today: '2027-03-14',
        currencies: _currencies,
        suggestion: const CurrencyTransfer(
          currency: 'USD',
          fromId: 'm-a',
          toId: 'm-b',
          amount: 1250,
        ),
      );

      expect(draft.fromId, 'm-a');
      expect(draft.toId, 'm-b');
      expect(draft.currency, 'USD');
      expect(draft.amount, '12.50');
    });
  });

  group('evaluateRepayment', () {
    RepaymentDraft draft({
      String from = 'm-b',
      String to = 'm-a',
      String amount = '1,200',
      String currency = 'JPY',
      String date = '2027-03-14',
    }) => RepaymentDraft(
      id: 'r-1',
      fromId: from,
      toId: to,
      amount: amount,
      currency: currency,
      date: date,
    );

    test('合格的還款：金額換成最小單位，送出內容含日期與備註', () {
      final result = evaluateRepayment(draft(), _ledger(), _currencies);

      expect(result.error, isNull);
      expect(result.repayment!.amount, 1200);
      expect(
        repaymentBody(draft().copyWith(note: ' 拉麵錢 '), result.repayment!),
        {
          'currency': 'JPY',
          'amount': 1200,
          'fromId': 'm-b',
          'toId': 'm-a',
          'date': '2027-03-14',
          'note': '拉麵錢',
        },
      );
    });

    test('同一人、金額格式、日期與幣別各自回報錯誤', () {
      String? error(RepaymentDraft d) =>
          evaluateRepayment(d, _ledger(), _currencies).error;

      expect(error(draft(to: 'm-b')), 'SAME_MEMBER');
      expect(error(draft(amount: '')), 'AMOUNT_FORMAT');
      expect(error(draft(amount: '12.5')), 'AMOUNT_FORMAT');
      expect(error(draft(date: '')), 'DATE_MISSING');
      expect(error(draft(currency: 'EUR')), 'AMOUNT_FORMAT');
      expect(
        evaluateRepayment(draft(currency: 'EUR'), _ledger(), const [
          ..._currencies,
          Currency(code: 'EUR', decimals: 2, countries: []),
        ]).error,
        'CURRENCY_NOT_ALLOWED',
      );
    });
  });

  test('被拒絕的還款送出內容可以還原成草稿', () {
    final draft = repaymentDraftFromBody('r-9', const {
      'currency': 'USD',
      'amount': 1250,
      'fromId': 'm-a',
      'toId': 'm-b',
      'date': '2027-03-13',
      'note': null,
    }, _currencies);

    expect(draft.id, 'r-9');
    expect(draft.amount, '12.50');
    expect(draft.currency, 'USD');
    expect(draft.fromId, 'm-a');
    expect(draft.date, '2027-03-13');
    expect(draft.note, '');
  });
}
