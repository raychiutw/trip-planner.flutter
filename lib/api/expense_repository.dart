/// 分帳 repository：幣別清單（`/api/currencies`）、分帳設定（`/api/trips/:id/expense-settings`）
/// 與帳本（讀目前帳本、送出一個帳本操作）。
library;

import '../models/expense_ledger.dart';
import '../models/expense_settings.dart';
import 'api_client.dart';
import 'api_error.dart';
import 'cache/expense_offline_ops.dart';

/// 分帳 API 的存取入口；帳本寫入走 [ApiClient.sendMutation]，離線時排進佇列。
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

  /// GET /trips/:id/ledger（SWR：先本機帳本＋尚未送出的操作，再伺服器版本）。
  Stream<ExpenseLedger> watchLedger(String tripId) => _client
      .getStream('/trips/${Uri.encodeComponent(tripId)}/ledger')
      .map((body) => ExpenseLedger.fromJson(body as Map<String, dynamic>));

  /// PUT|PATCH|DELETE /trips/:id/{expenses|expense-members|repayments}/:itemId
  /// （PATCH／DELETE 帶 expectedVersion，DELETE 放 query）。
  /// 送出一個帳本操作；離線時排進佇列並立即套到本機帳本。
  Future<void> submit(String tripId, LedgerOp op) async {
    final path =
        '/trips/${Uri.encodeComponent(tripId)}/${op.collection.path}/'
        '${Uri.encodeComponent(op.id)}';
    await _client.sendMutation(
      switch (op.action) {
        LedgerAction.put => 'PUT',
        LedgerAction.patch => 'PATCH',
        LedgerAction.delete => 'DELETE',
      },
      path,
      body: switch (op.action) {
        LedgerAction.put => op.body,
        LedgerAction.patch => {
          ...op.body,
          'expectedVersion': op.expectedVersion,
        },
        LedgerAction.delete => null,
      },
      query: op.action == LedgerAction.delete
          ? {'expectedVersion': op.expectedVersion}
          : null,
      optimistic: ExpenseOfflineOps.forOp(tripId, op),
    );
  }
}

/// 409 EXPENSE_CURRENCY_IN_USE 的 `error.currencies`；其他錯誤回空清單。
List<String> currenciesInUse(ApiError error) {
  final inner = error.payload?['error'];
  final list = inner is Map ? inner['currencies'] : null;
  return list is List ? list.whereType<String>().toList() : const [];
}
