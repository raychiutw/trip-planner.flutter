/// 分帳畫面共用的小元件：彈出式按鈕、標題＋控制列、帳本列與刪除支出的確認。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/swipe_to_delete.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_amount_text.dart';
import '../../ui/tp_inline_banner.dart';
import '../../ui/tp_more_menu.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';

EdgeInsets expenseFieldPadding(BuildContext context) => EdgeInsets.fromLTRB(
  TpSpacing.s4,
  MediaQuery.textScalerOf(context).scale(TpSpacing.s3),
  TpSpacing.s4,
  TpSpacing.s3,
);

/// HIG 彈出式按鈕：目前值＋上下箭頭，打開的選單裡目前值打勾。
class ExpensePopUpButton<T> extends StatelessWidget {
  const ExpensePopUpButton({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.tooltip,
    this.dividerBefore = const {},
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final String tooltip;

  /// 這些選項前面畫分隔線（例如「未分類」與其他分類之間）。
  final Set<T> dividerBefore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return TpMoreMenuButton<T>(
      tooltip: tooltip,
      onSelected: onChanged,
      items: [
        for (final MapEntry(:key, value: label) in options.entries)
          TpActionItem(
            value: key,
            label: label,
            selected: key == value,
            dividerBefore: dividerBefore.contains(key),
          ),
      ],
      triggerBuilder: (context, onPressed) => InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(TpRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
          child: Padding(
            padding: EdgeInsets.only(
              left: isLargeTextScale(context) ? 0 : TpSpacing.s2,
              right: TpSpacing.s2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    options[value] ?? '',
                    style: theme.textTheme.bodyLarge?.copyWith(color: color),
                  ),
                ),
                const SizedBox(width: TpSpacing.s1),
                Icon(
                  CupertinoIcons.chevron_up_chevron_down,
                  size: 14,
                  color: color,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 幣別清單載入中顯示骨架、失敗顯示錯誤與重試；載入完成不佔位。
class ExpenseCurrencyOptionsStatus extends ConsumerWidget {
  const ExpenseCurrencyOptionsStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(currencyOptionsProvider)
        .when(
          data: (_) => const SizedBox.shrink(),
          loading: () => const SizedBox(
            key: ValueKey('currency-options-loading'),
            height: 72,
            child: AppListLoadingSkeleton(itemCount: 1),
          ),
          error: (_, _) => Padding(
            padding: const EdgeInsets.only(bottom: TpSpacing.s4),
            child: TpInlineBanner(
              key: const ValueKey('currency-options-error'),
              message: '幣別清單載入失敗，暫時以幣別代碼顯示。',
              action: TextButton(
                onPressed: () => ref.invalidate(currencyOptionsProvider),
                child: const Text('重試'),
              ),
            ),
          ),
        );
  }
}

/// 標題＋右側控制的列；最大字級時改成上下排。
class ExpensePopRow extends StatelessWidget {
  const ExpensePopRow({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final label = Text(title, style: Theme.of(context).textTheme.bodyLarge);
    if (!isLargeTextScale(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s1,
          TpSpacing.s2,
          TpSpacing.s1,
        ),
        child: Row(
          children: [
            label,
            const SizedBox(width: TpSpacing.s3),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: child,
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s2,
        TpSpacing.s1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [label, child],
      ),
    );
  }
}

IconData expenseCategoryIcon(ExpenseCategory? category) => switch (category) {
  ExpenseCategory.food => CupertinoIcons.cart_fill,
  ExpenseCategory.transport => CupertinoIcons.tram_fill,
  ExpenseCategory.lodging => CupertinoIcons.bed_double_fill,
  ExpenseCategory.ticket => CupertinoIcons.tickets_fill,
  ExpenseCategory.shopping => CupertinoIcons.bag_fill,
  ExpenseCategory.other || null => CupertinoIcons.ellipsis_circle_fill,
};

TpTone expenseCategoryTone(ExpenseCategory? category) => switch (category) {
  ExpenseCategory.food => TpTone.cocoa,
  ExpenseCategory.transport || ExpenseCategory.lodging => TpTone.caramel,
  _ => TpTone.brown,
};

String expenseTitle(LedgerExpense expense) {
  final title = expense.title;
  if (title != null && title.isNotEmpty) return title;
  return '未命名支出';
}

/// 份數增減：減到 1 為止。
class ExpenseSharesStepper extends StatelessWidget {
  const ExpenseSharesStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = '份數',
    this.minusKey,
    this.plusKey,
  });

  final int value;
  final ValueChanged<int> onChanged;

  /// 讀屏時加在按鈕名稱前面，分得出是哪一位的。
  final String label;
  final Key? minusKey;
  final Key? plusKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget button(Key? key, String tooltip, IconData icon, int? next) =>
        IconButton(
          key: key,
          tooltip: tooltip,
          onPressed: next == null ? null : () => onChanged(next),
          icon: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: 36, child: Icon(icon, size: 16)),
          ),
          padding: EdgeInsets.zero,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          minusKey,
          '$label減一份',
          CupertinoIcons.minus,
          value > 1 ? value - 1 : null,
        ),
        Semantics(
          liveRegion: true,
          child: Text('$value 份', style: Theme.of(context).textTheme.bodyLarge),
        ),
        button(plusKey, '$label加一份', CupertinoIcons.plus, value + 1),
      ],
    );
  }
}

/// 先確認再送出刪除；成功回 true。
Future<bool> confirmDeleteExpense(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required LedgerExpense expense,
  required TpDestructiveConfirmSource source,
}) async {
  final confirmed = await showAppDestructiveConfirm(
    context,
    source: source,
    title: '刪除「${expenseTitle(expense)}」？',
    message: '這筆支出會從帳本永久刪除，結算也會跟著更新。',
    confirmLabel: '刪除支出',
  );
  if (!confirmed || !context.mounted) return false;
  return _submitExpenseDelete(context, ref, tripId: tripId, expense: expense);
}

Future<bool> _submitExpenseDelete(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required LedgerExpense expense,
}) async {
  try {
    await submitLedgerOp(
      ref,
      tripId,
      LedgerOp.delete(LedgerCollection.expenses, expense.id, expense.version),
    );
    return true;
  } on Exception catch (error) {
    if (context.mounted) {
      showAppError(
        context,
        ledgerWriteErrorMessage(error),
        onRetry: ledgerWriteRetryable(error)
            ? () => unawaited(
                _submitExpenseDelete(
                  context,
                  ref,
                  tripId: tripId,
                  expense: expense,
                ),
              )
            : null,
      );
    }
    return false;
  }
}

String currencyName(String code, List<CurrencyOption> options) =>
    options.where((c) => c.code == code).firstOrNull?.name ?? code;

String expenseHomeLocation(String tripId) =>
    '/expense?tripId=${Uri.encodeQueryComponent(tripId)}';

String expenseSettlementLocation(String tripId) =>
    '/expense/${Uri.encodeComponent(tripId)}/settlement';

String expenseDetailLocation(String tripId, String expenseId) =>
    '/expense/${Uri.encodeComponent(tripId)}/expenses/${Uri.encodeComponent(expenseId)}';

enum _RowAction { edit, copy, delete }

/// 帳本列上的同步狀態；沒有要說明的就是 null。
String? expenseSyncStatus({required bool pending, required bool conflicted}) =>
    conflicted
    ? '同步衝突'
    : pending
    ? '尚未同步'
    : null;

/// 建立一列的選單按鈕；[triggerBuilder] 省略時是「⋯」。
typedef ExpenseRowMenuBuilder =
    Widget Function({
      Widget Function(BuildContext, VoidCallback?)? triggerBuilder,
    });

/// 可寫時替一列加上左滑刪除與長按選單；不能寫時 [builder] 拿到 null。
class ExpenseRowActions extends ConsumerStatefulWidget {
  const ExpenseRowActions({
    super.key,
    required this.ledger,
    required this.expense,
    required this.onEdit,
    required this.onCopy,
    required this.builder,
  });

  final ExpenseLedger ledger;
  final LedgerExpense expense;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  final Widget Function(BuildContext context, ExpenseRowMenuBuilder? menu)
  builder;

  @override
  ConsumerState<ExpenseRowActions> createState() => _ExpenseRowActionsState();
}

class _ExpenseRowActionsState extends ConsumerState<ExpenseRowActions> {
  final _menuController = TpMoreMenuController();

  Future<void> _delete(TpDestructiveConfirmSource source) async {
    await confirmDeleteExpense(
      context,
      ref,
      tripId: widget.ledger.tripId,
      expense: widget.expense,
      source: source,
    );
  }

  void _onMenu(_RowAction action) {
    switch (action) {
      case _RowAction.edit:
        widget.onEdit();
      case _RowAction.copy:
        widget.onCopy();
      case _RowAction.delete:
        unawaited(_delete(TpDestructiveConfirmSource.menu));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!canWriteLedger(widget.ledger)) return widget.builder(context, null);
    return GestureDetector(
      onLongPress: _menuController.open,
      child: SwipeToDelete(
        dismissKey: ValueKey('expense-dismiss-${widget.expense.id}'),
        onDelete: () => _delete(TpDestructiveConfirmSource.direct),
        child: widget.builder(
          context,
          ({triggerBuilder}) => TpMoreMenuButton<_RowAction>(
            key: ValueKey('expense-row-more-${widget.expense.id}'),
            controller: _menuController,
            tooltip: '支出選項',
            plain: true,
            triggerBuilder: triggerBuilder,
            onSelected: _onMenu,
            items: const [
              TpActionItem(
                value: _RowAction.edit,
                label: '編輯',
                icon: CupertinoIcons.pencil,
              ),
              TpActionItem(
                value: _RowAction.copy,
                label: '複製一筆',
                icon: CupertinoIcons.doc_on_doc,
              ),
              TpActionItem(
                value: _RowAction.delete,
                label: '刪除',
                icon: CupertinoIcons.delete,
                role: TpActionRole.destructive,
                dividerBefore: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 帳本一列：分類、名稱、付款人與分攤、金額與你的份；可寫時左滑刪除、長按或「⋯」出選單。
class ExpenseLedgerRow extends ConsumerWidget {
  const ExpenseLedgerRow({
    super.key,
    required this.ledger,
    required this.expense,
    required this.onOpen,
    required this.onEdit,
    required this.onCopy,
    this.conflicted = false,
  });

  final ExpenseLedger ledger;
  final LedgerExpense expense;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onCopy;

  /// 標示這筆有待處理的同步衝突。
  final bool conflicted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final part = myPart(expense, ledger.myMemberId);
    final pending =
        ref
            .watch(ledgerPendingIdsProvider(ledger.tripId))
            .value
            ?.contains(expense.id) ??
        false;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tone = theme.colorScheme.tone(expenseCategoryTone(expense.category));
    final icon = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Icon(
        expenseCategoryIcon(expense.category),
        size: 18,
        color: tone.foreground,
      ),
    );
    final description = [
      Text(expenseTitle(expense), style: theme.textTheme.bodyLarge),
      Text(
        '${memberName(ledger, expense.payerId)}付 · '
        '${splitSummary(expense)}',
        style: secondary,
      ),
      if (expenseSyncStatus(pending: pending, conflicted: conflicted)
          case final status?)
        Text(status, style: secondary),
    ];
    final amounts = [
      TpAmountText(
        formatMoney(expense.amount, expense.currency, currencies),
        style: theme.textTheme.bodyLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      if (part != null)
        TpAmountText(
          '${part.lent ? '你借出' : '你的份'} '
          '${formatMoney(part.amount, expense.currency, currencies)}',
          style: secondary,
        ),
    ];
    return ExpenseRowActions(
      ledger: ledger,
      expense: expense,
      onEdit: onEdit,
      onCopy: onCopy,
      builder: (context, menu) {
        final more = menu?.call();
        return InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              TpSpacing.s3,
              TpSpacing.s2,
              TpSpacing.s3,
            ),
            child: isLargeTextScale(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [icon, const Spacer(), ?more]),
                      Padding(
                        padding: const EdgeInsets.only(right: TpSpacing.s2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [...description, ...amounts],
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      icon,
                      const SizedBox(width: TpSpacing.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: description,
                        ),
                      ),
                      const SizedBox(width: TpSpacing.s2),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: amounts,
                      ),
                      ?more,
                    ],
                  ),
          ),
        );
      },
    );
  }
}
