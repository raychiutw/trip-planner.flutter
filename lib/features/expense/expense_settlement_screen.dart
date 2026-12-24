/// 結算：hero 之後用分段控制切換「分開／合併」。分開是每個幣別一張卡片（每人已付、應付
/// 與淨額），合併是換成結算幣別的一張卡片；接著是建議轉帳、還款紀錄與「幣別與匯率」。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/right_pane.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/expense_settlement.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/tp_button.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_banner.dart';
import '../../ui/tp_segmented_control.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_rates_sheet.dart';
import 'expense_settlement_widgets.dart';
import 'expense_widgets.dart';
import 'repayment_form_sheet.dart';

class ExpenseSettlementScreen extends ConsumerWidget {
  const ExpenseSettlementScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(expenseLedgerProvider(tripId));
    return Scaffold(
      appBar: TpAppBar(
        role: AppRightPane.detailRole(context),
        title: const Text('結算'),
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
        data: (ledger) => _SettlementBody(ledger: ledger),
      ),
    );
  }
}

class _SettlementBody extends ConsumerStatefulWidget {
  const _SettlementBody({required this.ledger});

  final ExpenseLedger ledger;

  @override
  ConsumerState<_SettlementBody> createState() => _SettlementBodyState();
}

class _SettlementBodyState extends ConsumerState<_SettlementBody> {
  late bool _combined = widget.ledger.settings.settlementCurrency != null;

  ExpenseLedger get ledger => widget.ledger;

  @override
  Widget build(BuildContext context) {
    final currencies = ref.watch(expenseCurrenciesProvider);
    final options = ref.watch(expenseCurrencyOptionsProvider);
    final pending =
        ref.watch(ledgerPendingIdsProvider(ledger.tripId)).value ?? const {};
    final settlement = ledgerSettlement(ledger, currencies);
    final settled = settlement.byCurrency.isNotEmpty && settlement.settled;
    final open = settlement.byCurrency.isNotEmpty && !settled;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-settlement-content'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ExpenseCurrencyOptionsStatus(),
                if (open) ?_combineBanner(settlement, options),
                TpBrandHero(
                  key: const ValueKey('settle-hero'),
                  eyebrow: '結算',
                  eyebrowIcon: settled
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.arrow_right_arrow_left_circle_fill,
                  title: settled
                      ? '已結清'
                      : settlementTitle(ledger, settlement, currencies),
                  subtitle:
                      '${ledger.expenses.length} 筆支出 · '
                      '${ledger.repayments.length} 筆還款',
                ),
                const SizedBox(height: TpSpacing.s4),
                if (open) ...[
                  TpSegmentedControl<bool>(
                    value: _combined,
                    options: const {false: '分開', true: '合併'},
                    onChanged: (v) => setState(() => _combined = v),
                  ),
                  const SizedBox(height: TpSpacing.s4),
                  if (!_combined)
                    ..._separate(settlement, currencies, options)
                  else if (settlement.combined case final combined?)
                    ..._merged(settlement, combined, currencies, options)
                  else if (_onlyHome(settlement))
                    ..._separate(settlement, currencies, options),
                ],
                _repayments(currencies, pending, settled: settled),
                TpFormSection(
                  children: [
                    TpFormRow(
                      key: const ValueKey('settle-open-currencies'),
                      label: '幣別與匯率',
                      onTap: () => openExpenseCurrencies(context, ledger),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 只用到一種幣別，而且就是結算幣別：不用匯率，合併與分開相同。
  bool _onlyHome(Settlement settlement) {
    final settings = ledger.settings;
    return settlement.byCurrency.length == 1 &&
        settlement.byCurrency.single.currency ==
            (settings.settlementCurrency ?? settings.homeCurrency);
  }

  Widget? _combineBanner(Settlement settlement, List<CurrencyOption> options) {
    final settings = ledger.settings;
    final canWrite = canWriteLedger(ledger);
    final target = settings.settlementCurrency;
    final missing = target != null
        ? settlement.missingRates
        : [
            for (final c in settlement.byCurrency)
              if (c.currency != settings.homeCurrency) c.currency,
          ];
    if (!_combined && (target == null || missing.isEmpty)) return null;
    String message;
    String? action;
    if (!settings.confirmed) {
      message = canWrite ? '先確認旅行幣別，才能合併結算。' : '這趟行程還沒設定合併結算。';
      action = '確認幣別';
    } else if (_onlyHome(settlement)) {
      return null;
    } else if (target == null && !canWrite) {
      message = '這趟行程還沒設定合併結算。';
    } else if (missing.isEmpty) {
      return null;
    } else {
      final names = [for (final code in missing) currencyName(code, options)];
      message = '還缺${names.join('、')}的匯率，補上後才能合併結算。';
      action = '填匯率';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s4),
      child: TpInlineBanner.info(
        message: message,
        action: !canWrite || action == null
            ? null
            : TpButton(
                label: action,
                size: TpButtonSize.inline,
                role: TpButtonRole.secondary,
                onPressed: () => openExpenseCurrencies(context, ledger),
              ),
      ),
    );
  }

  ValueChanged<CurrencyTransfer>? get _onRepay => canWriteLedger(ledger)
      ? (t) => unawaited(
          showRepaymentFormSheet(context, ledger: ledger, suggestion: t),
        )
      : null;

  List<Widget> _transfers(
    List<CurrencyTransfer> transfers,
    List<Currency> currencies,
  ) => [
    if (transfers.isNotEmpty)
      ExpenseTransferSection(
        key: const ValueKey('settle-transfers'),
        title: '建議轉帳',
        ledger: ledger,
        transfers: transfers,
        currencies: currencies,
        onRepay: _onRepay,
      ),
  ];

  List<Widget> _separate(
    Settlement settlement,
    List<Currency> currencies,
    List<CurrencyOption> options,
  ) {
    const separately = '各幣別分開計算，不同幣別不會互抵。';
    final all = settlement.byCurrency;
    final single = all.length == 1;
    final visible = {for (final m in visibleMembers(ledger)) m.id};
    return [
      for (final (index, c) in all.indexed)
        TpFormSection(
          key: ValueKey('settle-card-${c.currency}'),
          title: single ? '每個人' : currencyLabel(c.currency, options),
          footer: single
              ? '單位是${currencyName(c.currency, options)}。$separately'
              : index == all.length - 1
              ? separately
              : null,
          children: [
            for (final b in c.balances)
              if (_active(b) || single && visible.contains(b.memberId))
                _BalanceRow(
                  name: memberNameWithMe(ledger, b.memberId),
                  detail: _balanceDetail(
                    b,
                    (n) => formatAmount(n, c.currency, currencies),
                  ),
                  net: b.net,
                  amount: formatAmount(b.net, c.currency, currencies),
                ),
          ],
        ),
      ..._transfers(transfersFor(settlement, null), currencies),
    ];
  }

  static bool _active(Balance b) =>
      b.paid != 0 || b.owed != 0 || b.sent != 0 || b.received != 0;

  static String _balanceDetail(Balance b, String Function(int) amount) =>
      !_active(b)
      ? '沒有參與支出'
      : [
          '已付 ${amount(b.paid)}',
          '應付 ${amount(b.owed)}',
          if (b.sent != 0) '已還 ${amount(b.sent)}',
          if (b.received != 0) '收到 ${amount(b.received)}',
        ].join(' · ');

  List<Widget> _merged(
    Settlement settlement,
    CombinedSettlement combined,
    List<Currency> currencies,
    List<CurrencyOption> options,
  ) {
    final visible = {for (final m in visibleMembers(ledger)) m.id};
    return [
      TpFormSection(
        key: const ValueKey('settle-card-combined'),
        title: '每個人',
        footer:
            '合併成${currencyName(combined.currency, options)}。'
            '${_onlyHome(settlement) ? '目前只有一種幣別，結果和分開算相同。' : ''}',
        children: [
          for (final b in combined.balances)
            if (b.net != 0 || visible.contains(b.memberId))
              _BalanceRow(
                name: memberNameWithMe(ledger, b.memberId),
                net: b.net,
                amount: formatAmount(b.net, combined.currency, currencies),
              ),
        ],
      ),
      ..._transfers([
        for (final t in combined.transfers)
          CurrencyTransfer(
            currency: combined.currency,
            fromId: t.fromId,
            toId: t.toId,
            amount: t.amount,
          ),
      ], currencies),
    ];
  }

  Widget _repayments(
    List<Currency> currencies,
    Set<String> pending, {
    required bool settled,
  }) => TpFormSection(
    title: '還款紀錄',
    footer: settled ? '之後補記支出，結算會再出現。' : null,
    children: [
      if (ledger.repayments.isEmpty) const TpFormRow(label: '還沒有還款'),
      for (final r in ledger.repayments)
        TpSettingsRow(
          key: ValueKey('settle-repayment-${r.id}'),
          title:
              '${memberNameWithMe(ledger, r.fromId)} → '
              '${memberNameWithMe(ledger, r.toId)}',
          subtitle: [
            dateLabel(r.date),
            if (r.note != null && r.note!.isNotEmpty) r.note!,
            if (pending.contains(r.id)) '尚未同步',
          ].join(' · '),
          value: formatMoney(r.amount, r.currency, currencies),
          onTap: canWriteLedger(ledger)
              ? () => unawaited(
                  showRepaymentFormSheet(context, ledger: ledger, repayment: r),
                )
              : null,
        ),
    ],
  );
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({
    required this.name,
    required this.net,
    required this.amount,
    this.detail,
  });

  final String name;
  final String? detail;
  final int net;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final large = isLargeTextScale(context);
    final theme = Theme.of(context);
    final balance = net == 0 ? '0' : '${net > 0 ? '應收' : '應付'} $amount';
    return TpSettingsRow(
      title: name,
      subtitle: detail,
      value: large ? balance : null,
      trailing: large
          ? null
          : Text(
              balance,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
    );
  }
}
