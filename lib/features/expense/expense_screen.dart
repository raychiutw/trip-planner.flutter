/// 根分頁「分帳」：依目前行程顯示帳本，沒有行程時引導建立。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/right_pane.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settlement.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_button.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_banner.dart';
import '../../ui/tp_state_view.dart';
import '../trip_detail/trip_days_lookup.dart';
import '../trips/current_trip_provider.dart';
import '../trips/current_trip_shell.dart';
import '../trips/trip_title_button.dart';
import '../../app/my_trips.dart';
import 'expense_form_sheet.dart';
import 'expense_ledger_table.dart';
import 'expense_pane_link.dart';
import 'expense_providers.dart';
import 'expense_rates_sheet.dart';
import 'expense_settlement_widgets.dart';
import 'expense_widgets.dart';
import 'repayment_form_sheet.dart';

class ExpenseScreen extends StatelessWidget {
  const ExpenseScreen({super.key, this.initialTripId, this.paneRequest});

  final String? initialTripId;

  /// 網址指定要開的明細或結算。
  final ExpensePaneRequest? paneRequest;

  @override
  Widget build(BuildContext context) {
    return CurrentTripShell(
      initialTripId: initialTripId,
      title: '分帳',
      emptyIcon: CupertinoIcons.arrow_right_arrow_left_circle,
      emptyBody: '新增第一個行程後，就能在這裡記下旅伴先墊的錢，最後算出誰該付誰多少。',
      locationFor: expenseHomeLocation,
      builder: (context, trip) => AppRightPaneHost(
        subject: trip.tripId,
        separate: true,
        child: _ExpenseTripView(
          key: ValueKey('expense-trip-${trip.tripId}'),
          trip: trip,
          paneRequest: trip.tripId == initialTripId ? paneRequest : null,
        ),
      ),
    );
  }
}

enum _MoreAction { repay, settle, members, currencies }

class _ExpenseTripView extends ConsumerStatefulWidget {
  const _ExpenseTripView({
    super.key,
    required this.trip,
    required this.paneRequest,
  });

  final TripSummary trip;
  final ExpensePaneRequest? paneRequest;

  @override
  ConsumerState<_ExpenseTripView> createState() => _ExpenseTripViewState();
}

class _ExpenseTripViewState extends ConsumerState<_ExpenseTripView> {
  @override
  void initState() {
    super.initState();
    _openRequestedPane();
  }

  @override
  void didUpdateWidget(covariant _ExpenseTripView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paneRequest != widget.paneRequest) _openRequestedPane();
  }

  void _openRequestedPane() {
    final request = widget.paneRequest;
    if (request == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tripId = widget.trip.tripId;
      GoRouter.of(context).go(expenseHomeLocation(tripId));
      unawaited(openExpensePane(context, tripId, expenseId: request.expenseId));
    });
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final trips = ref
        .watch(myTripsProvider)
        .when(
          data: (trips) => trips,
          loading: () => const <TripSummary>[],
          error: (_, _) => const <TripSummary>[],
        );
    final ledgerState = ref.watch(expenseLedgerProvider(trip.tripId));
    final ledger = loadedLedger(ledgerState);
    final canWrite = canWriteLedger(ledger);
    final encodedTrip = Uri.encodeComponent(trip.tripId);
    final more = ledger == null
        ? null
        : TpMoreMenuButton<_MoreAction>(
            key: const ValueKey('expense-more'),
            tooltip: '更多',
            onSelected: (action) => switch (action) {
              _MoreAction.repay => unawaited(
                showRepaymentFormSheet(context, ledger: ledger),
              ),
              _MoreAction.settle => unawaited(
                openExpensePane(context, trip.tripId),
              ),
              _MoreAction.members => context.push(
                '/expense/$encodedTrip/members',
              ),
              _MoreAction.currencies => openExpenseCurrencies(context, ledger),
            },
            items: [
              if (canWrite)
                const TpActionItem(
                  key: ValueKey('expense-menu-repay'),
                  value: _MoreAction.repay,
                  label: '記一筆還款',
                  icon: CupertinoIcons.arrow_right_arrow_left,
                ),
              const TpActionItem(
                key: ValueKey('expense-menu-settle'),
                value: _MoreAction.settle,
                label: '結算',
                icon: CupertinoIcons.checkmark_seal,
              ),
              const TpActionItem(
                key: ValueKey('expense-menu-members'),
                value: _MoreAction.members,
                label: '分帳成員',
                dividerBefore: true,
                icon: CupertinoIcons.person_2,
              ),
              if (canWrite)
                const TpActionItem(
                  key: ValueKey('expense-menu-currencies'),
                  value: _MoreAction.currencies,
                  label: '幣別與匯率',
                  icon: CupertinoIcons.money_yen_circle,
                ),
            ],
          );
    return TpRootScaffold(
      header: TpRootHeaderConfig(
        pageName: '分帳',
        titleMode: TpRootTitleMode.capsule,
        title: TripTitleButton(
          key: const ValueKey('expense-trip-picker'),
          currentTripId: trip.tripId,
          currentTitle: tripDisplayTitle(summary: trip),
          trips: trips,
          onSelected: (tripId) => unawaited(
            ref.read(currentTripIdProvider.notifier).select(tripId),
          ),
        ),
        actions: [
          if (more != null && canWrite)
            TpToolbarActionGroup(
              children: [
                TpToolbarIconButton(
                  key: const ValueKey('expense-add'),
                  icon: CupertinoIcons.add,
                  tooltip: '記支出',
                  onPressed: () =>
                      unawaited(showExpenseFormSheet(context, ledger: ledger!)),
                ),
                more,
              ],
            )
          else
            ?more,
        ],
      ),
      body: TpRootScrollView(
        slivers: ledgerState.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          data: (ledger) => [
            SliverToBoxAdapter(
              child: AppAdaptiveContent(
                maxWidth: AppContentWidth.form,
                contentKey: const ValueKey('expense-content'),
                child: _LedgerBody(ledger: ledger),
              ),
            ),
          ],
          loading: () => const [
            SliverFillRemaining(child: AppListLoadingSkeleton()),
          ],
          error: (error, _) => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: _LedgerFailure(
                failure: ledgerLoadFailure(error),
                onRetry: () =>
                    ref.invalidate(expenseLedgerProvider(trip.tripId)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LedgerFailure extends StatelessWidget {
  const _LedgerFailure({required this.failure, required this.onRetry});

  final LedgerLoadFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return switch (failure) {
      LedgerLoadFailure.needsOnline => TpStateView(
        kind: TpStateKind.offline,
        title: '需要先連線一次',
        message: '這趟的帳本還沒下載到這台裝置。連上網路打開一次後，之後離線也能查看與記帳。',
        actionLabel: '重試',
        onAction: onRetry,
      ),
      LedgerLoadFailure.denied => const TpStateView(
        kind: TpStateKind.permission,
        title: '看不到這趟的帳本',
        message: '只有這趟行程的 owner 與旅伴能看帳本。',
      ),
      LedgerLoadFailure.other => TpStateView(
        kind: TpStateKind.error,
        title: '帳本載入失敗',
        message: '請稍後再試。',
        actionLabel: '重試',
        onAction: onRetry,
      ),
    };
  }
}

class _LedgerBody extends ConsumerWidget {
  const _LedgerBody({required this.ledger});

  final ExpenseLedger ledger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canWrite = canWriteLedger(ledger);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final expenses = ledger.expenses;
    final empty = expenses.isEmpty && ledger.repayments.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!canWrite) ...[
            const TpInlineBanner.info(message: '你是檢視成員，只能看'),
            const SizedBox(height: TpSpacing.s4),
          ],
          if (canWrite && !ledger.settings.confirmed && !empty)
            Padding(
              padding: const EdgeInsets.only(bottom: TpSpacing.s4),
              child: TpInlineBanner.info(
                message: '先確認旅行幣別',
                action: TpButton(
                  key: const ValueKey('expense-confirm-currencies'),
                  label: '確認幣別',
                  size: TpButtonSize.inline,
                  role: TpButtonRole.secondary,
                  onPressed: () => openExpenseCurrencies(context, ledger),
                ),
              ),
            ),
          if (empty)
            _emptyState(context, canWrite: canWrite)
          else ...[
            ExpenseHero(ledger: ledger, currencies: currencies),
            const SizedBox(height: TpSpacing.s4),
            ExpenseTransferSection(
              title: ledger.myMemberId == null ? '建議轉帳' : '跟你有關的轉帳',
              ledger: ledger,
              me: ledger.myMemberId,
              transfers: transfersFor(
                ledgerSettlement(ledger, currencies),
                ledger.myMemberId,
              ),
              currencies: currencies,
              onRepay: canWrite
                  ? (transfer) => unawaited(
                      showRepaymentFormSheet(
                        context,
                        ledger: ledger,
                        suggestion: transfer,
                      ),
                    )
                  : null,
            ),
          ],
          if (expenses.isNotEmpty) _expenses(context, ref),
        ],
      ),
    );
  }

  Widget _expenses(BuildContext context, WidgetRef ref) {
    final groups = _byDate(ledger.expenses);
    void open(LedgerExpense expense) => unawaited(
      openExpensePane(context, ledger.tripId, expenseId: expense.id),
    );
    void edit(LedgerExpense expense) => unawaited(
      showExpenseFormSheet(context, ledger: ledger, expense: expense),
    );
    void copy(LedgerExpense expense) => unawaited(
      showExpenseFormSheet(context, ledger: ledger, copyFrom: expense),
    );
    Widget list({Set<String> conflicted = const {}}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (date, rows) in groups)
          TpFormSection(
            title: dateLabel(date),
            children: [
              for (final expense in rows)
                ExpenseLedgerRow(
                  key: ValueKey('expense-row-${expense.id}'),
                  ledger: ledger,
                  expense: expense,
                  conflicted: conflicted.contains(expense.id),
                  onOpen: () => open(expense),
                  onEdit: () => edit(expense),
                  onCopy: () => copy(expense),
                ),
            ],
          ),
      ],
    );
    final layout = AppRightPaneScope.maybeOf(context)?.layout;
    if (layout == null || layout == AppPaneLayout.compact) return list();
    return ExpenseLedgerTable(
      key: const ValueKey('expense-table'),
      ledger: ledger,
      expenses: [for (final (_, rows) in groups) ...rows],
      onOpen: open,
      onEdit: edit,
      onCopy: copy,
      fallback: (_) =>
          list(conflicted: ref.watch(ledgerConflictIdsProvider(ledger.tripId))),
    );
  }

  Widget _emptyState(BuildContext context, {required bool canWrite}) {
    if (canWrite && !ledger.settings.confirmed) {
      return TpStateView(
        key: const ValueKey('expense-empty'),
        kind: TpStateKind.empty,
        title: '先確認旅行幣別',
        message: '記支出時能選的幣別來自這裡，排第一的是預設幣別。',
        actionLabel: '確認幣別',
        onAction: () => openExpenseCurrencies(context, ledger),
      );
    }
    return TpStateView(
      key: const ValueKey('expense-empty'),
      kind: TpStateKind.empty,
      title: '還沒有支出',
      message: canWrite ? '記下第一筆支出後，這裡會顯示你應收或應付的金額。' : '有人記下支出後，這裡會列出每一筆。',
      actionLabel: canWrite ? '記支出' : null,
      onAction: canWrite
          ? () => unawaited(showExpenseFormSheet(context, ledger: ledger))
          : null,
    );
  }

  static List<(String?, List<LedgerExpense>)> _byDate(
    List<LedgerExpense> expenses,
  ) {
    final groups = <String?, List<LedgerExpense>>{};
    for (final e in expenses) {
      groups.putIfAbsent(e.date, () => []).add(e);
    }
    final dates = groups.keys.toList()
      ..sort((a, b) {
        if (a == b) return 0;
        if (a == null) return 1;
        if (b == null) return -1;
        return b.compareTo(a);
      });
    return [for (final d in dates) (d, groups[d]!.reversed.toList())];
  }
}
