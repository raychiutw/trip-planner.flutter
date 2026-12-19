// PROTOTYPE（#1828）：分帳 tab 首頁的三個變體。丟棄式程式碼。
// ignore_for_file: public_member_api_docs

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../theme/tokens.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_glass_surface.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_more_menu.dart';
import '../../../ui/tp_root_scaffold.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../../ui/tp_settings_group.dart';
import '../../../ui/tp_state_view.dart';
import '../../../ui/swipe_to_delete.dart';
import 'proto_data.dart';
import 'proto_forms.dart';
import 'proto_main.dart';
import 'proto_other.dart';

bool get isViewer =>
    proto.scene == Scene.home && proto.stateOf(Scene.home) == 3;
bool get isEmptyLedger => proto.stateOf(Scene.home) == 1;
bool get noTrips => proto.stateOf(Scene.home) == 2;

class ExpenseHome extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  ExpenseHome({super.key});

  @override
  Widget build(BuildContext context) {
    if (noTrips) {
      return TpRootScaffold(
        header: const TpRootHeaderConfig(title: Text('分帳')),
        body: TpStateView(
          kind: TpStateKind.empty,
          title: '先建立行程',
          message: '分帳跟著行程走。建立行程、邀請旅伴後，就能在這裡記下誰先付了錢。',
          actionLabel: '新增行程',
          onAction: () => proto.go(Scene.tripForm),
        ),
      );
    }
    final variant = proto.variantOf(Scene.home);
    return TpRootScaffold(
      header: TpRootHeaderConfig(
        title: const TripSwitcherTitle(),
        actions: [
          if (!isViewer)
            TpToolbarGlassButton(
              tooltip: '記一筆支出',
              onPressed: () => openExpenseForm(context),
              child: Icon(
                CupertinoIcons.add,
                size: 22,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          TpMoreMenuButton<String>(
            tooltip: '更多',
            onSelected: (v) => _onMore(context, v),
            items: [
              if (!isViewer)
                const TpActionItem(
                  value: 'repay',
                  label: '記一筆還款',
                  icon: CupertinoIcons.arrow_right_arrow_left,
                ),
              const TpActionItem(
                value: 'settle',
                label: '結算',
                icon: CupertinoIcons.equal_circle,
              ),
              const TpActionItem(
                value: 'members',
                label: '分帳成員',
                icon: CupertinoIcons.person_2,
              ),
              const TpActionItem(
                value: 'settings',
                label: '幣別與匯率',
                icon: CupertinoIcons.money_yen_circle,
              ),
            ],
          ),
        ],
      ),
      body: switch (variant) {
        0 => _VariantA(), // ignore: prefer_const_constructors
        1 => _VariantB(), // ignore: prefer_const_constructors
        _ => _VariantC(), // ignore: prefer_const_constructors
      },
    );
  }

  void _onMore(BuildContext context, String v) {
    switch (v) {
      case 'repay':
        openRepaymentForm(context);
      case 'settle':
        pushPage(context, const SettlementPage());
      case 'members':
        pushPage(context, const MembersPage());
      case 'settings':
        pushPage(context, const ExpenseSettingsPage());
    }
  }
}

void pushPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));

class TripSwitcherTitle extends StatelessWidget {
  const TripSwitcherTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Flexible(
          child: Text('關西賞櫻 5 天', overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 4),
        Icon(
          CupertinoIcons.chevron_down,
          size: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }
}

// ───────────── 共用小元件 ─────────────

class Avatar extends StatelessWidget {
  const Avatar(this.m, {super.key, this.size = 32});
  final Member m;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: m.linked ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        border: m.linked ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: MediaQuery.withNoTextScaling(
        child: Text(
          m.initial,
          style: TextStyle(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w600,
            color: m.linked ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

IconData categoryIcon(Category c) => switch (c) {
  Category.food => CupertinoIcons.cart_fill,
  Category.transport => CupertinoIcons.tram_fill,
  Category.lodging => CupertinoIcons.bed_double_fill,
  Category.ticket => CupertinoIcons.tickets_fill,
  Category.shopping => CupertinoIcons.bag_fill,
  Category.other => CupertinoIcons.ellipsis_circle_fill,
};

class ExpenseRow extends StatelessWidget {
  const ExpenseRow(this.e, {super.key, this.showMyShare = false});
  final Expense e;
  final bool showMyShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payer = memberById(e.payer);
    final myShare = e.participants.contains('m1')
        ? e.amount ~/ e.participants.length
        : 0;
    final mine = e.payer == 'm1';
    final row = InkWell(
      onTap: () => pushPage(context, const ExpenseDetailPage()),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: TpSpacing.s3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TpRadius.md),
              ),
              child: Icon(
                categoryIcon(e.category),
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: TpSpacing.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(e.title, style: theme.textTheme.bodyLarge),
                      ),
                      if (e.bot) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.smart_toy_outlined,
                            size: 14, color: theme.colorScheme.onSurfaceVariant),
                      ],
                    ],
                  ),
                  Text(
                    '${payer.name}付 · ${e.participants.length} 人${e.mode == SplitMode.equal ? '均分' : splitModeLabels[e.mode]}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: TpSpacing.s2),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmt(e.cur, e.amount),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (showMyShare)
                  Text(
                    mine
                        ? '你借出 ${fmt(e.cur, e.amount - myShare)}'
                        : myShare > 0
                        ? '你的份 ${fmt(e.cur, myShare)}'
                        : '沒有你',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: mine
                          ? TpSystemColorsLight.success
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (isViewer) return row;
    // HIG：清單列左滑出現刪除；長按出現情境選單。
    return SwipeToDelete(
      dismissKey: ValueKey(e.title),
      onDelete: () async {},
      child: CupertinoContextMenu.builder(
        actions: [
          CupertinoContextMenuAction(
            trailingIcon: CupertinoIcons.pencil,
            onPressed: () => Navigator.pop(context),
            child: const Text('編輯'),
          ),
          CupertinoContextMenuAction(
            trailingIcon: CupertinoIcons.doc_on_doc,
            onPressed: () => Navigator.pop(context),
            child: const Text('複製一筆'),
          ),
          CupertinoContextMenuAction(
            isDestructiveAction: true,
            trailingIcon: CupertinoIcons.delete,
            onPressed: () => Navigator.pop(context),
            child: const Text('刪除'),
          ),
        ],
        builder: (context, _) => Material(color: Colors.transparent, child: row),
      ),
    );
  }
}

List<Widget> viewerTotals(BuildContext context) {
  final theme = Theme.of(context);
  final totals = <Cur, int>{};
  for (final e in sampleExpenses) {
    totals[e.cur] = (totals[e.cur] ?? 0) + e.amount;
  }
  return [
    Text('這趟總花費',
        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    const SizedBox(height: TpSpacing.s2),
    for (final t in totals.entries)
      Text(fmt(t.key, t.value),
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: TpSpacing.s2),
    Text('${sampleExpenses.length} 筆支出 · ${members.length} 位成員',
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
  ];
}

class TransferRow extends StatelessWidget {
  const TransferRow(this.t, {super.key, this.compact = false});
  final Transfer t;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = memberById(t.from);
    final to = memberById(t.to);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s2,
      ),
      child: Row(
        children: [
          Avatar(from, size: 32),
          const SizedBox(width: TpSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${from.name} → ${to.name}',
                    style: theme.textTheme.bodyMedium),
                Text(
                  fmt(t.cur, t.amount),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (!isViewer)
            TextButton(
              onPressed: () => openRepaymentForm(context, prefill: t),
              child: const Text('記還款'),
            ),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s5,
        TpSpacing.s2,
        TpSpacing.s2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

List<Widget> expenseListByDate({bool showMyShare = false}) {
  final byDate = <DateTime, List<Expense>>{};
  for (final e in sampleExpenses) {
    byDate.putIfAbsent(e.date, () => []).add(e);
  }
  final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in dates) ...[
      Builder(
        builder: (context) => Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s3,
            TpSpacing.s4,
            TpSpacing.s1,
          ),
          child: Text(
            dateLabel(d),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
        child: TpGroupedSurface(
          children: [
            for (final e in byDate[d]!) ExpenseRow(e, showMyShare: showMyShare),
          ],
        ),
      ),
    ],
  ];
}

Widget viewerBanner() => const Padding(
  padding: EdgeInsets.fromLTRB(TpSpacing.s4, 0, TpSpacing.s4, TpSpacing.s2),
  child: InfoNote( '你是這趟行程的檢視者：看得到帳與結算，但不能新增或修改。'),
);

Widget emptyLedger(BuildContext context) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.all(TpSpacing.s4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpGroupedSurface(
          children: [
            Padding(
              padding: const EdgeInsets.all(TpSpacing.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('旅行幣別', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Text('依目的地建議：日圓（JPY）', style: theme.textTheme.bodyLarge),
                  Text('本國幣別：新台幣（TWD）',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      )),
                  const SizedBox(height: TpSpacing.s3),
                  Row(
                    children: [
                      TpFilledButton(label: '確認', onPressed: () {}),
                      const SizedBox(width: TpSpacing.s2),
                      TextButton(
                        onPressed: () =>
                            pushPage(context, const ExpenseSettingsPage()),
                        child: const Text('調整'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s8),
        Icon(CupertinoIcons.doc_text, size: 44,
            color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: TpSpacing.s3),
        Text('還沒有支出', textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium),
        const SizedBox(height: TpSpacing.s1),
        Text(
          '誰先付了錢，就記一筆。已自動帶入行程的 4 位成員。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: TpSpacing.s4),
        Center(
          child: TpFilledButton(
            label: '記第一筆支出',
            onPressed: () => openExpenseForm(context),
          ),
        ),
      ],
    ),
  );
}

Map<Cur, List<Transfer>> currentTransfers() {
  final net = netByCurrency(sampleExpenses, sampleRepayments);
  return {for (final e in net.entries) e.key: simplify(e.key, e.value)};
}

// ───────────── 變體 A：結算優先 ─────────────

class _VariantA extends StatefulWidget {
  const _VariantA();

  @override
  State<_VariantA> createState() => _VariantAState();
}

class _VariantAState extends State<_VariantA> {
  bool merged = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isEmptyLedger) {
      return TpRootScrollView(
        slivers: [SliverToBoxAdapter(child: emptyLedger(context))],
      );
    }
    final transfers = currentTransfers();
    final mergedTransfers = simplify(
      curTWD,
      mergedNet(netByCurrency(sampleExpenses, sampleRepayments)),
    );
    return TpRootScrollView(
      slivers: [
        SliverList.list(
          children: [
            if (isViewer) viewerBanner(),
            SectionTitle(
              '結算',
              trailing: TextButton(
                onPressed: () => pushPage(context, const SettlementPage()),
                child: const Text('明細'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TpSegmentedControl<bool>(
                value: merged,
                options: const {false: '各幣別分開', true: '合併成台幣'},
                onChanged: (v) => setState(() => merged = v),
              ),
            ),
            const SizedBox(height: TpSpacing.s2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TpGroupedSurface(
                children: merged
                    ? [
                        for (final t in mergedTransfers) TransferRow(t),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                          child: Text(
                            '匯率 1 JPY = 0.21 TWD（行程上的約定匯率）',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ]
                    : [
                        for (final entry in transfers.entries) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            child: Text(
                              '${entry.key.name}（${entry.key.code}）',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          for (final t in entry.value) TransferRow(t),
                        ],
                      ],
              ),
            ),
            SectionTitle(
              '支出',
              trailing: Text(
                '${sampleExpenses.length} 筆',
                style: theme.textTheme.bodySmall,
              ),
            ),
            ...expenseListByDate(),
            const SizedBox(height: TpSpacing.s4),
          ],
        ),
      ],
    );
  }
}

// ───────────── 變體 B：分段切換（支出／結算／成員） ─────────────

class _VariantB extends StatefulWidget {
  const _VariantB();

  @override
  State<_VariantB> createState() => _VariantBState();
}

class _VariantBState extends State<_VariantB> {
  int seg = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalJpy = sampleExpenses
        .where((e) => e.cur == curJPY)
        .fold(0, (a, e) => a + e.amount);
    final totalTwd = sampleExpenses
        .where((e) => e.cur == curTWD)
        .fold(0, (a, e) => a + e.amount);
    return TpRootScrollView(
      slivers: [
        SliverList.list(
          children: [
            if (isViewer) viewerBanner(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TpSegmentedControl<int>(
                value: seg,
                options: const {0: '支出', 1: '結算', 2: '成員'},
                onChanged: (v) => setState(() => seg = v),
              ),
            ),
            if (isEmptyLedger && seg == 0)
              emptyLedger(context)
            else if (seg == 0) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  '總花費 ${fmt(curJPY, totalJpy)} ＋ ${fmt(curTWD, totalTwd)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ...expenseListByDate(),
            ] else if (seg == 1)
              SettlementBody(embedded: true)
            else
              MembersBody(),
            const SizedBox(height: TpSpacing.s4),
          ],
        ),
      ],
    );
  }
}

// ───────────── 變體 C：我的收支（個人餘額 hero＋混合帳本） ─────────────

class _VariantC extends StatelessWidget {
  const _VariantC();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isEmptyLedger) {
      return TpRootScrollView(
        slivers: [SliverToBoxAdapter(child: emptyLedger(context))],
      );
    }
    final net = netByCurrency(sampleExpenses, sampleRepayments);
    final transfers = currentTransfers();
    final mine = [
      for (final l in transfers.values)
        for (final t in l)
          if (isViewer || t.from == 'm1' || t.to == 'm1') t,
    ];
    return TpRootScrollView(
      slivers: [
        SliverList.list(
          children: [
            if (isViewer) viewerBanner(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TpGroupedSurface(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(TpSpacing.s4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isViewer) ...viewerTotals(context) else ...[
                        Text(
                          '你目前',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: TpSpacing.s2),
                        for (final entry in net.entries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.end,
                              spacing: 8,
                              runSpacing: 0,
                              children: [
                                Text(
                                  (entry.value['m1'] ?? 0) >= 0 ? '應收' : '應付',
                                  style: theme.textTheme.bodyLarge,
                                ),
                                FittedBox(fit: BoxFit.scaleDown, child: Text(
                                  fmt(entry.key, (entry.value['m1'] ?? 0).abs()),
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: (entry.value['m1'] ?? 0) >= 0
                                        ? const Color(0xFF248A3D)
                                        : theme.colorScheme.error,
                                  ),
                                )),
                              ],
                            ),
                          ),
                        const SizedBox(height: TpSpacing.s2),
                        Text(
                          '各幣別分開計算 · 合併成台幣約 +${fmt(curTWD, ((net[curJPY]?['m1'] ?? 0) * jpyToTwd).round() + (net[curTWD]?['m1'] ?? 0))}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionTitle(
              isViewer ? '建議的轉帳' : '跟你有關的轉帳',
              trailing: TextButton(
                onPressed: () => pushPage(context, const SettlementPage()),
                child: const Text('全部結算'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TpGroupedSurface(
                children: [for (final t in mine) TransferRow(t)],
              ),
            ),
            const SectionTitle('帳本'),
            ...expenseListByDate(showMyShare: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                '還款',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: TpGroupedSurface(
                children: [
                  for (final r in sampleRepayments)
                    TpSettingsRow(
                      leading: const Icon(
                        CupertinoIcons.arrow_right_arrow_left_circle,
                      ),
                      title:
                          '${memberById(r.from).name} 還給 ${memberById(r.to).name}',
                      subtitle: dateLabel(r.date),
                      value: fmt(r.cur, r.amount),
                    ),
                ],
              ),
            ),
            const SizedBox(height: TpSpacing.s4),
          ],
        ),
      ],
    );
  }
}


/// 中性的說明卡（不是錯誤）。
class InfoNote extends StatelessWidget {
  const InfoNote(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.info_circle, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
