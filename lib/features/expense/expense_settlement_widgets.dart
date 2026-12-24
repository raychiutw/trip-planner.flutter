/// 分帳首頁的結算 hero 與建議轉帳清單（結算畫面共用）。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settlement.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_button.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_settings_group.dart';

/// 建議轉帳；[me] 有值時每筆寫成「付給小美」「小美付給你」，否則是「阿明 → 小美」。
/// 給了 [onRepay] 時每筆有「記還款」（檢視成員不給）。
class ExpenseTransferSection extends StatelessWidget {
  const ExpenseTransferSection({
    super.key,
    required this.title,
    required this.ledger,
    required this.transfers,
    required this.currencies,
    this.me,
    this.onRepay,
  });

  final String title;
  final ExpenseLedger ledger;
  final List<CurrencyTransfer> transfers;
  final List<Currency> currencies;
  final String? me;
  final ValueChanged<CurrencyTransfer>? onRepay;

  @override
  Widget build(BuildContext context) => TpFormSection(
    title: title,
    children: [
      if (transfers.isEmpty)
        TpFormRow(
          label: '目前沒有需要的轉帳',
          trailing: Icon(
            CupertinoIcons.checkmark,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      for (final t in transfers)
        _transferRow(t, large: isLargeTextScale(context)),
    ],
  );

  String _label(CurrencyTransfer t) => me == null
      ? '${memberNameWithMe(ledger, t.fromId)} → '
            '${memberNameWithMe(ledger, t.toId)}'
      : t.fromId == me
      ? '付給${memberName(ledger, t.toId)}'
      : '${memberName(ledger, t.fromId)}付給你';

  Widget _transferRow(CurrencyTransfer t, {required bool large}) {
    final id = '${t.currency}-${t.fromId}-${t.toId}';
    final money = formatMoney(t.amount, t.currency, currencies);
    final repay = onRepay == null
        ? null
        : Semantics(
            hint: '${_label(t)} $money',
            child: TpButton(
              key: ValueKey('expense-transfer-repay-$id'),
              label: '記還款',
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
              onPressed: () => onRepay!(t),
            ),
          );
    final row = TpSettingsRow(
      key: ValueKey('expense-transfer-$id'),
      leading: me == null || large
          ? null
          : _TransferPair(
              from: memberName(ledger, t.fromId),
              to: memberName(ledger, t.toId),
            ),
      title: _label(t),
      subtitle: money,
      fitSubtitleAmount: true,
      trailing: large ? null : repay,
    );
    if (!large || repay == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            0,
            TpSpacing.s4,
            TpSpacing.s3,
          ),
          child: repay,
        ),
      ],
    );
  }
}

/// 付錢與收錢兩位的名字頭像。
class _TransferPair extends StatelessWidget {
  const _TransferPair({required this.from, required this.to});

  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget avatar(String name) => Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
      child: Text(
        name.characters.firstOrNull ?? '?',
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
      ),
    );
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          avatar(from),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s2),
            child: Icon(
              CupertinoIcons.chevron_forward,
              size: 12,
              color: scheme.primary,
            ),
          ),
          avatar(to),
        ],
      ),
    );
  }
}

/// 結算 hero 的標題：分帳成員看自己應收應付，不是成員的人看總支出。
String settlementTitle(
  ExpenseLedger ledger,
  Settlement settlement,
  List<Currency> currencies,
) {
  final me = ledger.myMemberId;
  String money(CurrencyAmount a) =>
      formatMoney(a.amount.abs(), a.currency, currencies);
  if (me == null) {
    final totals = totalSpend(ledger);
    return totals.isEmpty ? '還沒有要結算的帳' : '總支出 ${totals.map(money).join(' + ')}';
  }
  if (ledger.expenses.isEmpty && ledger.repayments.isEmpty) return '還沒有要結算的帳';
  final open = [
    for (final p in myPosition(settlement, me).byCurrency)
      if (p.amount != 0) '${p.amount > 0 ? '應收' : '應付'} ${money(p)}',
  ];
  return open.isEmpty ? '已結清' : '你${open.join('、')}';
}

/// 分帳首頁最上方的結算 hero：分帳成員看應收應付、我付了與我的份；其他人看總支出。
class ExpenseHero extends StatelessWidget {
  const ExpenseHero({
    super.key,
    required this.ledger,
    required this.currencies,
  });

  final ExpenseLedger ledger;
  final List<Currency> currencies;

  @override
  Widget build(BuildContext context) {
    String money(int amount, String code) =>
        formatMoney(amount, code, currencies);
    final me = ledger.myMemberId;
    final settlement = ledgerSettlement(ledger, currencies);
    final title = settlementTitle(ledger, settlement, currencies);
    final totals = totalSpend(ledger);
    final totalText = [
      for (final t in totals) money(t.amount, t.currency),
    ].join(' + ');
    final counts = [
      '${visibleMembers(ledger).length} 人',
      '${ledger.expenses.length} 筆',
    ];
    if (me == null) {
      return TpBrandHero(
        key: const ValueKey('expense-hero'),
        eyebrow: '結算',
        eyebrowIcon: CupertinoIcons.arrow_right_arrow_left_circle_fill,
        title: title,
        subtitle: [
          ...counts,
          if (!canWriteLedger(ledger)) '你可以查看，但不能記帳',
        ].join(' · '),
      );
    }
    final position = myPosition(settlement, me);
    final multi = position.byCurrency.length > 1;
    final combined = position.combined;
    final subtitle = [
      ...counts,
      if (totals.isNotEmpty) '總支出 $totalText',
      if (multi) '各幣別分開計算',
      if (combined != null && multi)
        '合併約${_direction(combined.amount)} '
            '${money(combined.amount.abs(), combined.currency)}',
    ].join(' · ');
    final spending = mySpending(ledger, me);
    final fallback =
        spending.firstOrNull?.currency ??
        ledger.settings.travelCurrencies.firstOrNull ??
        ledger.settings.homeCurrency;
    String sum(int Function(MySpending) pick) {
      final parts = [
        for (final s in spending)
          if (pick(s) != 0) money(pick(s), s.currency),
      ];
      return parts.isEmpty ? money(0, fallback) : parts.join(' + ');
    }

    return TpBrandHero(
      key: const ValueKey('expense-hero'),
      eyebrow: '結算',
      eyebrowIcon: CupertinoIcons.arrow_right_arrow_left_circle_fill,
      title: title,
      subtitle: subtitle,
      stackStatsAtLargeText: true,
      stats: [
        TpBrandHeroStat(label: '我付了', value: sum((s) => s.paid)),
        TpBrandHeroStat(label: '我的份', value: sum((s) => s.share)),
      ],
    );
  }

  static String _direction(int net) => net > 0
      ? '應收'
      : net < 0
      ? '應付'
      : '';
}
