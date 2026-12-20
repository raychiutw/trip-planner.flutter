/// 分帳首頁的「我的收支」與建議轉帳清單（結算畫面共用）。
library;

import 'package:flutter/material.dart';

import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settlement.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_filled_button.dart';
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
    return TpGroupedSurface(
      children: [
        for (final t in transfers)
          TpSettingsRow(
            key: ValueKey(
              'expense-transfer-${t.currency}-${t.fromId}-${t.toId}',
            ),
            title:
                '${memberNameWithMe(ledger, t.fromId)} → '
                '${memberNameWithMe(ledger, t.toId)}',
            subtitle: formatMoney(t.amount, t.currency, currencies),
            trailing: onRepay == null
                ? null
                : TpFilledButton(
                    key: ValueKey(
                      'expense-transfer-repay-'
                      '${t.currency}-${t.fromId}-${t.toId}',
                    ),
                    label: '記還款',
                    tonal: true,
                    onPressed: () => onRepay!(t),
                  ),
          ),
      ],
    );
  }
}

/// 首頁上方：成員看「我的收支」與跟自己有關的轉帳；不是帳本成員（viewer）看
/// 「這趟總花費」與全部建議轉帳。
class ExpenseHomeSummary extends StatelessWidget {
  const ExpenseHomeSummary({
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
    if (me == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpSettingsGroup(
            title: '這趟總花費',
            children: [
              _AmountSummaryCard(
                lines: [
                  for (final t in totalSpend(ledger))
                    _Line(
                      formatMoney(t.amount, t.currency, currencies),
                      big: true,
                    ),
                ],
              ),
            ],
          ),
          TpSettingsGroup(
            title: '建議轉帳',
            children: [
              ExpenseTransferList(
                ledger: ledger,
                transfers: transfersFor(settlement, null),
                currencies: currencies,
                empty: '目前沒有需要的轉帳。',
              ),
            ],
          ),
        ],
      );
    }
    final position = myPosition(settlement, me);
    final open = [
      for (final p in position.byCurrency)
        if (p.amount != 0) p,
    ];
    final combined = position.combined;
    final notes = [
      if (position.byCurrency.length > 1) '各幣別分開計算',
      if (combined != null && position.byCurrency.length > 1)
        '合併約${_direction(combined.amount)} '
            '${formatMoney(combined.amount.abs(), combined.currency, currencies)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpSettingsGroup(
          title: '我的收支',
          children: [
            _AmountSummaryCard(
              key: const ValueKey('expense-position'),
              lines: open.isEmpty
                  ? const [_Line('已結清', big: true)]
                  : [
                      const _Line('你目前', secondary: true),
                      for (final p in open)
                        _Line(
                          '${_direction(p.amount)} '
                          '${formatMoney(p.amount.abs(), p.currency, currencies)}',
                          big: true,
                        ),
                      if (notes.isNotEmpty)
                        _Line(notes.join(' · '), secondary: true),
                    ],
            ),
          ],
        ),
        TpSettingsGroup(
          title: '跟你有關的轉帳',
          children: [
            ExpenseTransferList(
              ledger: ledger,
              transfers: transfersFor(settlement, me),
              currencies: currencies,
              empty: '沒有跟你有關的轉帳。',
              onRepay: onRepay,
            ),
          ],
        ),
      ],
    );
  }

  static String _direction(int net) => net > 0
      ? '應收'
      : net < 0
      ? '應付'
      : '';
}

class _Line {
  const _Line(this.text, {this.big = false, this.secondary = false});

  final String text;
  final bool big;
  final bool secondary;
}

class _AmountSummaryCard extends StatelessWidget {
  const _AmountSummaryCard({super.key, required this.lines});

  final List<_Line> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpGroupedSurface(
      children: [
        Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in lines)
                  Text(
                    line.text,
                    style: line.big
                        ? theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )
                        : theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
