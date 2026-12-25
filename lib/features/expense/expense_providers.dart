/// 分帳畫面共用的資料來源：目前帳本、幣別清單，以及送出一個帳本操作。
library;

import 'package:dio/dio.dart' show DioException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart' show isOfflineError;
import '../../api/api_error.dart';
import '../../api/cache/expense_offline_ops.dart' show ledgerCacheKey;
import '../../api/providers.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/split_core.dart';
import '../offline/offline_sync.dart' show syncConflictRecordsProvider;
import '../trips/trip_currencies.dart';

/// 目前帳本（本機帳本＋尚未送出的操作，連線時再換成伺服器版本）。
final expenseLedgerProvider = StreamProvider.family<ExpenseLedger, String>(
  (ref, tripId) => ref.watch(expenseRepositoryProvider).watchLedger(tripId),
);

/// 這趟帳本裡還沒送出的支出、還款與成員 id。
final ledgerPendingIdsProvider = StreamProvider.family<Set<String>, String>((
  ref,
  tripId,
) async* {
  final store = ref.watch(cacheStoreProvider);
  final key = ledgerCacheKey(tripId);
  Future<Set<String>> read() async => {
    for (final m in await store.readQueue())
      if (m.cacheKey == key && m.args['id'] is String) m.args['id'] as String,
  };
  yield await read();
  await for (final _ in store.changes) {
    yield await read();
  }
});

/// 這趟帳本裡有待處理同步衝突的支出、還款與成員 id。
final ledgerConflictIdsProvider = Provider.family<Set<String>, String>((
  ref,
  tripId,
) {
  final key = ledgerCacheKey(tripId);
  return {
    for (final c in ref.watch(syncConflictRecordsProvider).value ?? const [])
      if (c.cacheKey == key && c.args['id'] is String) c.args['id'] as String,
  };
});

/// 幣別清單；載入中或讀不到時用空清單，畫面先顯示幣別代碼，
/// 狀態由 `ExpenseCurrencyOptionsStatus` 呈現。
final expenseCurrencyOptionsProvider = Provider<List<CurrencyOption>>(
  (ref) => ref
      .watch(currencyOptionsProvider)
      .when(
        data: (options) => options,
        loading: () => const [],
        error: (_, _) => const [],
      ),
);

/// 格式化金額用的幣別清單；讀不到時用空清單，金額退回代碼加數字。
final expenseCurrenciesProvider = Provider<List<Currency>>(
  (ref) => [for (final c in ref.watch(expenseCurrencyOptionsProvider)) c.core],
);

/// 已讀到的帳本；載入中（還沒有舊值）或讀取失敗時是 null，寫入入口據此不顯示。
ExpenseLedger? loadedLedger(AsyncValue<ExpenseLedger> state) =>
    state.hasError ? null : state.value;

/// 送出一個帳本操作後重新讀取帳本；離線時操作排進佇列並已套到本機帳本。
Future<void> submitLedgerOp(WidgetRef ref, String tripId, LedgerOp op) async {
  await ref.read(expenseRepositoryProvider).submit(tripId, op);
  ref.invalidate(expenseLedgerProvider(tripId));
}

enum LedgerLoadFailure { needsOnline, denied, other }

LedgerLoadFailure ledgerLoadFailure(Object error) {
  if (error is DioException && isOfflineError(error)) {
    return LedgerLoadFailure.needsOnline;
  }
  if (error is ApiError && (error.status == 403 || error.status == 404)) {
    return LedgerLoadFailure.denied;
  }
  return LedgerLoadFailure.other;
}

/// 刪不掉被引用的成員時，告訴使用者可以改成不分到新支出。
const kMemberInUseAlternative = '不想再分到新支出，可以改用「取消新支出預設包含」。';

/// 寫入失敗是否值得原樣重送：伺服器明確拒絕（4xx，429 除外）的不重試。
bool ledgerWriteRetryable(Object error) =>
    error is! ApiError || error.status >= 500 || error.status == 429;

/// 寫入失敗的明確原因；沒有可說的原因時是 null。
String? ledgerWriteErrorReason(Object error) {
  if (error is! ApiError) return null;
  return switch (error.code) {
    permissionDenied => '你沒有記帳的權限。',
    'STALE_ENTRY' => '這筆已被其他人修改，請重新整理後再試。',
    'EXPENSE_MEMBER_IN_USE' => '這位成員已出現在支出或還款裡，不能刪除。$kMemberInUseAlternative',
    'EXPENSE_MEMBER_USER_TAKEN' => '這個帳號已經對應到其他分帳成員。',
    'DATA_NOT_FOUND' => '這筆已經不存在。',
    _ => null,
  };
}

/// 寫入失敗時給使用者看的說明。
String ledgerWriteErrorMessage(Object error) =>
    ledgerWriteErrorReason(error) ?? '目前無法儲存，請稍後再試。';
