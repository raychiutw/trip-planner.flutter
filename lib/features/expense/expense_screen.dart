/// 根分頁「分帳」：依目前行程顯示帳本，沒有行程時引導建立。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_filled_button.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_more_menu.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import '../trip_detail/trip_days_lookup.dart';
import '../trips/current_trip_provider.dart';
import '../trips/current_trip_shell.dart';
import '../trips/trip_title_button.dart';
import '../trips/trips_list_screen.dart';
import 'expense_form_sheet.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

class ExpenseScreen extends StatelessWidget {
  const ExpenseScreen({super.key, this.initialTripId});

  final String? initialTripId;

  @override
  Widget build(BuildContext context) {
    return CurrentTripShell(
      initialTripId: initialTripId,
      title: '分帳',
      emptyIcon: CupertinoIcons.arrow_right_arrow_left_circle,
      emptyBody: '新增第一個行程後，就能在這裡記下旅伴先墊的錢，最後算出誰該付誰多少。',
      locationFor: (tripId) =>
          '/expense?tripId=${Uri.encodeQueryComponent(tripId)}',
      builder: (context, trip) => _ExpenseTripView(
        key: ValueKey('expense-trip-${trip.tripId}'),
        trip: trip,
      ),
    );
  }
}

enum _MoreAction { members, currencies }

class _ExpenseTripView extends ConsumerWidget {
  const _ExpenseTripView({super.key, required this.trip});

  final TripSummary trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(myTripsProvider).value ?? const <TripSummary>[];
    final ledgerState = ref.watch(expenseLedgerProvider(trip.tripId));
    final ledger = ledgerState.hasError ? null : ledgerState.value;
    final canWrite = canWriteLedger(ledger);
    final encodedTrip = Uri.encodeComponent(trip.tripId);
    return TpRootScaffold(
      header: TpRootHeaderConfig(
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
          if (canWrite)
            TpToolbarGlassButton(
              key: const ValueKey('expense-add'),
              tooltip: '新增支出',
              onPressed: () =>
                  unawaited(showExpenseFormSheet(context, ledger: ledger!)),
              child: Icon(
                CupertinoIcons.add,
                size: 22,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          if (ledger != null)
            TpMoreMenuButton<_MoreAction>(
              key: const ValueKey('expense-more'),
              tooltip: '更多',
              onSelected: (action) => switch (action) {
                _MoreAction.members => context.push(
                  '/expense/$encodedTrip/members',
                ),
                _MoreAction.currencies => context.push(
                  '/edit-trip/$encodedTrip',
                ),
              },
              items: [
                const TpActionItem(
                  key: ValueKey('expense-menu-members'),
                  value: _MoreAction.members,
                  label: '分帳成員',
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
            ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canWrite && !ledger.settings.confirmed)
          _ConfirmCurrenciesPrompt(tripId: ledger.tripId),
        TpSettingsGroup(
          title: canWrite ? '我的收支' : '這趟總花費',
          children: [
            if (expenses.isEmpty)
              TpStateView(
                kind: TpStateKind.empty,
                title: '還沒有支出',
                message: canWrite
                    ? '記下第一筆支出後，這裡會顯示你目前應收或應付的金額。'
                    : '你可以查看這趟的花費與建議轉帳，但不能記帳。',
              )
            else
              _Totals(ledger: ledger, currencies: currencies),
          ],
        ),
        for (final (date, rows) in _byDate(expenses))
          TpSettingsGroup(
            title: dateLabel(date),
            children: [
              TpGroupedSurface(
                children: [
                  for (final expense in rows)
                    ExpenseLedgerRow(
                      key: ValueKey('expense-row-${expense.id}'),
                      ledger: ledger,
                      expense: expense,
                      onEdit: () => unawaited(
                        showExpenseFormSheet(
                          context,
                          ledger: ledger,
                          expense: expense,
                        ),
                      ),
                      onCopy: () => unawaited(
                        showExpenseFormSheet(
                          context,
                          ledger: ledger,
                          copyFrom: expense,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
      ],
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

/// 我的收支：每個幣別我付了多少、我的份多少；不能寫的人看每個幣別的總花費。
class _Totals extends StatelessWidget {
  const _Totals({required this.ledger, required this.currencies});

  final ExpenseLedger ledger;
  final List<Currency> currencies;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = canWriteLedger(ledger) ? ledger.myMemberId : null;
    final totals = <String, int>{};
    final paid = <String, int>{};
    final share = <String, int>{};
    for (final e in ledger.expenses) {
      totals.update(e.currency, (v) => v + e.amount, ifAbsent: () => e.amount);
      if (me == null) continue;
      if (e.payerId == me) {
        paid.update(e.currency, (v) => v + e.amount, ifAbsent: () => e.amount);
      }
      final mine =
          apportion(
            e.core,
          ).where((s) => s.memberId == me).firstOrNull?.amount ??
          0;
      share.update(e.currency, (v) => v + mine, ifAbsent: () => mine);
    }
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TpGroupedSurface(
      children: [
        for (final code in totals.keys)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TpSpacing.s4,
              vertical: TpSpacing.s3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (me == null)
                  Text(
                    formatMoney(totals[code]!, code, currencies),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else ...[
                  Text(
                    '你的份 ${formatMoney(share[code] ?? 0, code, currencies)}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '你付了 ${formatMoney(paid[code] ?? 0, code, currencies)}'
                    ' · 全部 ${formatMoney(totals[code]!, code, currencies)}',
                    style: secondary,
                  ),
                ],
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            0,
            TpSpacing.s4,
            TpSpacing.s3,
          ),
          child: Text(
            '${ledger.expenses.length} 筆支出 · '
            '${visibleMembers(ledger).length} 位成員',
            style: secondary,
          ),
        ),
      ],
    );
  }
}

class _ConfirmCurrenciesPrompt extends StatelessWidget {
  const _ConfirmCurrenciesPrompt({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpSettingsGroup(
      children: [
        TpGroupedSurface(
          children: [
            Padding(
              padding: const EdgeInsets.all(TpSpacing.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('先確認這趟的旅行幣別', style: theme.textTheme.titleMedium),
                  const SizedBox(height: TpSpacing.s1),
                  Text(
                    '記支出時能選的幣別來自行程的幣別設定。確認後，排第一的幣別會是預設幣別。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s3),
                  TpFilledButton(
                    key: const ValueKey('expense-confirm-currencies'),
                    label: '確認幣別',
                    tonal: true,
                    onPressed: () => context.push(
                      '/edit-trip/${Uri.encodeComponent(tripId)}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
