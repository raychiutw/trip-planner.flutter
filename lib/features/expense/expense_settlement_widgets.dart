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
import '../../ui/tp_settings_group.dart';

String memberNameWithMe(ExpenseLedger ledger, String id) =>
    '${memberName(ledger, id)}${id == ledger.myMemberId ? '（你）' : ''}';

/// 建議轉帳；給了 [onRepay] 時每筆有「記還款」（viewer 不給）。
class ExpenseTransferList extends StatelessWidget {
  const ExpenseTransferList({
    super.key,
    required this.ledger,
    required this.transfers,
    required this.currencies,
    required this.empty,
    this.onRepay,
  });

  final ExpenseLedger ledger;
  final List<CurrencyTransfer> transfers;
  final List<Currency> currencies;
  final String empty;
  final ValueChanged<CurrencyTransfer>? onRepay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (transfers.isEmpty) {
      return TpGroupedSurface(
        children: [
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                empty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      );
    }
    final large = isLargeTextScale(context);
    return TpGroupedSurface(
      children: [for (final t in transfers) _transferRow(t, large: large)],
    );
  }

  Widget _transferRow(CurrencyTransfer t, {required bool large}) {
    final id = '${t.currency}-${t.fromId}-${t.toId}';
    final repay = onRepay == null
        ? null
        : TpButton(
            key: ValueKey('expense-transfer-repay-$id'),
            label: '記還款',
            role: TpButtonRole.secondary,
            onPressed: () => onRepay!(t),
          );
    final row = TpSettingsRow(
      key: ValueKey('expense-transfer-$id'),
      title:
          '${memberNameWithMe(ledger, t.fromId)} → '
          '${memberNameWithMe(ledger, t.toId)}',
      subtitle: formatMoney(t.amount, t.currency, currencies),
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

/// 首頁的建議轉帳：成員看跟自己有關的，不是帳本成員（viewer）看全部。
class ExpenseSuggestedTransfers extends StatelessWidget {
  const ExpenseSuggestedTransfers({
    super.key,
    required this.ledger,
    required this.currencies,
    required this.me,
    this.onRepay,
  });

  final ExpenseLedger ledger;
  final List<Currency> currencies;

  /// 我的成員 id；null 時是 viewer 的呈現。
  final String? me;
  final ValueChanged<CurrencyTransfer>? onRepay;

  @override
  Widget build(BuildContext context) {
    final settlement = ledgerSettlement(ledger, currencies);
    final me = this.me;
    return TpSettingsGroup(
      title: me == null ? '建議轉帳' : '跟你有關的轉帳',
      children: [
        ExpenseTransferList(
          ledger: ledger,
          transfers: transfersFor(settlement, me),
          currencies: currencies,
          empty: me == null ? '目前沒有需要的轉帳。' : '沒有跟你有關的轉帳。',
          onRepay: me == null ? null : onRepay,
        ),
      ],
    );
  }
}

/// 分帳首頁最上方的結算 hero：成員看應收應付、我付了與我的份；viewer 看總支出。
class ExpenseHero extends StatelessWidget {
  const ExpenseHero({
    super.key,
    required this.ledger,
    required this.currencies,
    required this.me,
  });

  final ExpenseLedger ledger;
  final List<Currency> currencies;
  final String? me;

  @override
  Widget build(BuildContext context) {
    String money(int amount, String code) =>
        formatMoney(amount, code, currencies);
    final me = this.me;
    final totals = totalSpend(ledger);
    final totalText = [
      for (final t in totals) money(t.amount, t.currency),
    ].join(' + ');
    final empty = ledger.expenses.isEmpty && ledger.repayments.isEmpty;
    final counts = [
      '${ledger.members.length} 人',
      '${ledger.expenses.length} 筆',
    ];
    if (me == null) {
      return TpBrandHero(
        key: const ValueKey('expense-hero'),
        eyebrow: '結算',
        eyebrowIcon: CupertinoIcons.arrow_right_arrow_left_circle_fill,
        title: totals.isEmpty ? '還沒有要結算的帳' : '總支出 $totalText',
        subtitle: counts.join(' · '),
      );
    }
    final position = myPosition(ledgerSettlement(ledger, currencies), me);
    final open = [
      for (final p in position.byCurrency)
        if (p.amount != 0) p,
    ];
    final multi = position.byCurrency.length > 1;
    final combined = position.combined;
    final title = empty
        ? '還沒有要結算的帳'
        : open.isEmpty
        ? '已結清'
        : '你${[for (final p in open) '${_direction(p.amount)} ${money(p.amount.abs(), p.currency)}'].join('、')}';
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
