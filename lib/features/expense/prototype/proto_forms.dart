// PROTOTYPE（#1828）：記支出、還款兩張表單。丟棄式程式碼。
// ignore_for_file: public_member_api_docs

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../app/adaptive.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_more_menu.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_selection_circle.dart';
import '../../../ui/tp_settings_group.dart';
import 'proto_data.dart';
import 'proto_home.dart';
import 'proto_main.dart';

Future<void> openExpenseForm(BuildContext context) async {
  if (proto.variantOf(Scene.addExpense) == 1) {
    await Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const _ExpenseStepPage()),
    );
    return;
  }
  final controller = AppSheetFormController();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    controller.attach(() async => true);
    controller.update(dirty: true, canSubmit: true);
  });
  await showAppFormSheet(
    context,
    title: '新增支出',
    submitLabel: '加入',
    controller: controller,
    builder: (_) => ListenableBuilder(
      listenable: proto,
      builder: (_, _) => _ExpenseFormBody(),
    ),
  );
}

SplitMode get _mode => SplitMode.values[proto.stateOf(Scene.addExpense)];

class _ExpenseFormBody extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _ExpenseFormBody();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      controller: protoScroll(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        const _AmountField(),
        const SizedBox(height: TpSpacing.s3),
        TpGroupedSurface(
          children: [
            const TpSettingsRow(title: '名稱', value: '一蘭拉麵'),
            PopRow(title: '付款人', child: PopUpButton(
                value: '阿明（你）',
                options: [for (final m in members) m.me ? '${m.name}（你）' : m.name],
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s5),
        ModeChips(),
        const SizedBox(height: TpSpacing.s2),
        SplitEditor(),
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            const PopRow(title: '日期', child: CompactDate('2026年3月12日')),
            PopRow(title: '分類', child: PopUpButton(
                value: categoryLabels[Category.food]!,
                options: [for (final c in Category.values) categoryLabels[c]!],
              ),
            ),
            const TpSettingsRow(title: '備註', value: '選填'),
          ],
        ),
      ],
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    return TpGroupedSurface(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Flex(
            mainAxisSize: MainAxisSize.min,
            direction: large ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              amountSlot(large,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('金額',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        )),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '¥4,800',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _CurrencyButton(cur: curJPY),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Text(
            '日圓只能輸入整數',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

Widget amountSlot(bool large, {required Widget child}) =>
    large ? child : Expanded(child: child);

class _CurrencyButton extends StatelessWidget {
  const _CurrencyButton({required this.cur});
  final Cur cur;

  @override
  Widget build(BuildContext context) => PopUpButton(
    value: cur.code,
    options: [for (final c in [curJPY, curTWD]) c.code],
    labels: {for (final c in [curJPY, curTWD]) c.code: '${c.name} ${c.code}'},
  );
}

/// HIG 彈出式按鈕：目前值＋上下箭頭，點開是錨定選單、目前值打勾。
class PopUpButton extends StatelessWidget {
  const PopUpButton({super.key, required this.value, required this.options, this.labels});
  final String value;
  final List<String> options;
  final Map<String, String>? labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpMoreMenuButton<String>(
      tooltip: value,
      onSelected: (_) {},
      items: [
        for (final o in options)
          TpActionItem(value: o, label: labels?[o] ?? o, selected: o == value),
      ],
      triggerBuilder: (context, onPressed) => InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(TpRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(value,
                      style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary)),
                ),
                const SizedBox(width: 4),
                Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 標題＋右側控制的清單列；大字級時改成上下排，控制靠左（HIG：大字級時橫排放不下就換行）。
class PopRow extends StatelessWidget {
  const PopRow({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!isLargeTextScale(context)) {
      return TpSettingsRow(title: title, trailing: child);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(title, style: theme.textTheme.bodyLarge), child],
      ),
    );
  }
}

/// HIG 精簡日期選擇器：灰底圓角的日期，點開是日曆。
class CompactDate extends StatelessWidget {
  const CompactDate(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.sm),
      ),
      child: Text(text, style: theme.textTheme.bodyLarge),
    );
  }
}

/// 四種分攤方式＋每人金額預覽。
class SplitEditor extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  SplitEditor({super.key});

  static const _rows = ['m1', 'm2', 'm3', 'm4', 'm5'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = _mode;
    const total = 4800;
    // 每種方式的示範值。
    final included = {
      SplitMode.equal: {'m1', 'm2', 'm3', 'm4'},
      SplitMode.exact: {'m1', 'm2', 'm3', 'm4'},
      SplitMode.percent: {'m1', 'm2', 'm3', 'm4'},
      SplitMode.shares: {'m1', 'm2', 'm3', 'm4', 'm5'},
    }[mode]!;
    final input = <String, String>{
      if (mode == SplitMode.exact) ...{
        'm1': '1,500',
        'm2': '1,200',
        'm3': '1,300',
        'm4': '500',
      },
      if (mode == SplitMode.percent) ...{
        'm1': '40',
        'm2': '20',
        'm3': '20',
        'm4': '20',
      },
      if (mode == SplitMode.shares) ...{
        'm1': '2',
        'm2': '1',
        'm3': '1',
        'm4': '1',
        'm5': '1',
      },
    };
    int amountOf(String id) {
      if (!included.contains(id)) return 0;
      switch (mode) {
        case SplitMode.equal:
          return id == 'm1' ? 1200 : 1200;
        case SplitMode.exact:
          return int.parse(input[id]!.replaceAll(',', ''));
        case SplitMode.percent:
          return total * int.parse(input[id]!) ~/ 100;
        case SplitMode.shares:
          return total * int.parse(input[id]!) ~/ 6;
      }
    }

    final sum = _rows.fold(0, (a, id) => a + amountOf(id));
    final ok = sum == total;
    final footer = switch (mode) {
      SplitMode.equal => '4 人均分，每人 ¥1,200',
      SplitMode.exact => ok ? '合計 ¥4,800 ✓' : '還差 ${fmt(curJPY, total - sum)} 未分配',
      SplitMode.percent => '合計 100% ✓',
      SplitMode.shares => '共 6 份，每份 ¥800',
    };
    return TpGroupedSurface(
      children: [
        for (final id in _rows)
          _SplitRow(
            m: memberById(id),
            included: included.contains(id),
            mode: mode,
            input: input[id],
            amount: amountOf(id),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              Icon(
                ok ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.exclamationmark_circle_fill,
                size: 16,
                color: ok ? const Color(0xFF248A3D) : theme.colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  footer,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: ok ? null : theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SplitRow extends StatelessWidget {
  const _SplitRow({
    required this.m,
    required this.included,
    required this.mode,
    required this.input,
    required this.amount,
  });

  final Member m;
  final bool included;
  final SplitMode mode;
  final String? input;
  final int amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final control = switch (mode) {
      SplitMode.equal => null,
      SplitMode.exact => _Box(text: included ? '¥${input ?? ''}' : '—'),
      SplitMode.percent => _Box(text: included ? '${input ?? ''} %' : '—'),
      SplitMode.shares => included
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Step(icon: CupertinoIcons.minus),
                SizedBox(
                  width: 28,
                  child: Text(input ?? '1',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge),
                ),
                _Step(icon: CupertinoIcons.plus),
              ],
            )
          : const _Box(text: '—'),
    };
    final preview = Text(
      included ? fmt(curJPY, amount) : '不參與',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: included ? theme.colorScheme.onSurfaceVariant : theme.disabledColor,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final name = Text(m.me ? '${m.name}（你）' : m.name,
        style: theme.textTheme.bodyLarge);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  TpSelectionCircle(selected: included, onChanged: (_) {}),
                  const SizedBox(width: 8),
                  Expanded(child: name),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 52, top: 4),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [?control, preview],
                  ),
                ),
              ],
            )
          : Row(
              children: [
                TpSelectionCircle(selected: included, onChanged: (_) {}),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, if (control != null) preview],
                  ),
                ),
                const SizedBox(width: 8),
                control ?? preview,
              ],
            ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 72, minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      alignment: Alignment.centerRight,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Text(text, style: theme.textTheme.bodyLarge),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 16),
    );
  }
}

/// 變體 B：分步頁面（push），一頁只問一件事。
class _ExpenseStepPage extends StatefulWidget {
  const _ExpenseStepPage();

  @override
  State<_ExpenseStepPage> createState() => _ExpenseStepPageState();
}

class _ExpenseStepPageState extends State<_ExpenseStepPage> {
  int step = 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titles = ['多少錢', '誰付的', '怎麼分'];
    return Scaffold(
      appBar: AppBar(
        title: Text('記一筆支出（${step + 1}/3）'),
        leading: TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        leadingWidth: 72,
      ),
      body: ListenableBuilder(
        listenable: proto,
        builder: (context, _) => ListView(
          controller: protoScroll(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            Row(
              children: [
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: Container(
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: i <= step
                            ? theme.colorScheme.primary
                            : theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (step >= 1)
              _DoneStep(label: '金額', value: '¥4,800 · 一蘭拉麵', onTap: () => setState(() => step = 0)),
            if (step >= 2)
              _DoneStep(label: '付款人', value: '阿明（你）', onTap: () => setState(() => step = 1)),
            const SizedBox(height: 12),
            Text(titles[step], style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (step == 0) ...[
              const _AmountField(),
              const SizedBox(height: 12),
              const TpGroupedSurface(children: [TpSettingsRow(title: '名稱', value: '一蘭拉麵')]),
            ] else if (step == 1)
              TpGroupedSurface(
                children: [
                  for (final m in members)
                    TpSettingsRow(
                      leading: Avatar(m, size: 28),
                      title: m.me ? '${m.name}（你）' : m.name,
                      selected: m.me,
                      inMutuallyExclusiveGroup: true,
                      onTap: () {},
                    ),
                ],
              )
            else ...[
              ModeChips(),
              const SizedBox(height: 8),
              SplitEditor(),
              const SizedBox(height: 12),
              TextButton(onPressed: () {}, child: const Text('加上日期、分類、備註')),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TpFilledButton(
            label: step == 2 ? '儲存' : '下一步',
            onPressed: () => setState(() => step = step == 2 ? 2 : step + 1),
          ),
        ),
      ),
    );
  }
}

class _DoneStep extends StatelessWidget {
  const _DoneStep({required this.label, required this.value, required this.onTap});
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(CupertinoIcons.checkmark_circle_fill, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text('$label：', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
            Text('修改', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
          ],
        ),
      ),
    );
  }
}

// ───────────── 還款 ─────────────

Future<void> openRepaymentForm(BuildContext context, {Transfer? prefill}) async {
  final controller = AppSheetFormController();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    controller.attach(() async => true);
    controller.update(dirty: false, canSubmit: true);
  });
  final fromSuggestion = prefill != null || proto.stateOf(Scene.repayment) == 0;
  final t = prefill ?? currentTransfers()[curJPY]!.first;
  await showAppFormSheet(
    context,
    title: '新增還款',
    submitLabel: '加入',
    controller: controller,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (fromSuggestion) ...[
            const InfoNote( '已依結算建議帶入，可以改金額或幣別。'),
            const SizedBox(height: 12),
          ],
          TpGroupedSurface(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Avatar(memberById(fromSuggestion ? t.from : 'm1'), size: 44),
                          const SizedBox(height: 6),
                          Text(memberById(fromSuggestion ? t.from : 'm1').name, textAlign: TextAlign.center),
                          Text('付錢的人', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    Icon(CupertinoIcons.arrow_right, color: theme.colorScheme.onSurfaceVariant),
                    Expanded(
                      child: Column(
                        children: [
                          Avatar(memberById(fromSuggestion ? t.to : 'm2'), size: 44),
                          const SizedBox(height: 6),
                          Text(memberById(fromSuggestion ? t.to : 'm2').name, textAlign: TextAlign.center),
                          Text('收錢的人', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TpGroupedSurface(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        fromSuggestion ? fmt(t.cur, t.amount) : '',
                        style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    _CurrencyButton(cur: fromSuggestion ? t.cur : curTWD),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '用台幣還日圓的債也可以記；但「各幣別分開」的結算不會互抵，要切到「合併」才看得出來。',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TpGroupedSurface(
            children: [
              const PopRow(title: '日期', child: CompactDate('2026年3月14日')),
              const TpSettingsRow(title: '備註', value: '選填'),
            ],
          ),
        ],
      );
    },
  );
}


class ModeChips extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  ModeChips({super.key});

  static const _short = {
    SplitMode.equal: '均分',
    SplitMode.exact: '金額',
    SplitMode.percent: '比例',
    SplitMode.shares: '份數',
  };

  @override
  Widget build(BuildContext context) {
    // HIG：互斥的少數模式用分段控制；大字級放不下時改成一列彈出式選單。
    if (isLargeTextScale(context)) {
      return TpGroupedSurface(
        children: [
          PopRow(title: '分攤方式', child: PopUpButton(
              value: splitModeLabels[_mode]!,
              options: [for (final m in SplitMode.values) splitModeLabels[m]!],
            ),
          ),
        ],
      );
    }
    return TpSegmentedControl<SplitMode>(
      value: _mode,
      options: _short,
      onChanged: (m) => proto.apply({'s': '${m.index}'}),
    );
  }
}
