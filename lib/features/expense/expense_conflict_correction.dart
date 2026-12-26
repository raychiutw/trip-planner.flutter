/// 打開被拒絕的分帳變更修正：和目前帳本三方比對，決定帶入哪些欄位。
library;

import '../../api/cache/cache_store.dart';
import '../../models/expense_ledger.dart';
import '../../models/field_merge.dart';
import '../../models/split_core.dart';
import 'expense_conflict_fields.dart';
import 'expense_conflict_view.dart';
import 'ledger_form.dart' show LedgerCorrection;

/// 重新打開被拒絕的 [c] 修正：只帶入離線時改過的欄位，其餘用帳本上目前的；旅伴後來也
/// 改過同一欄時，列出旅伴的內容供存檔前確認。
LedgerCorrection reopenLedgerConflict(
  ConflictRecord c,
  LedgerConflictView view,
  ExpenseLedger ledger,
  List<Currency> currencies,
) {
  final body = c.sentFields;
  final current = currentLedgerFields(view, ledger);
  if (current == null) {
    return (id: view.entityId, body: body, clashes: const {}, version: null);
  }
  final (:mine, :clashes) = reapplyFields(
    base: c.base == null ? null : comparableLedgerFields(c.base!),
    ours: comparableLedgerFields(body),
    current: current,
    groups: view.entity.collection.fieldGroups,
  );
  return (
    id: view.entityId,
    body: mine,
    version: c.expectedVersion,
    clashes: {
      for (final group in describeLedgerFields(
        view.entity,
        clashes,
        mine: mine,
        theirs: current,
        ledger: ledger,
        currencies: currencies,
      ))
        for (final f in group.fields)
          f: '${group.name}（目前是「${group.theirs.join('，')}」）',
    },
  );
}
