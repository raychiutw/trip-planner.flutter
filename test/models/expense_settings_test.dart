import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_settings.dart';

ExpenseSettings _saved({
  String home = 'TWD',
  List<String> travel = const ['JPY', 'EUR'],
  String? settlement,
  Map<String, String> rates = const {},
  int version = 3,
}) => ExpenseSettings(
  tripId: 't1',
  homeCurrency: home,
  travelCurrencies: travel,
  settlementCurrency: settlement,
  rates: rates,
  version: version,
);

void main() {
  group('CurrencyOption.fromJson', () {
    test('讀 GET /api/currencies 的項目，decimals 收 int 或 double', () {
      final c = CurrencyOption.fromJson({
        'code': 'USD',
        'name': '美元',
        'decimals': 2.0,
        'countries': ['US', 'GU'],
      });
      expect(c.code, 'USD');
      expect(c.name, '美元');
      expect(c.decimals, 2);
      expect(c.countries, ['US', 'GU']);
      expect(c.label, '美元 USD');
    });

    test('缺 countries 視為空清單', () {
      final c = CurrencyOption.fromJson({
        'code': 'TWD',
        'name': '新台幣',
        'decimals': 0,
      });
      expect(c.countries, isEmpty);
    });
  });

  group('ExpenseSettings.fromJson', () {
    test('讀完整設定', () {
      final s = ExpenseSettings.fromJson({
        'tripId': 't1',
        'homeCurrency': 'TWD',
        'travelCurrencies': ['JPY'],
        'settlementCurrency': 'TWD',
        'rates': {'JPY': '0.21'},
        'version': 2.0,
        'updatedAt': '2026-12-20T00:00:00.000Z',
      });
      expect(s.homeCurrency, 'TWD');
      expect(s.travelCurrencies, ['JPY']);
      expect(s.settlementCurrency, 'TWD');
      expect(s.rates, {'JPY': '0.21'});
      expect(s.version, 2);
      expect(s.confirmed, isTrue);
    });

    test('沒設定過（version 0）視為未確認；缺漏欄位用預設值', () {
      final s = ExpenseSettings.fromJson({'tripId': 't1'});
      expect(s.homeCurrency, 'TWD');
      expect(s.travelCurrencies, isEmpty);
      expect(s.settlementCurrency, isNull);
      expect(s.rates, isEmpty);
      expect(s.version, 0);
      expect(s.confirmed, isFalse);
    });
  });

  group('CurrencyDraft', () {
    test('改本國幣別時，從旅行幣別拿掉同一個幣別', () {
      const draft = CurrencyDraft(
        homeCurrency: 'TWD',
        travelCurrencies: ['JPY', 'USD'],
      );
      expect(
        draft.withHome('USD'),
        const CurrencyDraft(homeCurrency: 'USD', travelCurrencies: ['JPY']),
      );
    });
  });

  group('initialSettingsPatch', () {
    test('新行程第一次寫入：expectedVersion 0，旅行幣別一定送', () {
      expect(
        initialSettingsPatch(
          const CurrencyDraft(homeCurrency: 'TWD', travelCurrencies: []),
        ),
        {'expectedVersion': 0, 'travelCurrencies': <String>[]},
      );
    });

    test('本國幣別不是預設的 TWD 才送', () {
      expect(
        initialSettingsPatch(
          const CurrencyDraft(homeCurrency: 'JPY', travelCurrencies: ['KRW']),
        ),
        {
          'expectedVersion': 0,
          'homeCurrency': 'JPY',
          'travelCurrencies': ['KRW'],
        },
      );
    });
  });

  group('buildSettingsPatch', () {
    test('只送改到的欄位，帶目前 version', () {
      final result = buildSettingsPatch(
        _saved(),
        const CurrencyDraft(
          homeCurrency: 'TWD',
          travelCurrencies: ['EUR', 'JPY'],
        ),
      );
      expect(result, isA<SettingsPatchReady>());
      expect((result as SettingsPatchReady).body, {
        'expectedVersion': 3,
        'travelCurrencies': ['EUR', 'JPY'],
      });
    });

    test('改本國幣別只送 homeCurrency', () {
      final result = buildSettingsPatch(
        _saved(),
        const CurrencyDraft(
          homeCurrency: 'USD',
          travelCurrencies: ['JPY', 'EUR'],
        ),
      );
      expect((result as SettingsPatchReady).body, {
        'expectedVersion': 3,
        'homeCurrency': 'USD',
      });
    });

    test('移除有匯率的幣別時，一併拿掉那筆匯率', () {
      final result = buildSettingsPatch(
        _saved(settlement: 'TWD', rates: {'JPY': '0.21', 'EUR': '34.5'}),
        const CurrencyDraft(homeCurrency: 'TWD', travelCurrencies: ['JPY']),
      );
      expect((result as SettingsPatchReady).body, {
        'expectedVersion': 3,
        'travelCurrencies': ['JPY'],
        'rates': {'JPY': '0.21'},
      });
    });

    test('要移除結算幣別時不送出，回報是哪個幣別', () {
      final result = buildSettingsPatch(
        _saved(settlement: 'EUR'),
        const CurrencyDraft(homeCurrency: 'TWD', travelCurrencies: ['JPY']),
      );
      expect(result, isA<SettingsPatchBlocked>());
      expect((result as SettingsPatchBlocked).settlementCurrency, 'EUR');
    });

    test('未確認的設定（version 0）一定送旅行幣別，才會建立設定', () {
      final result = buildSettingsPatch(
        _saved(travel: const [], version: 0),
        const CurrencyDraft(homeCurrency: 'TWD', travelCurrencies: []),
      );
      expect((result as SettingsPatchReady).body, {
        'expectedVersion': 0,
        'travelCurrencies': <String>[],
      });
    });
  });
}
