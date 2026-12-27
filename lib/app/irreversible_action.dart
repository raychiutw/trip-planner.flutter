import 'dart:async';

import 'package:flutter/cupertino.dart' show showCupertinoDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import '../ui/tp_activity_indicator.dart';
import '../ui/tp_dialog.dart';
import 'adaptive.dart';
import 'app_feedback.dart';

/// 統一不可復原動作的確認、執行中鎖定、成功與可重試失敗狀態。
///
/// [source] 由呼叫端指定 —— 同一個動作可能同時掛在選單與右滑上(時間軸的刪除
/// 景點就是),確認界面依觸發來源決定,不可綁在這裡。
/// [refusalReason] 有值的失敗原樣重試也不會成功:顯示那個說明,不提供重試。
Future<void> confirmAndRunIrreversibleAction(
  BuildContext context, {
  required TpDestructiveConfirmSource source,
  required String title,
  required String message,
  required String actionLabel,
  required String progressLabel,
  required String successMessage,
  required String failureMessage,
  required Future<bool> Function() action,
  String? Function(Exception error)? refusalReason,
  VoidCallback? onSuccess,
  Key progressKey = const ValueKey('irreversible-action-progress'),
}) async {
  final confirmed = await showAppDestructiveConfirm(
    context,
    source: source,
    title: title,
    message: message,
    confirmLabel: actionLabel,
  );
  if (!confirmed) return;

  Future<void> runAction() async {
    if (!context.mounted) return;
    unawaited(
      showCupertinoDialog<void>(
        context: context,
        builder: (_) => PopScope(
          canPop: false,
          child: TpAlertDialog(
            key: progressKey,
            title: Column(
              spacing: TpSpacing.s3,
              children: [
                TpActivityIndicator(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                Text(progressLabel),
              ],
            ),
            actions: const [],
          ),
        ),
      ),
    );

    var succeeded = false;
    String? refused;
    try {
      succeeded = await action();
    } on Exception catch (error) {
      refused = refusalReason?.call(error);
    }
    if (!context.mounted) return;

    Navigator.of(context, rootNavigator: true).pop();
    if (succeeded) {
      onSuccess?.call();
      unawaited(HapticFeedback.mediumImpact());
      showAppNotice(context, successMessage);
      return;
    }
    showAppError(
      context,
      refused ?? failureMessage,
      onRetry: refused == null ? () => unawaited(runAction()) : null,
    );
  }

  await runAction();
}

/// 行程項目與筆記沿用的永久刪除包裝。
Future<void> confirmAndDelete(
  BuildContext context, {
  required TpDestructiveConfirmSource source,
  required String title,
  required String message,
  required Future<void> Function() delete,
  String actionLabel = '刪除',
  VoidCallback? onSuccess,
  String? Function(Exception error)? refusalReason,
}) {
  return confirmAndRunIrreversibleAction(
    context,
    source: source,
    title: title,
    message: message,
    actionLabel: actionLabel,
    progressLabel: '正在刪除…',
    successMessage: '已刪除',
    failureMessage: '刪除失敗，原資料已保留',
    progressKey: const ValueKey('delete-progress'),
    action: () async {
      await delete();
      return true;
    },
    refusalReason: refusalReason,
    onSuccess: onSuccess,
  );
}
