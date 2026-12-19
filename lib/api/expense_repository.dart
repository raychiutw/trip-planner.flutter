/// 分帳 repository：幣別清單（`/api/currencies`）與分帳設定（`/api/trips/:id/expense-settings`）。
library;

import '../models/expense_settings.dart';
import 'api_client.dart';
import 'api_error.dart';

class ExpenseRepository {
  ExpenseRepository({required ApiClient client}) : _client = client;

  final ApiClient _client;

  /// GET /currencies → {items}（免登入）。
  Future<List<CurrencyOption>> fetchCurrencies() async {
    final body = await _client.get('/currencies');
    final items =
        (body as Map<String, dynamic>)['items'] as List<dynamic>? ?? const [];
    return items
        .map((e) => CurrencyOption.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// GET /trips/:id/expense-settings（只放行成員；沒設定過回 version 0）。
  Future<ExpenseSettings> fetchSettings(String tripId) async {
    final body = await _client.get(
      '/trips/${Uri.encodeComponent(tripId)}/expense-settings',
    );
    return ExpenseSettings.fromJson(body as Map<String, dynamic>);
  }

  /// PATCH /trips/:id/expense-settings（expectedVersion 必填；viewer 403；
  /// 版本不符 409 STALE_ENTRY；移除使用中的幣別 409 EXPENSE_CURRENCY_IN_USE）。
  Future<ExpenseSettings> updateSettings(
    String tripId,
    Map<String, Object?> patch,
  ) async {
    final body = await _client.patch(
      '/trips/${Uri.encodeComponent(tripId)}/expense-settings',
      body: patch,
    );
    return ExpenseSettings.fromJson(body as Map<String, dynamic>);
  }
}

/// 409 EXPENSE_CURRENCY_IN_USE 的 `error.currencies`；其他錯誤回空清單。
List<String> currenciesInUse(ApiError error) {
  final inner = error.payload?['error'];
  final list = inner is Map ? inner['currencies'] : null;
  return list is List ? list.whereType<String>().toList() : const [];
}
