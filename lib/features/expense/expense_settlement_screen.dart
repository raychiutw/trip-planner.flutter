/// 結算：分段控制「分開／合併」。分開是每個幣別一張卡片（每人已付、應付、淨額與建議轉帳），
/// 合併是換成結算幣別的一張卡片；缺匯率時說明缺哪些，可寫的人在這裡填匯率。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_feedback.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/expense_settlement.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_filled_button.dart';
import '../../ui/tp_segmented_control.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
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
      appBar: const TpAppBar(role: TpAppBarRole.detail, title: Text('結算')),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = widget.ledger;
    final currencies = ref.watch(expenseCurrenciesProvider);
    final options = ref.watch(expenseCurrencyOptionsProvider);
    final settlement = ledgerSettlement(ledger, currencies);
    final canWrite = canWriteLedger(ledger);
    final ValueChanged<CurrencyTransfer>? onRepay = canWrite
        ? (t) => unawaited(
            showRepaymentFormSheet(context, ledger: ledger, suggestion: t),
          )
        : null;
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget intro(String text, {Key? key, Color? color}) => Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s3,
        TpSpacing.s4,
        0,
      ),
      child: Text(
        text,
        style: color == null ? note : note?.copyWith(color: color),
      ),
    );
    final children = <Widget>[
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: TpSpacing.s4),
        child: ExpenseCurrencyOptionsStatus(),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s3,
          TpSpacing.s4,
          0,
        ),
        child: TpSegmentedControl<bool>(
          value: _combined,
          options: const {false: '分開', true: '合併'},
          onChanged: (v) => setState(() => _combined = v),
        ),
      ),
    ];
    if (!_combined) {
      if (settlement.byCurrency.isEmpty) {
        children.add(intro('還沒有支出，記下支出後這裡會算出誰該付誰多少。'));
      } else if (settlement.settled) {
        children.add(_AllSettled(ledger: ledger));
      } else {
        children.add(intro('各幣別分開計算，不同幣別的債不會互抵。'));
        for (final c in settlement.byCurrency) {
          children.add(
            _CurrencyCard(
              key: ValueKey('settle-card-${c.currency}'),
              title: currencyLabel(c.currency, options),
              settled: c.settled,
              transfers: [
                for (final t in c.transfers)
                  CurrencyTransfer(
                    currency: c.currency,
                    fromId: t.fromId,
                    toId: t.toId,
                    amount: t.amount,
                  ),
              ],
              ledger: ledger,
              currencies: currencies,
              onRepay: onRepay,
              children: [
                for (final b in c.balances)
                  if (b.paid != 0 ||
                      b.owed != 0 ||
                      b.sent != 0 ||
                      b.received != 0)
                    _BalanceRow(
                      name: memberNameWithMe(ledger, b.memberId),
                      detail: [
                        '已付 ${formatMoney(b.paid, c.currency, currencies)}',
                        '應付 ${formatMoney(b.owed, c.currency, currencies)}',
                        if (b.sent != 0)
                          '已還 ${formatMoney(b.sent, c.currency, currencies)}',
                        if (b.received != 0)
                          '收到 ${formatMoney(b.received, c.currency, currencies)}',
                      ].join(' · '),
                      net: b.net,
                      money: (n) => formatMoney(n, c.currency, currencies),
                    ),
              ],
            ),
          );
        }
      }
    } else {
      final target = ledger.settings.settlementCurrency;
      final missing = target != null
          ? settlement.missingRates
          : canWrite
          ? [
              for (final c in settlement.byCurrency)
                if (c.currency != ledger.settings.homeCurrency) c.currency,
            ]
          : const <String>[];
      if (missing.isNotEmpty) {
        children.add(
          intro(
            '還缺 ${missing.map((c) => currencyLabel(c, options)).join('、')} '
            '的匯率，補上後才能合併結算。',
            color: theme.colorScheme.error,
          ),
        );
      }
      if (target == null && !canWrite) {
        children.add(intro('這趟行程還沒設定合併結算。'));
      }
      if (canWrite) {
        children.add(
          _RatesForm(
            key: ValueKey('rates-${ledger.settings.version}-${target ?? ''}'),
            settings: ledger.settings,
            needed: [for (final c in settlement.byCurrency) c.currency],
            options: options,
          ),
        );
      }
      final combined = settlement.combined;
      if (combined != null) {
        children.add(
          _CurrencyCard(
            key: const ValueKey('settle-card-combined'),
            title: '合併成 ${currencyLabel(combined.currency, options)}',
            settled: combined.settled,
            transfers: [
              for (final t in combined.transfers)
                CurrencyTransfer(
                  currency: combined.currency,
                  fromId: t.fromId,
                  toId: t.toId,
                  amount: t.amount,
                ),
            ],
            ledger: ledger,
            currencies: currencies,
            onRepay: onRepay,
            children: [
              for (final b in combined.balances)
                if (b.net != 0)
                  _BalanceRow(
                    name: memberNameWithMe(ledger, b.memberId),
                    net: b.net,
                    money: (n) => formatMoney(n, combined.currency, currencies),
                  ),
            ],
          ),
        );
      }
    }
    if (ledger.repayments.isNotEmpty) {
      children.add(
        TpSettingsGroup(
          title: '還款紀錄',
          children: [
            TpGroupedSurface(
              children: [
                for (final r in ledger.repayments)
                  TpSettingsRow(
                    key: ValueKey('settle-repayment-${r.id}'),
                    title:
                        '${memberNameWithMe(ledger, r.fromId)} → '
                        '${memberNameWithMe(ledger, r.toId)}',
                    subtitle: [
                      dateLabel(r.date),
                      if (r.note != null && r.note!.isNotEmpty) r.note!,
                    ].join(' · '),
                    value: formatMoney(r.amount, r.currency, currencies),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: TpSpacing.s8),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-settlement-content'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

class _AllSettled extends StatelessWidget {
  const _AllSettled({required this.ledger});

  final ExpenseLedger ledger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('settle-all-settled'),
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s6,
        TpSpacing.s4,
        0,
      ),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.checkmark_seal_fill,
            size: 56,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: TpSpacing.s3),
          Text(
            '已結清',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: TpSpacing.s1),
          Text(
            '所有人的帳都還清了。之後補記支出，結算會再出現。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '${ledger.expenses.length} 筆支出 · ${ledger.repayments.length} 筆還款',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrencyCard extends StatelessWidget {
  const _CurrencyCard({
    super.key,
    required this.title,
    required this.settled,
    required this.children,
    required this.transfers,
    required this.ledger,
    required this.currencies,
    required this.onRepay,
  });

  final String title;
  final bool settled;
  final List<Widget> children;
  final List<CurrencyTransfer> transfers;
  final ExpenseLedger ledger;
  final List<Currency> currencies;
  final ValueChanged<CurrencyTransfer>? onRepay;

  @override
  Widget build(BuildContext context) {
    return TpSettingsGroup(
      title: settled ? '$title · 已結清' : title,
      children: [
        if (children.isNotEmpty) TpGroupedSurface(children: children),
        if (!settled) ...[
          const SizedBox(height: TpSpacing.s2),
          ExpenseTransferList(
            ledger: ledger,
            transfers: transfers,
            currencies: currencies,
            empty: '',
            onRepay: onRepay,
          ),
        ],
      ],
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({
    required this.name,
    required this.net,
    required this.money,
    this.detail,
  });

  final String name;
  final String? detail;
  final int net;
  final String Function(int) money;

  @override
  Widget build(BuildContext context) {
    return TpSettingsRow(
      title: name,
      subtitle: detail,
      value: net == 0 ? '0' : '${net > 0 ? '+' : ''}${money(net)}',
    );
  }
}

class _RatesForm extends ConsumerStatefulWidget {
  const _RatesForm({
    super.key,
    required this.settings,
    required this.needed,
    required this.options,
  });

  final ExpenseSettings settings;
  final List<String> needed;
  final List<CurrencyOption> options;

  @override
  ConsumerState<_RatesForm> createState() => _RatesFormState();
}

class _RatesFormState extends ConsumerState<_RatesForm> {
  late String _target =
      widget.settings.settlementCurrency ?? widget.settings.homeCurrency;
  final Map<String, TextEditingController> _rates = {};
  bool _saving = false;

  TextEditingController _controller(String code) => _rates.putIfAbsent(
    code,
    () => TextEditingController(text: widget.settings.rates[code] ?? ''),
  );

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _name(String code) =>
      widget.options.where((c) => c.code == code).firstOrNull?.name ?? code;

  List<String> get _needed => [
    for (final code in widget.needed)
      if (code != _target) code,
  ];

  List<String> get _invalid => [
    for (final code in _needed)
      if (_controller(code).text.trim().isNotEmpty &&
          !rateValid(_controller(code).text))
        code,
  ];

  Future<void> _save() async {
    setState(() => _saving = true);
    final settings = widget.settings;
    try {
      await ref
          .read(expenseRepositoryProvider)
          .updateSettings(
            settings.tripId,
            settlementRatesPatch(settings, _target, {
              ...settings.rates,
              for (final code in _needed) code: _controller(code).text,
            }),
          );
      ref.invalidate(expenseLedgerProvider(settings.tripId));
    } on Exception catch (error) {
      if (mounted) {
        final stale = error is ApiError && error.code == 'STALE_ENTRY';
        showAppError(
          context,
          stale ? '分帳設定已被其他人修改，請重新整理後再試。' : '目前無法儲存匯率，請連線後再試。',
          onRetry: stale ? null : () => unawaited(_save()),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = widget.settings;
    final codes = {...settings.travelCurrencies, settings.homeCurrency};
    final invalid = _invalid;
    return TpSettingsGroup(
      title: '匯率',
      children: [
        ExpensePopRow(
          title: '結算幣別',
          child: ExpensePopUpButton<String>(
            key: const ValueKey('settle-target-button'),
            tooltip: '結算幣別',
            value: _target,
            options: {
              for (final code in codes)
                code: currencyLabel(code, widget.options),
            },
            onChanged: (code) => setState(() => _target = code),
          ),
        ),
        for (final code in _needed)
          Padding(
            padding: EdgeInsets.fromLTRB(
              TpSpacing.s4,
              math.max(
                0,
                MediaQuery.textScalerOf(context).scale(TpSpacing.s3) -
                    TpSpacing.s3,
              ),
              TpSpacing.s4,
              0,
            ),
            child: TextField(
              key: ValueKey('settle-rate-$code'),
              controller: _controller(code),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '1 ${_name(code)} =',
                suffixText: _name(_target),
                border: InputBorder.none,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s4,
            vertical: TpSpacing.s3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (invalid.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: TpSpacing.s3),
                  child: Text(
                    '匯率要是大於 0 的數字，最多 8 位小數',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TpFilledButton(
                  key: const ValueKey('settle-rates-save'),
                  label: _saving ? '儲存中…' : '儲存匯率',
                  onPressed: invalid.isEmpty && !_saving ? _save : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
