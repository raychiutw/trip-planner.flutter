/// 支出明細：金額、付款人、每人分攤與記錄者；「編輯」在右上，底部紅字「刪除支出」。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/display_format.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/tp_settings_group.dart';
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
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/expense?tripId=${Uri.encodeQueryComponent(tripId)}');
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
        role: TpAppBarRole.detail,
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currencies = ref.watch(expenseCurrenciesProvider);
    String money(int n) => formatMoney(n, expense.currency, currencies);
    final shares = {
      for (final s in apportion(expense.core)) s.memberId: s.amount,
    };
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final category = expense.category?.label;
    return ListView(
      padding: const EdgeInsets.only(bottom: TpSpacing.s8),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-detail-content'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(TpSpacing.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expenseTitle(expense),
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: TpSpacing.s1),
                    Text(
                      money(expense.amount),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      [?category, dateLabel(expense.date)].join(' · '),
                      style: secondary,
                    ),
                  ],
                ),
              ),
              TpSettingsGroup(
                children: [
                  TpGroupedSurface(
                    children: [
                      TpSettingsRow(
                        title: '${memberName(ledger, expense.payerId)} 付了',
                        value: money(expense.amount),
                      ),
                    ],
                  ),
                ],
              ),
              TpSettingsGroup(
                title: splitSummary(expense),
                children: [
                  TpGroupedSurface(
                    children: [
                      for (final s in expense.splits)
                        TpSettingsRow(
                          title: memberName(ledger, s.memberId),
                          value: money(shares[s.memberId] ?? 0),
                        ),
                    ],
                  ),
                ],
              ),
              if (expense.note case final note? when note.isNotEmpty)
                TpSettingsGroup(
                  title: '備註',
                  children: [
                    TpGroupedSurface(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(TpSpacing.s4),
                          child: Text(note, style: theme.textTheme.bodyLarge),
                        ),
                      ],
                    ),
                  ],
                ),
              if (expense.createdAt case final createdAt?)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TpSpacing.s4,
                    vertical: TpSpacing.s2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${writerName(ledger, expense.createdBy, expense.botName)}'
                        '記錄 · ${formatUtcTimestamp(createdAt)}',
                        style: secondary,
                      ),
                      if (expense.updatedAt case final updatedAt?
                          when updatedAt != createdAt)
                        Text(
                          '${writerName(ledger, expense.updatedBy, expense.updatedByBotName)}'
                          '最後修改 · ${formatUtcTimestamp(updatedAt)}',
                          style: secondary,
                        ),
                    ],
                  ),
                ),
              if (canWriteLedger(ledger))
                TpSettingsGroup(
                  children: [
                    TpGroupedSurface(
                      children: [
                        TpSettingsRow(
                          key: const ValueKey('expense-detail-delete'),
                          title: '刪除支出',
                          destructive: true,
                          onTap: onDelete,
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
