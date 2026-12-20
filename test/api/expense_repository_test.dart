import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:tripline/api/api_client.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/expense_repository.dart';

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late ExpenseRepository repo;

  setUp(() {
    dio = Dio();
    adapter = DioAdapter(dio: dio);
    repo = ExpenseRepository(client: ApiClient(dio: dio));
  });

  test('fetchCurrencies：GET /currencies → {items}', () async {
    adapter.onGet(
      '/currencies',
      (server) => server.reply(200, {
        'items': [
          {
            'code': 'JPY',
            'name': '日圓',
            'decimals': 0,
            'countries': ['JP'],
          },
        ],
      }),
    );
    final items = await repo.fetchCurrencies();
    expect(items.single.code, 'JPY');
    expect(items.single.name, '日圓');
  });

  test('fetchSettings：GET /trips/:id/expense-settings，路徑參數編碼', () async {
    adapter.onGet(
      '/trips/a%2Fb/expense-settings',
      (server) => server.reply(200, {
        'tripId': 'a/b',
        'homeCurrency': 'TWD',
        'travelCurrencies': ['JPY'],
        'settlementCurrency': null,
        'rates': {},
        'version': 1,
        'updatedAt': null,
      }),
    );
    final settings = await repo.fetchSettings('a/b');
    expect(settings.travelCurrencies, ['JPY']);
    expect(settings.version, 1);
  });

  test('updateSettings：PATCH 送出內容，回傳更新後的設定', () async {
    adapter.onPatch(
      '/trips/t1/expense-settings',
      (server) => server.reply(200, {
        'tripId': 't1',
        'homeCurrency': 'TWD',
        'travelCurrencies': ['KRW'],
        'settlementCurrency': null,
        'rates': {},
        'version': 4,
        'updatedAt': '2026-12-20T00:00:00.000Z',
      }),
      data: {
        'expectedVersion': 3,
        'travelCurrencies': ['KRW'],
      },
    );
    final settings = await repo.updateSettings('t1', {
      'expectedVersion': 3,
      'travelCurrencies': ['KRW'],
    });
    expect(settings.version, 4);
    expect(settings.travelCurrencies, ['KRW']);
  });

  test('updateSettings：409 使用中的幣別帶出 error.currencies', () async {
    adapter.onPatch(
      '/trips/t1/expense-settings',
      (server) => server.reply(409, {
        'error': {
          'code': 'EXPENSE_CURRENCY_IN_USE',
          'message': 'JPY',
          'currencies': ['JPY'],
        },
      }),
      data: {'expectedVersion': 3, 'travelCurrencies': <String>[]},
    );
    await expectLater(
      repo.updateSettings('t1', {
        'expectedVersion': 3,
        'travelCurrencies': <String>[],
      }),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'EXPENSE_CURRENCY_IN_USE')
            .having(currenciesInUse, 'currencies', ['JPY']),
      ),
    );
  });
}
