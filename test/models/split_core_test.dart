import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/split_core.dart';

const _fixturePath = 'test/fixtures/split-core-cases.json';
const _sourcePath = 'test/fixtures/split-core-cases.source.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final currencies = (fixture['currencies'] as List<dynamic>)
      .map((c) => Currency.fromJson(c as Map<String, dynamic>))
      .toList();
  Currency currency(String code) =>
      currencies.firstWhere((c) => c.code == code);
  List<Map<String, dynamic>> cases(String group) =>
      (fixture[group] as List<dynamic>).cast<Map<String, dynamic>>();

  group('共用測試資料', () {
    test('複本的 sha256 與來源清單一致', () {
      final source =
          jsonDecode(File(_sourcePath).readAsStringSync())
              as Map<String, dynamic>;
      expect(source['repo'], 'raychiutw/trip-planner-api');
      expect(source['commit'], matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(source['path'], 'tests/fixtures/split-core-cases.json');
      expect(
        sha256.convert(File(_fixturePath).readAsBytesSync()).toString(),
        source['sha256'],
      );
    });
  });

  group('toMinorUnits', () {
    for (final c in cases('toMinorUnits')) {
      test('${c['name']}（${c['currency']}）', () {
        expect(
          toMinorUnits(c['input'] as String, currency(c['currency'] as String)),
          c['expected'],
        );
      });
    }
  });

  group('formatMinorUnits', () {
    for (final c in cases('formatMinorUnits')) {
      test(c['name'] as String, () {
        expect(
          formatMinorUnits(
            (c['amount'] as num).toInt(),
            currency(c['currency'] as String),
          ),
          c['expected'],
        );
      });
    }
  });

  group('apportion', () {
    for (final c in cases('apportion')) {
      test(c['name'] as String, () {
        final shares = apportion(
          Expense.fromJson(c['expense'] as Map<String, dynamic>),
        );
        expect(shares.map((s) => s.toJson()).toList(), c['expected']);
      });
    }
  });

  group('validateExpense', () {
    for (final c in cases('validateExpense')) {
      test(c['name'] as String, () {
        final error = validateExpense(
          Expense.fromJson(c['expense'] as Map<String, dynamic>),
          ValidationContext.fromJson(c['context'] as Map<String, dynamic>),
        );
        expect(error?.code, c['expected']);
      });
    }
  });

  group('validateRepayment', () {
    for (final c in cases('validateRepayment')) {
      test(c['name'] as String, () {
        final error = validateRepayment(
          Repayment.fromJson(c['repayment'] as Map<String, dynamic>),
          ValidationContext.fromJson(c['context'] as Map<String, dynamic>),
        );
        expect(error?.code, c['expected']);
      });
    }
  });

  group('suggestTravelCurrencies', () {
    for (final c in cases('suggestTravelCurrencies')) {
      test(c['name'] as String, () {
        expect(
          suggestTravelCurrencies(
            (c['countries'] as List<dynamic>).cast<String>(),
            currencies,
            c['homeCurrency'] as String?,
          ),
          c['expected'],
        );
      });
    }
  });

  group('settle', () {
    for (final c in cases('settle')) {
      test(c['name'] as String, () {
        final input = c['input'] as Map<String, dynamic>;
        final settlement = settle(
          memberIds: (input['memberIds'] as List<dynamic>).cast<String>(),
          expenses: (input['expenses'] as List<dynamic>)
              .map((e) => Expense.fromJson(e as Map<String, dynamic>))
              .toList(),
          repayments: (input['repayments'] as List<dynamic>)
              .map((r) => Repayment.fromJson(r as Map<String, dynamic>))
              .toList(),
          currencies: currencies,
          settings: SettleSettings.fromJson(
            input['settings'] as Map<String, dynamic>,
          ),
        );
        expect(settlement.toJson(), c['expected']);
      });
    }
  });
}
