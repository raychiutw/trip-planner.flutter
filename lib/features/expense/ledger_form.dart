/// 記支出、記還款與匯率三個視窗共用的部分：送出流程、錯誤文字與輸入欄外觀。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/expense_draft.dart' show changedFields;
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../trip_detail/widgets/keep_my_version_confirm.dart';
import 'expense_providers.dart';

/// 被拒絕後重新修正的一筆：[body] 是離線時改過的欄位；[clashes] 是旅伴後來也改過的
/// 欄位與說明，存檔前要先問；[version] 是離線修改時看到的版本。
typedef LedgerCorrection = ({
  String id,
  Map<String, dynamic> body,
  Map<String, String> clashes,
  int? version,
});

/// 表單正在編輯的那一筆：[fields] 是打開時的內容，[json] 是帳本的原始回應。
typedef LedgerFormOrigin = ({
  int version,
  Map<String, Object?> fields,
  Map<String, dynamic>? json,
});

/// 送出中、失敗與存好後關閉視窗；失敗時輸入留在畫面上。
mixin LedgerFormState<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  bool busy = false;
  bool _saved = false;
  Object? _failure;

  /// 表單內容和打開時是否不同。
  bool get changed;

  bool get hasChanges => !_saved && changed;

  String? get formError =>
      _failure == null ? null : '沒有存到，輸入的內容還在。${errorReason(_failure!)}';

  String errorReason(Object error) => ledgerWriteErrorReason(error) ?? '請稍後再試。';

  VoidCallback? retry(VoidCallback submit) =>
      _failure != null && ledgerWriteRetryable(_failure!) ? submit : null;

  /// 送出表單上的 [body]，會蓋掉旅伴後來改的內容時先問。[existing] 是正在編輯的那一筆，
  /// 只送和它不同的欄位；null 表示新增。[existing] 還是離線修改時看到的版本時，修正中改回
  /// 原值的欄位也要送出，由伺服器比對；否則旅伴已經改過時，會沒問就當成處理好了。
  Future<void> submitEntry(
    LedgerCollection collection, {
    required String tripId,
    required String id,
    required Map<String, Object?> body,
    required LedgerFormOrigin? existing,
    required LedgerCorrection? correction,
    required Future<void> Function()? onSubmitted,
  }) async {
    final changes = existing == null
        ? body
        : changedFields(existing.fields, body);
    if (!await _confirmClashes(correction, changes)) return;
    final reverted =
        existing == null ||
            correction == null ||
            existing.version > (correction.version ?? 0)
        ? const <String, Object?>{}
        : {
            for (final f in changedFields(correction.body, body).keys)
              if (correction.body.containsKey(f) && !changes.containsKey(f))
                f: body[f],
          };
    final sent = {...changes, ...reverted};
    await save(() async {
      if (existing == null || sent.isNotEmpty) {
        await submitLedgerOp(
          ref,
          tripId,
          existing == null
              ? LedgerOp.put(collection, id, sent)
              : LedgerOp.patch(
                  collection,
                  id,
                  existing.version,
                  sent,
                  seen: existing.json,
                  recheck: reverted.keys.toSet(),
                ),
        );
      }
      await onSubmitted?.call();
    });
  }

  Future<bool> _confirmClashes(
    LedgerCorrection? correction,
    Map<String, Object?> changes,
  ) async {
    final clashes = {
      for (final MapEntry(:key, :value)
          in (correction?.clashes ?? const <String, String>{}).entries)
        if (changes.containsKey(key)) value,
    };
    if (clashes.isEmpty) return true;
    return await confirmKeepMyVersion(context, what: clashes.join('、')) &&
        mounted;
  }

  Future<void> save(Future<void> Function() send) async {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      _failure = null;
    });
    try {
      await send();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        busy = false;
        _failure = error;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      _saved = true;
    });
    unawaited(HapticFeedback.lightImpact());
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }
}

/// 金額格式不對時的說明；空白不算錯，回 null。
String? amountFormatError(
  String input,
  String code,
  List<CurrencyOption> options,
) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final currency = options.where((c) => c.code == code).firstOrNull;
  if (currency != null && RegExp(r'^[\d,]*\.\d*$').hasMatch(text)) {
    return currency.decimals == 0
        ? '${currency.name}不能有小數'
        : '${currency.name}最多 ${currency.decimals} 位小數';
  }
  return '請輸入大於 0 的金額';
}

/// 卡片裡靠右的數字欄：不要外框、不要填色。
class LedgerNumberField extends StatelessWidget {
  const LedgerNumberField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.hint = '0',
    this.inputFormatters,
  });

  final Key? fieldKey;
  final TextEditingController controller;

  /// 讀屏名稱。
  final String label;
  final ValueChanged<String> onChanged;
  final String hint;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    return MergeSemantics(
      child: Semantics(
        label: label,
        child: TextField(
          key: fieldKey,
          controller: controller,
          textAlign: large ? TextAlign.start : TextAlign.end,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: inputFormatters,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: ledgerPlainDecoration(
            context,
            hint,
            contentPadding: const EdgeInsets.fromLTRB(
              0,
              TpSpacing.s3,
              TpSpacing.s2,
              TpSpacing.s3,
            ),
          ),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

InputDecoration ledgerPlainDecoration(
  BuildContext context,
  String hint, {
  EdgeInsets contentPadding = EdgeInsets.zero,
}) => InputDecoration(
  hintText: hint,
  hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
  isCollapsed: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: contentPadding,
);

DateTime? ledgerDate(String iso) => iso.isEmpty ? null : DateTime.tryParse(iso);

final ledgerFirstDate = DateTime(2000);
final ledgerLastDate = DateTime(2100);
