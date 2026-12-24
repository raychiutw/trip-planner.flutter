/// 行程表單幣別段共用的資料來源、建議與訊息。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_error.dart';
import '../../api/expense_repository.dart';
import '../../api/providers.dart';
import '../../models/expense_settings.dart';
import '../../models/split_core.dart';

final currencyOptionsProvider = FutureProvider<List<CurrencyOption>>(
  (ref) => ref.watch(expenseRepositoryProvider).fetchCurrencies(),
);

const kCurrencyOfflineNotice = '幣別設定需要連線，恢復連線後才能修改。';

/// 依行程國家建議的旅行幣別（分帳核心），排除本國幣別。
List<String> suggestCurrencies(
  List<String> countries,
  List<CurrencyOption> currencies,
  String homeCurrency,
) => suggestTravelCurrencies(countries, [
  for (final c in currencies) c.core,
], homeCurrency);

String currencyLabel(String code, List<CurrencyOption> currencies) {
  for (final c in currencies) {
    if (c.code == code) return c.label;
  }
  return code;
}

/// 表單列上的旅行幣別摘要，預設幣別排第一；沒有旅行幣別時用本國幣別記帳。
String travelCurrenciesLabel(CurrencyDraft draft) =>
    draft.travelCurrencies.isEmpty
    ? draft.homeCurrency
    : draft.travelCurrencies.join('、');

String settlementBlockedMessage(String label) =>
    '$label 是合併結算用的結算幣別，請先到「分帳 › 幣別與匯率」改結算幣別再移除。';

/// 分帳設定寫入失敗時，依錯誤碼說明原因。
String settingsSaveErrorMessage(Object error, String Function(String) label) {
  if (error is ApiError && error.code == 'EXPENSE_CURRENCY_IN_USE') {
    final codes = currenciesInUse(error);
    return '${codes.isEmpty ? '這個幣別' : codes.map(label).join('、')} 已有支出或還款使用，不能移除。';
  }
  if (error is ApiError && error.code == 'STALE_ENTRY') {
    return '幣別設定已被其他人更新，已改成顯示最新的設定，請再改一次。';
  }
  return '幣別設定沒有存到，已回復成原本的設定。請稍後再試。';
}

/// 幣別清單載入中與失敗時的呈現；載入後交給 [builder]。
class CurrencyOptionsBuilder extends ConsumerWidget {
  const CurrencyOptionsBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, List<CurrencyOption> currencies)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ref
        .watch(currencyOptionsProvider)
        .when(
          data: (currencies) => builder(context, currencies),
          loading: () => Text(
            '正在載入幣別…',
            key: const ValueKey('trip-currency-loading'),
            style: muted,
          ),
          error: (_, _) => Row(
            key: const ValueKey('trip-currency-load-error'),
            children: [
              Expanded(child: Text('幣別清單載入失敗。', style: muted)),
              TextButton(
                onPressed: () => ref.invalidate(currencyOptionsProvider),
                child: const Text('重試'),
              ),
            ],
          ),
        );
  }
}
