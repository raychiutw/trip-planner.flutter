// PROTOTYPE（#1828）：支出明細、結算、成員、分帳設定、行程表單、衝突待處理。丟棄式程式碼。
// ignore_for_file: public_member_api_docs

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../app/adaptive.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../../ui/tp_settings_group.dart';
import 'proto_data.dart';
import 'proto_forms.dart';
import 'proto_home.dart';
import 'proto_main.dart';

Widget _page(BuildContext context, String title, WidgetBuilder body, {List<Widget>? actions}) {
  return Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: Padding(
      padding: const EdgeInsets.only(bottom: 96),
      child: ListenableBuilder(listenable: proto, builder: (c, _) => body(c)),
    ),
  );
}

TextStyle? _sub(BuildContext c) => Theme.of(c).textTheme.bodySmall?.copyWith(
  color: Theme.of(c).colorScheme.onSurfaceVariant,
);

// ───────────── 支出明細 ─────────────

class ExpenseDetailPage extends StatelessWidget {
  const ExpenseDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _page(
      context,
      '支出明細',
      actions: [
        if (!isViewer)
          TextButton(onPressed: () => openExpenseForm(context), child: const Text('編輯')),
      ],
      (context) {
        final theme = Theme.of(context);
        final bot = proto.stateOf(Scene.expenseDetail) == 1;
        final e = bot ? sampleExpenses[0] : sampleExpenses[2];
        return ListView(
          controller: protoScroll(),
          padding: const EdgeInsets.all(16),
          children: [
            Text(e.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(fmt(e.cur, e.amount),
                style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
            Text('${categoryLabels[e.category]} · ${dateLabel(e.date)}', style: _sub(context)),
            const SizedBox(height: 16),
            TpGroupedSurface(children: [
              TpSettingsRow(
                leading: Avatar(memberById(e.payer), size: 28),
                title: '${memberById(e.payer).name} 付了',
                value: fmt(e.cur, e.amount),
              ),
            ]),
            const SizedBox(height: 16),
            Text('${e.participants.length} 人${splitModeLabels[e.mode]}', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            TpGroupedSurface(children: [
              for (final id in e.participants)
                TpSettingsRow(
                  leading: Avatar(memberById(id), size: 28),
                  title: memberById(id).name,
                  value: fmt(e.cur, e.amount ~/ e.participants.length + (id == e.participants.first ? e.amount % e.participants.length : 0)),
                ),
            ]),
            const SizedBox(height: 16),
            TpGroupedSurface(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (bot)
                      Row(children: [
                        Icon(Icons.smart_toy_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Expanded(child: Text('由阿明的 Bot「Claude」記錄 · 3/12 21:04', style: _sub(context))),
                      ])
                    else
                      Text('大雄記錄 · 3/13 22:41', style: _sub(context)),
                    const SizedBox(height: 4),
                    Text(bot ? '小美最後修改 · 3/12 22:10' : '小美最後修改 · 3/14 09:02', style: _sub(context)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 24),
            if (!isViewer)
              TpGroupedSurface(children: [
                TpSettingsRow(
                  title: '刪除支出',
                  destructive: true,
                  trailing: const SizedBox.shrink(),
                  onTap: () => showCupertinoModalPopup<void>(
                    context: context,
                    builder: (ctx) => CupertinoActionSheet(
                      message: const Text('刪除後，結算會重新計算。'),
                      actions: [
                        CupertinoActionSheetAction(
                          isDestructiveAction: true,
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('刪除支出'),
                        ),
                      ],
                      cancelButton: CupertinoActionSheetAction(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                    ),
                  ),
                ),
              ]),
          ],
        );
      },
    );
  }
}

// ───────────── 結算 ─────────────

class SettlementPage extends StatelessWidget {
  const SettlementPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _page(context, '結算', (_) => ListView(controller: protoScroll(), children: [SettlementBody(), const SizedBox(height: 40)]));
  }
}

class SettlementBody extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  SettlementBody({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = proto.scene == Scene.settlement ? proto.stateOf(Scene.settlement) : 0;
    final variant = proto.variantOf(Scene.settlement);
    final net = netByCurrency(sampleExpenses, sampleRepayments);
    final transfers = currentTransfers();
    final merged = state == 1 || state == 2;
    Widget modeSwitch = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: TpSegmentedControl<bool>(
        value: merged,
        options: const {false: '各幣別分開', true: '合併結算'},
        onChanged: (v) => proto.apply({'scene': 'settlement', 's': v ? '1' : '0'}),
      ),
    );
    if (state == 3) {
      return Column(children: [
        const SizedBox(height: 32),
        const Icon(CupertinoIcons.checkmark_seal_fill, size: 64, color: Color(0xFF248A3D)),
        const SizedBox(height: 12),
        Text('已結清', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('所有人的帳都還清了。之後補記支出，結算會再出現。', textAlign: TextAlign.center, style: _sub(context)),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TpGroupedSurface(children: [
            TpSettingsRow(title: '支出', value: '${sampleExpenses.length} 筆', onTap: () {}),
            const TpSettingsRow(title: '還款', value: '4 筆'),
          ]),
        ),
      ]);
    }
    final children = <Widget>[modeSwitch];
    if (!merged) {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: InfoNote(
           '各幣別分開算，不需要匯率。用台幣還日圓的債不會沖抵日圓的帳，要切到「合併結算」才看得出互抵。',
        ),
      ));
      if (variant == 0) {
        for (final entry in net.entries) {
          children.addAll([
            SectionTitle('${entry.key.name}（${entry.key.code}）'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TpGroupedSurface(children: [
                for (final t in transfers[entry.key]!) TransferRow(t),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text('每人已付／應付', style: theme.textTheme.labelMedium),
                ),
                for (final m in members)
                  if (entry.value.containsKey(m.id))
                    _NetRow(m: m, cur: entry.key, net: entry.value[m.id]!),
              ]),
            ),
          ]);
        }
      } else {
        children.add(const SectionTitle('每個人'));
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TpGroupedSurface(children: [
            for (final m in members)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Avatar(m, size: 32),
                  const SizedBox(width: 12),
                  Expanded(child: Text(m.name, style: theme.textTheme.bodyLarge)),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final entry in net.entries)
                      if (entry.value.containsKey(m.id))
                        Text(
                          fmt(entry.key, entry.value[m.id]!, sign: true),
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: entry.value[m.id]! >= 0 ? const Color(0xFF248A3D) : theme.colorScheme.error,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                  ]),
                ]),
              ),
          ]),
        ));
        children.add(const SectionTitle('建議轉帳'));
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TpGroupedSurface(children: [
            for (final l in transfers.values) for (final t in l) TransferRow(t),
          ]),
        ));
      }
    } else {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TpGroupedSurface(children: [
          const TpSettingsRow(title: '結算幣別', value: '新台幣 TWD'),
          TpSettingsRow(
            title: '1 日圓 =',
            value: state == 2 ? '尚未設定' : '0.21 新台幣',
            onTap: () => pushPage(context, const ExpenseSettingsPage()),
          ),
          if (state == 2) const TpSettingsRow(title: '1 歐元 =', value: '尚未設定'),
        ]),
      ));
      if (state == 2) {
        children.add(Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Icon(CupertinoIcons.exclamationmark_triangle, size: 36, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text('還缺 2 個匯率', style: theme.textTheme.titleMedium),
            Text('這趟用了日圓、歐元。填好它們換成新台幣的匯率，才能合併成一份結算。',
                textAlign: TextAlign.center, style: _sub(context)),
            const SizedBox(height: 12),
            TpFilledButton(label: '填匯率', onPressed: () => pushPage(context, const ExpenseSettingsPage())),
          ]),
        ));
      } else {
        final mergedT = simplify(curTWD, mergedNet(net));
        children.addAll([
          const SectionTitle('合併成新台幣後的轉帳'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TpGroupedSurface(children: [for (final t in mergedT) TransferRow(t)]),
          ),
        ]);
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

class _NetRow extends StatelessWidget {
  const _NetRow({required this.m, required this.cur, required this.net});
  final Member m;
  final Cur cur;
  final int net;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(m.name, style: theme.textTheme.bodyMedium)),
          Text(
            fmt(cur, net, sign: true),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: net >= 0 ? const Color(0xFF248A3D) : theme.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ]),
        Text('已付 ${fmt(cur, paidOf(m.id, cur))} · 應付 ${fmt(cur, owedOf(m.id, cur))}', style: _sub(context)),
      ]),
    );
  }
}

// ───────────── 成員 ─────────────

class MembersPage extends StatefulWidget {
  const MembersPage({super.key});

  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  int? _handled;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: proto,
      builder: (context, _) {
        final s = proto.stateOf(Scene.members);
        if (proto.scene == Scene.members && s != 0 && _handled != s) {
          _handled = s;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (s == 1) openMemberSheet(context, members[3]);
            if (s == 2) _blocked(context);
          });
        }
        if (s == 0) _handled = null;
        return Scaffold(
          appBar: AppBar(title: const Text('分帳成員'), actions: [
            if (!isViewer) TextButton(onPressed: () => openMemberSheet(context, null), child: const Text('新增')),
          ]),
          body: ListView(children: [MembersBody()]),
        );
      },
    );
  }

  void _blocked(BuildContext context) {
    showAppAlert(
      context,
      title: '不能刪除「阿明的媽媽」',
      message: '她已出現在 3 筆支出裡。若她之後不再參加，可以關掉「新支出預設包含」。',
    );
  }
}

class MembersBody extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  MembersBody({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TpGroupedSurface(children: [
          for (final m in members)
            TpSettingsRow(
              leading: Avatar(m, size: 32),
              title: m.me ? '${m.name}（你）' : m.name,
              subtitle: [
                m.linked ? '已對應帳號' : '只有名字',
                if (!m.defaultIncluded) '新支出不預設包含',
                if (m.shares != 1) '預設 ${m.shares} 份',
              ].join(' · '),
              onTap: isViewer ? null : () => openMemberSheet(context, m),
            ),
        ]),
        const SizedBox(height: 8),
        Text('行程的 owner 與旅伴會自動加入。沒有帳號的同行者（長輩、小孩）可以只用名字新增。', style: _sub(context)),
      ]),
    );
  }
}

Future<void> openMemberSheet(BuildContext context, Member? m) async {
  final controller = AppSheetFormController();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    controller.attach(() async => true);
    controller.update(canSubmit: true);
  });
  await showAppFormSheet(
    context,
    title: m == null ? '新增分帳成員' : '編輯分帳成員',
    submitLabel: m == null ? '加入' : '完成',
    controller: controller,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return ListView(padding: const EdgeInsets.all(16), children: [
        TpGroupedSurface(children: [
          TpSettingsRow(title: '名稱', value: m?.name ?? '輸入名稱'),
          TpSettingsRow(
            title: '對應帳號',
            value: m == null || !m.linked ? '未對應' : '${m.name}（旅伴）',
            onTap: () {},
          ),
        ]),
        const SizedBox(height: 6),
        Text('對應後，這位旅伴登入就看得到自己在帳上的部分。只能對應這趟行程的 owner 或旅伴。', style: _sub(ctx)),
        const SizedBox(height: 20),
        TpGroupedSurface(children: [
          TpSettingsRow(
            title: '新支出預設包含',
            trailing: Switch.adaptive(value: m?.defaultIncluded ?? true, onChanged: (_) {}),
          ),
          TpSettingsRow(
            title: '預設份數',
            subtitle: '用「份數」分攤時的起始值，例如一家三口設 3',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: () {}, icon: const Icon(CupertinoIcons.minus_circle)),
              Text('${m?.shares ?? 1}', style: theme.textTheme.titleMedium),
              IconButton(onPressed: () {}, icon: const Icon(CupertinoIcons.plus_circle)),
            ]),
          ),
        ]),
        if (m != null) ...[
          const SizedBox(height: 28),
          TextButton(
            onPressed: () {},
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            child: const Text('刪除這位成員'),
          ),
          Text('已出現在支出或還款裡的成員不能刪除。', textAlign: TextAlign.center, style: _sub(ctx)),
        ],
      ]);
    },
  );
}

// ───────────── 分帳設定（幣別與匯率） ─────────────

class ExpenseSettingsPage extends StatelessWidget {
  const ExpenseSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _page(context, '幣別與匯率', actions: [TextButton(onPressed: () {}, child: const Text('編輯'))], (context) {
      final firstTime = proto.scene == Scene.settings && proto.stateOf(Scene.settings) == 1;
      return ListView(padding: const EdgeInsets.all(16), children: [
        if (firstTime) ...[
          const InfoNote( '這趟行程還沒設定旅行幣別。依目的地（日本）建議日圓，確認後就能開始記帳。'),
          const SizedBox(height: 16),
        ],
        Text('旅行幣別', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        TpGroupedSurface(children: [
          TpSettingsRow(
            title: '日圓 JPY',
            subtitle: firstTime ? '依目的地建議' : null,
            value: '預設',
          ),
          if (!firstTime)
            const TpSettingsRow(title: '歐元 EUR'),
          TpSettingsRow(
            leading: Icon(CupertinoIcons.plus_circle_fill, color: Theme.of(context).colorScheme.primary),
            title: '新增幣別',
            onTap: () {},
          ),
        ]),
        const SizedBox(height: 6),
        Text('排第一的是記支出時的預設幣別。點右上角「編輯」可以拖曳排序或移除；已經有支出用到的幣別不能移除。', style: _sub(context)),
        const SizedBox(height: 20),
        Text('本國幣別', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        TpGroupedSurface(children: [TpSettingsRow(title: '新台幣 TWD', onTap: () {})]),
        if (!firstTime) ...[
          const SizedBox(height: 20),
          Text('合併結算', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          const TpGroupedSurface(children: [
            TpSettingsRow(title: '結算幣別', value: '新台幣 TWD'),
            TpSettingsRow(title: '1 日圓 =', value: '0.21 新台幣'),
            TpSettingsRow(title: '1 歐元 =', value: '尚未設定'),
          ]),
          const SizedBox(height: 6),
          Text('匯率存在行程上，大家看到同一個約定匯率。Tripline 不會自動抓匯率。', style: _sub(context)),
        ],
        if (firstTime) ...[
          const SizedBox(height: 24),
          TpFilledButton(label: '確認，開始記帳', onPressed: () {}),
        ],
      ]);
    });
  }
}

// ───────────── 行程表單（國家＋幣別） ─────────────

class TripFormPage extends StatelessWidget {
  const TripFormPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: proto,
      builder: (context, _) {
        final theme = Theme.of(context);
        final s = proto.stateOf(Scene.tripForm);
        final v = proto.variantOf(Scene.tripForm);
        final edit = s == 1;
        final noCountry = s == 2;
        Widget title(String t) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 6),
          child: Text(t, style: theme.textTheme.titleMedium),
        );
        final destinations = TpGroupedSurface(children: [
          TpSettingsRow(
            leading: const Icon(CupertinoIcons.location_solid),
            title: noCountry ? '直島' : '大阪',
            subtitle: noCountry ? '抓不到國家' : '日本',
          ),
          if (!noCountry)
            const TpSettingsRow(leading: Icon(CupertinoIcons.location_solid), title: '京都', subtitle: '日本'),
          TpSettingsRow(
            leading: Icon(CupertinoIcons.plus_circle_fill, color: theme.colorScheme.primary),
            title: '新增目的地',
            onTap: () {},
          ),
        ]);
        final countryPicker = noCountry
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const InfoNote( '抓不到「直島」所在的國家。請從常去國家挑一個，用來建議旅行幣別。'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in countryNames.entries)
                    TpChip(label: e.value, selected: false, onPressed: () {}),
                ]),
              ])
            : TpGroupedSurface(children: [
                TpSettingsRow(
                  title: '日本',
                  subtitle: '依目的地帶入',
                  trailing: Icon(CupertinoIcons.checkmark, color: theme.colorScheme.primary),
                ),
                TpSettingsRow(
                  leading: Icon(CupertinoIcons.plus_circle_fill, color: theme.colorScheme.primary),
                  title: '從常去國家挑',
                  onTap: () {},
                ),
              ]);
        final currencies = TpGroupedSurface(children: [
          TpSettingsRow(
            title: '旅行幣別',
            value: noCountry ? '未設定（用本國幣別記帳）' : '日圓',
            subtitle: noCountry ? null : '依國家建議 · 可再加幣別、調順序',
            onTap: () {},
          ),
          TpSettingsRow(title: '本國幣別', value: '新台幣', onTap: () {}),
        ]);
        return Scaffold(
          appBar: AppBar(
            title: Text(edit ? '編輯行程' : '新增行程'),
            leading: TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            leadingWidth: 72,
            actions: [TextButton(onPressed: () {}, child: Text(edit ? '完成' : '加入', style: const TextStyle(fontWeight: FontWeight.w600)))],
          ),
          body: ListView(controller: protoScroll(), padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
            if (edit) ...[
              title('名稱'),
              const TpGroupedSurface(children: [TpSettingsRow(title: '關西賞櫻 5 天')]),
            ],
            title('目的地'),
            destinations,
            if (v == 0) ...[
              title('國家'),
              countryPicker,
              title('幣別'),
              currencies,
              if (edit)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('匯率與合併結算在「分帳 › 幣別與匯率」設定。', style: _sub(context)),
                ),
            ] else ...[
              if (noCountry) ...[const SizedBox(height: 8), countryPicker],
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(TpRadius.lg),
                ),
                child: Row(children: [
                  Icon(CupertinoIcons.money_yen_circle, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      noCountry ? '分帳：用新台幣記帳（選了國家後會建議旅行幣別）' : '分帳：日圓記帳 · 新台幣結算',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text('調整', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
                ]),
              ),
            ],
            title('日期'),
            const TpGroupedSurface(children: [
              TpSettingsRow(title: '出發', value: '2027/3/12'),
              TpSettingsRow(title: '天數', value: '5 天'),
            ]),
          ]),
        );
      },
    );
  }
}

// ───────────── 衝突待處理 ─────────────

Future<void> openConflict(BuildContext context) async {
  final controller = AppSheetFormController();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    controller.attach(() async => true);
    controller.update(canSubmit: true, dirty: false);
  });
  await showAppFormSheet(
    context,
    title: '同步衝突',
    submitLabel: '完成',
    controller: controller,
    builder: (_) => ListenableBuilder(listenable: proto, builder: (_, _) => _ConflictBody()),
  );
}

class _ConflictBody extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _ConflictBody();

  @override
  Widget build(BuildContext context) {
    final v = proto.variantOf(Scene.conflict);
    final s = proto.stateOf(Scene.conflict);
    final cards = [
      const _FieldConflictCard(),
      const _RejectedCard(),
      const _DeleteVsEditCard(),
    ];
    if (v == 0) {
      return ListView(controller: protoScroll(), padding: const EdgeInsets.all(16), children: [
        Text('這些離線時的變更跟雲端版本不一致，請逐筆處理。', style: _sub(context)),
        const SizedBox(height: 12),
        cards[s],
        const SizedBox(height: 12),
        for (var i = 0; i < 3; i++) if (i != s) ...[cards[i], const SizedBox(height: 12)],
      ]);
    }
    final theme = Theme.of(context);
    final rows = [
      ('居酒屋續攤', '雙方都改了金額與分攤', '要你選', CupertinoIcons.arrow_branch),
      ('藥妝店', '被拒絕：幣別「韓元」已移除', '要修正', CupertinoIcons.exclamationmark_octagon),
      ('計程車', '你刪了，但小美改過', '要你選', CupertinoIcons.trash),
    ];
    return ListView(controller: protoScroll(), padding: const EdgeInsets.all(16), children: [
      Text('3 筆變更沒辦法自動同步', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      TpGroupedSurface(children: [
        for (var i = 0; i < 3; i++)
          TpSettingsRow(
            leading: Icon(rows[i].$4, color: i == 1 ? theme.colorScheme.error : theme.colorScheme.primary),
            title: '支出 · ${rows[i].$1}',
            subtitle: rows[i].$2,
            value: rows[i].$3,
            selected: i == s ? true : null,
            onTap: () => proto.apply({'s': '$i'}),
          ),
      ]),
      const SizedBox(height: 16),
      Text('明細', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      cards[s],
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.kind, required this.title, required this.children, this.danger = false});
  final String kind;
  final String title;
  final List<Widget> children;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpGroupedSurface(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kind,
              style: theme.textTheme.labelMedium?.copyWith(
                color: danger ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
              )),
          const SizedBox(height: 2),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    ]);
  }
}

Widget _side(BuildContext c, String label, List<String> lines) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(label, style: Theme.of(c).textTheme.labelSmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant)),
    const SizedBox(height: 4),
    for (final l in lines) Text(l, style: Theme.of(c).textTheme.bodyMedium),
  ],
);

Widget _choices(BuildContext c, String a, String b) => Row(
  mainAxisAlignment: MainAxisAlignment.end,
  children: [
    TpFilledButton(label: a, tonal: true, onPressed: () {}),
    const SizedBox(width: 8),
    TpFilledButton(label: b, tonal: true, onPressed: () {}),
  ],
);

class _FieldConflictCard extends StatelessWidget {
  const _FieldConflictCard();

  @override
  Widget build(BuildContext context) {
    return _Card(kind: '雙方都改到 · 支出', title: '居酒屋續攤', children: [
      Text('金額與分攤（一起選）', style: Theme.of(context).textTheme.labelMedium),
      const SizedBox(height: 6),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _side(context, '你的', ['¥12,500', '3 人均分', '每人 ¥4,167／¥4,167／¥4,166'])),
        const SizedBox(width: 8),
        Expanded(child: _side(context, '小美的', ['¥13,200', '指定金額', '阿明 ¥5,000、小美 ¥4,200、大雄 ¥4,000'])),
      ]),
      const SizedBox(height: 8),
      Text('名稱、分類只有你改到，已自動合併。', style: _sub(context)),
      const SizedBox(height: 12),
      _choices(context, '用小美的', '保留你的'),
    ]);
  }
}

class _RejectedCard extends StatelessWidget {
  const _RejectedCard();

  @override
  Widget build(BuildContext context) {
    return _Card(kind: '被拒絕、請修正 · 支出', title: '藥妝店', danger: true, children: [
      _side(context, '你離線時記的', ['₩38,000 · 大雄付', '4 人均分']),
      const SizedBox(height: 8),
      Text('幣別「韓元」已被移出旅行幣別，這筆沒有存進去。修正後再送出，或放棄這筆。', style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 12),
      _choices(context, '放棄這筆', '修正後送出'),
    ]);
  }
}

class _DeleteVsEditCard extends StatelessWidget {
  const _DeleteVsEditCard();

  @override
  Widget build(BuildContext context) {
    return _Card(kind: '刪除與修改衝突 · 支出', title: '計程車', children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _side(context, '你的', ['刪除這筆'])),
        const SizedBox(width: 8),
        Expanded(child: _side(context, '小美的', ['€12.50 → €18.40', '加了小宇'])),
      ]),
      const SizedBox(height: 12),
      _choices(context, '保留小美的', '仍要刪除'),
    ]);
  }
}
