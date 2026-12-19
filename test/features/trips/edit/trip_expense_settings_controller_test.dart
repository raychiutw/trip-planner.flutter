import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/expense_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/expense/expense_providers.dart';
import 'package:tripline/features/trips/edit/trip_expense_settings_controller.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/expense_settings.dart';

class _MockExpenseRepo extends Mock implements ExpenseRepository {}

const _settings = ExpenseSettings(
  tripId: 't',
  homeCurrency: 'TWD',
  travelCurrencies: ['JPY'],
  settlementCurrency: null,
  rates: {},
  version: 3,
);

void main() {
  test('確認或修改幣別成功後重新讀取帳本', () async {
    final repo = _MockExpenseRepo();
    var reads = 0;
    when(() => repo.watchLedger('t')).thenAnswer((_) {
      reads++;
      return Stream.value(
        ExpenseLedger.fromJson(const {'tripId': 't', 'canWrite': true}),
      );
    });
    when(() => repo.fetchSettings('t')).thenAnswer((_) async => _settings);
    when(() => repo.updateSettings('t', any())).thenAnswer(
      (_) async => const ExpenseSettings(
        tripId: 't',
        homeCurrency: 'TWD',
        travelCurrencies: ['JPY', 'KRW'],
        settlementCurrency: null,
        rates: {},
        version: 4,
      ),
    );
    final container = ProviderContainer(
      overrides: [expenseRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    container.listen(expenseLedgerProvider('t'), (_, _) {});
    container.listen(tripExpenseSettingsControllerProvider('t'), (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(reads, 1);

    await container
        .read(tripExpenseSettingsControllerProvider('t').notifier)
        .save(
          const CurrencyDraft(
            homeCurrency: 'TWD',
            travelCurrencies: ['JPY', 'KRW'],
          ),
          const [],
        );
    await Future<void>.delayed(Duration.zero);

    expect(reads, 2);
  });
}
