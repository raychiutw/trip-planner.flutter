/// iPad 的帳本表格：一筆一列，欄位順序與 Web 相同。
///
/// 寬度依實際文字量測：放不下六欄先收起日期與分攤，四欄也放不下就改用 [fallback]
/// 的清單，所以不必左右捲動，也不會裁字。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/right_pane.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_tag.dart';
import 'expense_pane_link.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

const _gap = TpSpacing.s3;
const _numeric = [FontFeature.tabularFigures()];

/// 名稱欄至少留這麼多個字的寬度：六欄時、收起日期與分攤後。
const _nameCharacters = 7;
const _collapsedNameCharacters = 4;

class ExpenseLedgerTable extends ConsumerWidget {
  const ExpenseLedgerTable({
    super.key,
    required this.ledger,
    required this.expenses,
    required this.onOpen,
    required this.onEdit,
    required this.onCopy,
    required this.fallback,
  });

  final ExpenseLedger ledger;

  /// 依顯示順序排好的支出。
  final List<LedgerExpense> expenses;
  final ValueChanged<LedgerExpense> onOpen;
  final ValueChanged<LedgerExpense> onEdit;
  final ValueChanged<LedgerExpense> onCopy;
  final WidgetBuilder fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currencies = ref.watch(expenseCurrenciesProvider);
    final pending =
        ref.watch(ledgerPendingIdsProvider(ledger.tripId)).value ?? const {};
    final conflicted = ref.watch(ledgerConflictIdsProvider(ledger.tripId));
    final rows = [
      for (final expense in expenses)
        _RowText(
          ledger,
          expense,
          currencies,
          status: expenseSyncStatus(
            pending: pending.contains(expense.id),
            conflicted: conflicted.contains(expense.id),
          ),
        ),
    ];
    final pane = AppRightPaneScope.maybeOf(context)?.controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _Columns.fit(context, constraints.maxWidth, rows);
        if (columns == null) return fallback(context);
        return ListenableBuilder(
          listenable: pane ?? const AlwaysStoppedAnimation<void>(null),
          builder: (context, _) => TpFormSection(
            title: '帳本',
            fullWidthSeparators: true,
            children: [
              _Header(key: const ValueKey('expense-table-header'), columns),
              for (final row in rows)
                _Row(
                  key: ValueKey('expense-row-${row.expense.id}'),
                  ledger: ledger,
                  row: row,
                  columns: columns,
                  selected:
                      pane?.openId ==
                      expensePaneId(ledger.tripId, row.expense.id),
                  onOpen: () => onOpen(row.expense),
                  onEdit: () => onEdit(row.expense),
                  onCopy: () => onCopy(row.expense),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RowText {
  _RowText(
    ExpenseLedger ledger,
    this.expense,
    List<Currency> currencies, {
    required this.status,
  }) : date = dateLabel(expense.date),
       title = expenseTitle(expense),
       category = expense.category?.label,
       payer = memberNameWithMe(ledger, expense.payerId),
       split = splitSummary(expense),
       amount = formatMoney(expense.amount, expense.currency, currencies),
       share = switch (myShare(expense, ledger.myMemberId)) {
         0 => null,
         final share => formatMoney(share, expense.currency, currencies),
       },
       isMember = ledger.myMemberId != null;

  final LedgerExpense expense;
  final String date;
  final String title;
  final String? category;
  final String payer;
  final String split;
  final String amount;
  final String? share;
  final bool isMember;
  final String? status;

  String get shareCell => share ?? '—';

  String get sentence => [
    date,
    title,
    ?category,
    '$payer付 $amount',
    split,
    if (share != null) '你的份 $share' else if (isMember) '你沒有分攤',
    ?status,
  ].join('，');
}

TextStyle _cellStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!;

TextStyle _headerStyle(BuildContext context) => Theme.of(
  context,
).textTheme.titleSmall!.copyWith(color: Theme.of(context).colorScheme.primary);

/// 各欄寬度；名稱欄拿剩下的空間。日期與分攤是 null 時代表已收起。
class _Columns {
  const _Columns({
    this.date,
    required this.payer,
    this.split,
    required this.amount,
    required this.share,
  });

  final double? date;
  final double payer;
  final double? split;
  final double amount;
  final double share;

  static _Columns? fit(
    BuildContext context,
    double available,
    List<_RowText> rows,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context);
    final cell = _cellStyle(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    );
    double measure(String text, TextStyle style) {
      painter
        ..text = TextSpan(
          text: text,
          style: bold ? style.copyWith(fontWeight: FontWeight.bold) : style,
        )
        ..layout();
      return painter.width.ceilToDouble();
    }

    double widest(String header, Iterable<String> texts, TextStyle style) =>
        texts.toSet().fold(
          measure(header, _headerStyle(context)),
          (width, text) => math.max(width, measure(text, style)),
        );

    final numeric = cell.copyWith(fontFeatures: _numeric);
    final date = widest('日期', rows.map((r) => r.date), cell);
    final payer = math.min(
      widest('付款人', rows.map((r) => r.payer), cell),
      available * 0.25,
    );
    final split = widest('分攤', rows.map((r) => r.split), cell);
    final amount = widest('金額', rows.map((r) => r.amount), numeric);
    final share = widest('你的份', rows.map((r) => r.shareCell), numeric);
    painter.dispose();

    final fixed = payer + amount + share + TpSpacing.s4 * 2 + _gap * 3;
    final name = available - fixed;
    final character = scaler.scale(cell.fontSize!);
    if (name < character * _collapsedNameCharacters) return null;
    final all = name >= character * _nameCharacters + date + split + _gap * 2;
    return _Columns(
      date: all ? date : null,
      payer: payer,
      split: all ? split : null,
      amount: amount,
      share: share,
    );
  }

  Widget lay({
    required Widget date,
    required Widget name,
    required Widget payer,
    required Widget split,
    required Widget amount,
    required Widget share,
  }) {
    Widget end(double width, Widget child) => SizedBox(
      width: width,
      child: Align(alignment: AlignmentDirectional.centerEnd, child: child),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s2,
      ),
      child: Row(
        spacing: _gap,
        children: [
          if (this.date case final width?) SizedBox(width: width, child: date),
          Expanded(child: name),
          SizedBox(width: this.payer, child: payer),
          if (this.split case final width?)
            SizedBox(width: width, child: split),
          end(this.amount, amount),
          end(this.share, share),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.columns, {super.key});

  final _Columns columns;

  @override
  Widget build(BuildContext context) {
    final style = _headerStyle(context);
    Text label(String text) => Text(text, style: style);
    return ExcludeSemantics(
      child: ColoredBox(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: columns.lay(
          date: label('日期'),
          name: label('名稱'),
          payer: label('付款人'),
          split: label('分攤'),
          amount: label('金額'),
          share: label('你的份'),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.ledger,
    required this.row,
    required this.columns,
    required this.selected,
    required this.onOpen,
    required this.onEdit,
    required this.onCopy,
  });

  final ExpenseLedger ledger;
  final _RowText row;
  final _Columns columns;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = _cellStyle(
      context,
    ).copyWith(color: selected ? scheme.primary : scheme.onSurface);
    final numeric = style.copyWith(fontFeatures: _numeric);
    return ExpenseRowActions(
      ledger: ledger,
      expense: row.expense,
      onEdit: onEdit,
      onCopy: onCopy,
      builder: (context, menu) => Semantics(
        button: true,
        selected: selected,
        label: row.sentence,
        onTap: onOpen,
        excludeSemantics: true,
        child: Material(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerLow,
          child: InkWell(
            onTap: onOpen,
            child: Stack(
              children: [
                if (menu != null)
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    child: IgnorePointer(
                      child: ExcludeFocus(
                        child: menu(
                          triggerBuilder: (_, _) => const SizedBox.square(
                            dimension: TpSpacing.tapMin,
                          ),
                        ),
                      ),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: columns.lay(
                    date: Text(row.date, style: style),
                    name: _name(context, style),
                    payer: Text(row.payer, style: style),
                    split: Text(row.split, style: style),
                    amount: Text(row.amount, style: numeric),
                    share: Text(row.shareCell, style: numeric),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(BuildContext context, TextStyle style) => Wrap(
    spacing: TpSpacing.s2,
    runSpacing: TpSpacing.s1,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(row.title, style: style.copyWith(fontWeight: FontWeight.w600)),
      if (row.category case final category?)
        TpTag(label: category, tone: expenseCategoryTone(row.expense.category)),
      if (row.status case final status?)
        Text(
          status,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: selected
                ? style.color
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}
