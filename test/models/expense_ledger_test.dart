import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_ledger.dart';

Map<String, dynamic> _ledgerJson({Object? canWrite = true}) => {
  'tripId': 'okinawa',
  'settings': {
    'tripId': 'okinawa',
    'homeCurrency': 'TWD',
    'travelCurrencies': ['JPY'],
    'settlementCurrency': null,
    'rates': <String, dynamic>{},
    'version': 1,
  },
  'members': [
    {
      'id': 'm-ray',
      'name': 'Ray',
      'userId': 'u-1',
      'defaultIncluded': 1,
      'defaultShares': 2.0,
      'sortOrder': 0,
      'version': 0,
    },
    {'id': 'm-mom', 'name': '媽媽', 'userId': null, 'defaultIncluded': false},
  ],
  'expenses': [
    {
      'id': 'e-1',
      'currency': 'JPY',
      'amount': 4800.0,
      'payerId': 'm-ray',
      'splitMethod': 'equal',
      'splits': [
        {'memberId': 'm-ray'},
        {'memberId': 'm-mom'},
      ],
      'title': '一蘭拉麵',
      'date': '2027-03-12',
      'category': 'food',
      'note': null,
      'createdByBot': {'name': 'Claude', 'credentialId': 'c-1'},
      'version': 2,
    },
  ],
  'repayments': [
    {
      'id': 'r-1',
      'currency': 'JPY',
      'amount': 2400.0,
      'fromId': 'm-mom',
      'toId': 'm-ray',
      'date': '2027-03-13',
      'note': '拉麵錢',
      'version': 1,
    },
  ],
  'myMemberId': 'm-ray',
  'canWrite': canWrite,
};

void main() {
  group('ExpenseLedger.fromJson', () {
    test('成員、支出、我的成員 id 與寫入權限', () {
      final ledger = ExpenseLedger.fromJson(_ledgerJson());

      expect(ledger.tripId, 'okinawa');
      expect(ledger.settings.travelCurrencies, ['JPY']);
      expect(ledger.myMemberId, 'm-ray');
      expect(ledger.canWrite, isTrue);

      final ray = ledger.members.first;
      expect(ray.defaultIncluded, isTrue);
      expect(ray.defaultShares, 2);
      final mom = ledger.members.last;
      expect(mom.userId, isNull);
      expect(mom.defaultIncluded, isFalse);
      expect(mom.defaultShares, 1);
      expect(mom.version, 0);

      final expense = ledger.expenses.single;
      expect(expense.amount, 4800);
      expect(expense.splits.map((s) => s.memberId), ['m-ray', 'm-mom']);
      expect(expense.title, '一蘭拉麵');
      expect(expense.category, ExpenseCategory.food);
      expect(expense.note, isNull);
      expect(expense.botName, 'Claude');
      expect(expense.version, 2);
    });

    test('寫入權限 fail-closed：缺欄位、null 或非 true 一律不能寫', () {
      for (final value in [null, false, 'true', 0]) {
        final json = _ledgerJson(canWrite: value);
        if (value == null) json.remove('canWrite');
        expect(
          ExpenseLedger.fromJson(json).canWrite,
          isFalse,
          reason: '$value',
        );
      }
      expect(ExpenseLedger.fromJson(_ledgerJson(canWrite: 1)).canWrite, isTrue);
    });

    test('還款：付錢與收錢的人、金額、日期與備註，可轉成結算用的還款', () {
      final repayment = ExpenseLedger.fromJson(_ledgerJson()).repayments.single;

      expect(repayment.id, 'r-1');
      expect(repayment.amount, 2400);
      expect(repayment.fromId, 'm-mom');
      expect(repayment.toId, 'm-ray');
      expect(repayment.date, '2027-03-13');
      expect(repayment.note, '拉麵錢');
      expect(repayment.version, 1);
      expect(repayment.core.amount, 2400);
      expect(repayment.core.currency, 'JPY');
    });

    test('缺少清單回空清單', () {
      final json = _ledgerJson()
        ..remove('members')
        ..remove('expenses')
        ..remove('repayments');
      final ledger = ExpenseLedger.fromJson(json);
      expect(ledger.members, isEmpty);
      expect(ledger.expenses, isEmpty);
      expect(ledger.repayments, isEmpty);
    });
  });

  group('canWriteLedger', () {
    test('帳本還沒讀到（角色未知）時不給寫', () {
      expect(canWriteLedger(null), isFalse);
      expect(canWriteLedger(ExpenseLedger.fromJson(_ledgerJson())), isTrue);
      expect(
        canWriteLedger(ExpenseLedger.fromJson(_ledgerJson(canWrite: false))),
        isFalse,
      );
    });
  });

  group('newClientId', () {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    test('小寫 UUID v4，每次都不同', () {
      final ids = {for (var i = 0; i < 50; i++) newClientId()};
      expect(ids, hasLength(50));
      for (final id in ids) {
        expect(uuid.hasMatch(id), isTrue, reason: id);
      }
    });

    test('亂數來源可注入，同一來源產生同一個 id', () {
      expect(newClientId(Random(7)), newClientId(Random(7)));
      expect(uuid.hasMatch(newClientId(Random(7))), isTrue);
    });
  });

  group('分攤方式與分類', () {
    test('不認得的分攤方式當成均分，缺漏也是均分', () {
      expect(parseSplitMethod('shares'), SplitMethod.shares);
      expect(parseSplitMethod('weighted'), SplitMethod.equal);
      expect(parseSplitMethod(null), SplitMethod.equal);
    });

    test('沒有分類是未分類，不認得的分類歸為其他', () {
      expect(parseExpenseCategory('ticket'), ExpenseCategory.ticket);
      expect(parseExpenseCategory(null), isNull);
      expect(parseExpenseCategory(''), isNull);
      expect(parseExpenseCategory('spa'), ExpenseCategory.other);
    });

    test('分類名稱與 web 一致', () {
      expect(ExpenseCategory.ticket.label, '門票');
      expect(SplitMethod.exact.summary, '指定金額');
    });
  });
}
