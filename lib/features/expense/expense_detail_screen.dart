/// 支出明細：hero 放名稱與金額，下面是付款人、每人分攤與記錄者；「編輯」在右上，
/// 底部是「複製一筆」與紅字「刪除支出」。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/right_pane.dart';
import '../../models/display_format.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_state_view.dart';
import 'expense_form_sheet.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

class ExpenseDetailScreen extends ConsumerWidget {
  const ExpenseDetailScreen({
    super.key,
    required this.tripId,
    required this.expenseId,
  });

  final String tripId;
  final String expenseId;

  void _leave(BuildContext context) {
    if (AppRightPane.contentOf(context) case final pane?) {
      pane.close();
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(expenseHomeLocation(tripId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(expenseLedgerProvider(tripId));
    final ledger = loadedLedger(state);
    final expense = ledger?.expenses
        .where((e) => e.id == expenseId)
        .firstOrNull;
    final canWrite = canWriteLedger(ledger) && expense != null;
    return Scaffold(
      appBar: TpAppBar(
        role: AppRightPane.detailRole(context),
        title: const Text('支出明細'),
        actions: [
          if (canWrite)
            TpToolbarTextButton(
              key: const ValueKey('expense-detail-edit'),
              label: '編輯',
              onPressed: () => unawaited(
                showExpenseFormSheet(
                  context,
                  ledger: ledger!,
                  expense: expense,
                ),
              ),
            ),
        ],
      ).withSidebarButton(),
      body: state.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const AppListLoadingSkeleton(),
        error: (error, _) => TpStateView(
          kind: TpStateKind.error,
          title: '帳本載入失敗',
          actionLabel: '重試',
          onAction: () => ref.invalidate(expenseLedgerProvider(tripId)),
        ),
        data: (ledger) => expense == null
            ? const TpStateView(
                kind: TpStateKind.noResults,
                title: '找不到這筆支出',
                message: '可能已被刪除。',
              )
            : _DetailBody(
                ledger: ledger,
                expense: expense,
                onDelete: () async {
                  final deleted = await confirmDeleteExpense(
                    context,
                    ref,
                    tripId: tripId,
                    expense: expense,
                    source: TpDestructiveConfirmSource.menu,
                  );
                  if (deleted && context.mounted) _leave(context);
                },
              ),
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({
    required this.ledger,
    required this.expense,
    required this.onDelete,
  });

  final ExpenseLedger ledger;
  final LedgerExpense expense;
  final VoidCallback onDelete;

  String? get _record {
    final createdAt = expense.createdAt;
    if (createdAt == null) return null;
    final updatedAt = expense.updatedAt;
    return [
      '${writerName(ledger, expense.createdBy, expense.botName)}'
          '記錄 · ${formatUtcTimestamp(createdAt)}',
      if (updatedAt != null && updatedAt != createdAt)
        '${writerName(ledger, expense.updatedBy, expense.updatedByBotName)}'
            '最後修改 · ${formatUtcTimestamp(updatedAt)}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currencies = ref.watch(expenseCurrenciesProvider);
    final pending =
        ref
            .watch(ledgerPendingIdsProvider(ledger.tripId))
            .value
            ?.contains(expense.id) ??
        false;
    String money(int n) => formatMoney(n, expense.currency, currencies);
    final note = expense.note ?? '';
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-detail-content'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TpBrandHero(
                  eyebrow: [
                    ?expense.category?.label,
                    dateLabel(expense.date),
                    if (pending) '尚未同步',
                  ].join(' · '),
                  eyebrowIcon: CupertinoIcons.arrow_right_arrow_left_circle,
                  title: expenseTitle(expense),
                  titleDetail: money(expense.amount),
                ),
                const SizedBox(height: TpSpacing.s4),
                TpFormSection(
                  children: [
                    TpFormRow(
                      label: '${memberNameWithMe(ledger, expense.payerId)}付了',
                      value: money(expense.amount),
                    ),
                  ],
                ),
                TpFormSection(
                  title: splitSummary(expense),
                  footer: note.isEmpty ? _record : null,
                  children: [
                    for (final s in apportion(expense.core))
                      TpFormRow(
                        label: memberNameWithMe(ledger, s.memberId),
                        value: money(s.amount),
                      ),
                  ],
                ),
                if (note.isNotEmpty)
                  TpFormSection(
                    title: '備註',
                    footer: _record,
                    children: [TpFormRow(label: note)],
                  ),
                if (canWriteLedger(ledger)) ...[
                  TpFormSection(
                    children: [
                      TpFormRow(
                        key: const ValueKey('expense-detail-copy'),
                        label: '複製一筆',
                        role: TpFormRowRole.action,
                        onTap: () => unawaited(
                          showExpenseFormSheet(
                            context,
                            ledger: ledger,
                            copyFrom: expense,
                          ),
                        ),
                      ),
                    ],
                  ),
                  TpFormSection(
                    children: [
                      TpFormRow(
                        key: const ValueKey('expense-detail-delete'),
                        label: '刪除支出',
                        role: TpFormRowRole.destructive,
                        onTap: onDelete,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
