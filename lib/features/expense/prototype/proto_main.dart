// PROTOTYPE（#1828）：分帳 UI 原型進入點。丟棄式程式碼，只存在 prototype/1828-expense-ui 分支。
//
// 跑法：flutter run -t lib/features/expense/prototype/proto_main.dart
// 不需要登入、不打 API；全部是記憶體裡的假資料。
//
// 問題：分帳各畫面在 App 上長什麼樣子？五個 root tab 在 iPhone SE（320pt）＋最大字級
// 放不放得下？畫面上方的深色膠囊是原型切換器（不是設計的一部分）：
//   [畫面 ▾]  ‹ 變體 ›  ‹ 狀態 ›  ✕
// 自動截圖：寫 key=value 到 App Documents 的 proto_cmd.txt（scene/v/s/tab/tv/icon/sw）。
// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_glass_surface.dart';
import '../../../ui/tp_root_scaffold.dart';
import 'proto_forms.dart';
import 'proto_home.dart';
import 'proto_other.dart';

enum Scene {
  home,
  addExpense,
  expenseDetail,
  settlement,
  repayment,
  members,
  settings,
  tripForm,
  conflict,
  tabBar,
}

class SceneMeta {
  const SceneMeta(this.title, this.variants, this.states);
  final String title;
  final List<String> variants;
  final List<String> states;
}

const sceneMeta = {
  Scene.home: SceneMeta('分帳 tab', [
    'A 結算優先',
    'B 分段切換',
    'C 我的收支',
  ], ['有帳', '空帳本', '沒有行程', 'viewer 唯讀']),
  Scene.addExpense: SceneMeta('記一筆支出', [
    'A 單頁 sheet',
    'B 分步頁面',
  ], ['均分', '指定金額', '百分比', '份數']),
  Scene.expenseDetail: SceneMeta('支出明細', ['A'], ['人工記', 'Bot 記＋被改過']),
  Scene.settlement: SceneMeta('結算', [
    'A 分組卡片',
    'B 每人總覽',
  ], ['分開', '合併', '缺匯率', '已結清']),
  Scene.repayment: SceneMeta('還款', ['A'], ['從建議帶入', '手動新增']),
  Scene.members: SceneMeta('分帳成員', ['A'], ['清單', '編輯成員', '刪除被擋']),
  Scene.settings: SceneMeta('分帳設定', ['A'], ['一般', '舊行程首次確認']),
  Scene.tripForm: SceneMeta('行程表單', [
    'A 國家＋幣別兩段',
    'B 幣別併入目的地',
  ], ['新增', '編輯', '抓不到國家']),
  Scene.conflict: SceneMeta('衝突待處理', [
    'A 逐筆卡片',
    'B 先列清單再進明細',
  ], ['欄位衝突', '被拒絕、請修正', '刪除 vs 修改']),
  Scene.tabBar: SceneMeta('5 個 tab', [
    'T1 照字級放大',
    'T2 大字只留圖示',
    'T3 標籤封頂＋長按放大',
  ], [
    'person_2_fill',
    'money_dollar_circle_fill',
    'chart_pie_fill',
    'creditcard_fill',
    'square_split_2x1_fill',
    'arrow_right_arrow_left_circle_fill',
  ]),
};

const tabIcons = [
  CupertinoIcons.person_2_fill,
  CupertinoIcons.money_dollar_circle_fill,
  CupertinoIcons.chart_pie_fill,
  CupertinoIcons.creditcard_fill,
  CupertinoIcons.square_split_2x1_fill,
  CupertinoIcons.arrow_right_arrow_left_circle_fill,
];

class Proto extends ChangeNotifier {
  Scene scene = Scene.home;
  final Map<Scene, int> _variant = {Scene.home: 2};
  final Map<Scene, int> _state = {};
  int tabVariant = 2;
  int iconIndex = 5;
  int rootTab = 2;
  bool switcherVisible = true;
  bool w320 = true;
  int? hud;

  int variantOf(Scene s) => _variant[s] ?? 0;
  int stateOf(Scene s) => _state[s] ?? 0;
  int get variant => scene == Scene.tabBar ? tabVariant : variantOf(scene);
  int get state => scene == Scene.tabBar ? iconIndex : stateOf(scene);

  void setSwitcher(bool v) {
    switcherVisible = v;
    notifyListeners();
  }

  void go(Scene s) {
    scene = s;
    if (s != Scene.tabBar) rootTab = 2;
    notifyListeners();
  }

  void stepVariant(int d) {
    final n = sceneMeta[scene]!.variants.length;
    if (scene == Scene.tabBar) {
      tabVariant = (tabVariant + d) % n;
    } else {
      _variant[scene] = (variantOf(scene) + d) % n;
    }
    notifyListeners();
  }

  void stepState(int d) {
    final n = sceneMeta[scene]!.states.length;
    if (scene == Scene.tabBar) {
      iconIndex = (iconIndex + d) % n;
    } else {
      _state[scene] = (stateOf(scene) + d) % n;
    }
    notifyListeners();
  }

  void apply(Map<String, String> cmd) {
    if (cmd['scene'] != null) {
      scene = Scene.values.byName(cmd['scene']!);
      rootTab = 2;
    }
    int? i(String k) => int.tryParse(cmd[k] ?? '');
    if (i('v') != null) _variant[scene] = i('v')!;
    if (i('s') != null) _state[scene] = i('s')!;
    if (i('tv') != null) tabVariant = i('tv')!;
    if (i('icon') != null) iconIndex = i('icon')!;
    if (i('tab') != null) rootTab = i('tab')!;
    if (i('sw') != null) switcherVisible = i('sw') == 1;
    if (i('w320') != null) w320 = i('w320') == 1;
    if (cmd.containsKey('hud')) hud = i('hud');
    notifyListeners();
  }
}

final proto = Proto();

ScrollController? _protoScroll;
/// 原型截圖用：表單與頁面共用的捲動控制器，cmd 的 y= 會捲到指定位置。
ScrollController protoScroll() {
  return _protoScroll = ScrollController();
}

void protoScrollTo(double y) {
  final c = _protoScroll;
  if (c != null && c.hasClients) {
    c.jumpTo(y.clamp(0, c.position.maxScrollExtent));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  runApp(
    LiquidGlassWidgets.wrap(
      theme: const GlassThemeData.ios27().copyWith(
        light: GlassThemeVariant.ios27Light.copyWith(
          glowColors: const GlassGlowColors(primary: TpSystemColorsLight.tint),
        ),
        dark: GlassThemeVariant.ios27Dark.copyWith(
          glowColors: const GlassGlowColors(primary: TpSystemColorsDark.tint),
        ),
      ),
      adaptiveQuality: true,
      child: const ProviderScope(child: ZoomFrame(child: ProtoApp())),
    ),
  );
}

final rootNavKey = GlobalKey<NavigatorState>();
final expenseNavKey = GlobalKey<NavigatorState>();

class ProtoApp extends StatelessWidget {
  const ProtoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavKey,
      title: 'Tripline 分帳原型',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'TW')],
      locale: const Locale('zh', 'TW'),
      builder: (context, child) => TpAccountActionScope(
        onOpen: (_) {},
        child: Stack(
          children: [
            child!,
            const Positioned(left: 0, right: 0, top: 0, child: ProtoSwitcher()),
          ],
        ),
      ),
      home: const ProtoShell(),
    );
  }
}

class ProtoShell extends StatefulWidget {
  const ProtoShell({super.key});

  @override
  State<ProtoShell> createState() => _ProtoShellState();
}

class _ProtoShellState extends State<ProtoShell> {
  Scene? _shownScene;
  Timer? _poll;
  String? _lastCmd;

  @override
  void initState() {
    super.initState();
    proto.addListener(_onProto);
    _poll = Timer.periodic(const Duration(milliseconds: 400), (_) => _readCmd());
  }

  Future<void> _readCmd() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/proto_cmd.txt');
      if (!f.existsSync()) return;
      final text = f.readAsStringSync();
      if (text == _lastCmd) return;
      _lastCmd = text;
      final cmd = <String, String>{};
      for (final part in text.trim().split(RegExp(r'[;\n]'))) {
        final kv = part.split('=');
        if (kv.length == 2) cmd[kv[0].trim()] = kv[1].trim();
      }
      if (cmd['reopen'] == '1') _shownScene = null;
      proto.apply(cmd);
      final y = double.tryParse(cmd['y'] ?? '');
      if (y != null) {
        Future.delayed(const Duration(milliseconds: 1200), () => protoScrollTo(y));
      }
    } catch (_) {}
  }

  void _onProto() {
    if (!mounted) return;
    setState(() {});
    if (_shownScene == proto.scene) return;
    _shownScene = proto.scene;
    rootNavKey.currentState?.popUntil((r) => r.isFirst);
    expenseNavKey.currentState?.popUntil((r) => r.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) => _enter(proto.scene));
  }

  void _enter(Scene s) {
    final nav = expenseNavKey.currentState;
    final ctx = expenseNavKey.currentContext;
    if (nav == null || ctx == null) return;
    switch (s) {
      case Scene.home:
      case Scene.tabBar:
        break;
      case Scene.addExpense:
        openExpenseForm(ctx);
      case Scene.repayment:
        openRepaymentForm(ctx);
      case Scene.conflict:
        openConflict(ctx);
      case Scene.expenseDetail:
        nav.push(CupertinoPageRoute(builder: (_) => const ExpenseDetailPage()));
      case Scene.settlement:
        nav.push(CupertinoPageRoute(builder: (_) => const SettlementPage()));
      case Scene.members:
        nav.push(CupertinoPageRoute(builder: (_) => const MembersPage()));
      case Scene.settings:
        nav.push(CupertinoPageRoute(builder: (_) => const ExpenseSettingsPage()));
      case Scene.tripForm:
        rootNavKey.currentState?.push(
          CupertinoPageRoute(
            fullscreenDialog: true,
            builder: (_) => const TripFormPage(),
          ),
        );
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    proto.removeListener(_onProto);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final regular = MediaQuery.sizeOf(context).width >= 720;
    final tabs = ProtoTabBar(
      selectedIndex: proto.rootTab,
      inline: regular,
      onSelected: (i) => setState(() => proto.rootTab = i),
    );
    return TpMediaBackdropScope(
      onMedia: false,
      child: Scaffold(
        extendBody: !regular,
        appBar: regular
            ? PreferredSize(
                preferredSize: Size.fromHeight(
                  TpRootTabGeometry.barHeight(context) + TpSpacing.s2,
                ),
                child: SafeArea(bottom: false, child: tabs),
              )
            : null,
        body: TpRootBottomTabsScope(
          visible: !regular,
          child: IndexedStack(
            index: proto.rootTab,
            children: [
              const _PlaceholderTab(title: '行程', icon: CupertinoIcons.briefcase_fill),
              const _PlaceholderTab(title: '地圖', icon: CupertinoIcons.map_fill),
              Navigator(
                key: expenseNavKey,
                onGenerateRoute: (_) => CupertinoPageRoute(
                  builder: (_) => ListenableBuilder(
                    listenable: proto,
                    builder: (_, _) => ExpenseHome(),
                  ),
                ),
              ),
              const _PlaceholderTab(title: '收藏', icon: CupertinoIcons.heart_fill),
              const _PlaceholderTab(title: 'Bot', icon: Icons.smart_toy),
            ],
          ),
        ),
        bottomNavigationBar: regular ? null : tabs,
      ),
    );
  }
}

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({required this.title, required this.icon});
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return TpRootScaffold(
      header: TpRootHeaderConfig(title: Text(title)),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).disabledColor),
            const SizedBox(height: 8),
            Text('（原型：$title 頁不在本次範圍）'),
          ],
        ),
      ),
    );
  }
}

/// 五個 root tab 的三種大字處理方式。
class ProtoTabBar extends StatefulWidget {
  const ProtoTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.inline = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool inline;

  @override
  State<ProtoTabBar> createState() => _ProtoTabBarState();
}

class _ProtoTabBarState extends State<ProtoTabBar> {
  int? _hud;

  List<({String label, IconData icon})> get _dest => [
    (label: '行程', icon: CupertinoIcons.briefcase_fill),
    (label: '地圖', icon: CupertinoIcons.map_fill),
    (label: '分帳', icon: tabIcons[proto.iconIndex]),
    (label: '收藏', icon: CupertinoIcons.heart_fill),
    (label: 'Bot', icon: Icons.smart_toy),
  ];

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final large = mq.textScaler.scale(1) >= 1.5;
    final variant = proto.tabVariant;
    final iconOnly = variant == 1 && large;
    // T3：標籤字級封頂在 1.35 倍，長按出現放大 HUD（iOS Large Content Viewer 的做法）。
    final scaler = variant == 2
        ? mq.textScaler.clamp(maxScaleFactor: 1.35)
        : mq.textScaler;
    final bar = MediaQuery(
      data: mq.copyWith(textScaler: scaler),
      child: Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.fromLTRB(
            TpRootTabGeometry.horizontalMargin,
            0,
            TpRootTabGeometry.horizontalMargin,
            widget.inline ? TpSpacing.s2 : TpRootTabGeometry.bottomOffset(context),
          ),
          child: TpNavigationGlassTabBar(
            inline: widget.inline,
            selectedIndex: widget.selectedIndex,
            onSelected: widget.onSelected,
            tabs: [
              for (final d in _dest)
                GlassTab(
                  icon: Icon(d.icon),
                  activeIcon: Icon(d.icon),
                  label: iconOnly ? null : d.label,
                  semanticLabel: d.label,
                ),
            ],
          ),
        ),
      ),
    );
    final hudEnabled = large && variant != 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        bar,
        if (hudEnabled)
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TpRootTabGeometry.horizontalMargin,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < 5; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => widget.onSelected(i),
                        onLongPressStart: (_) => setState(() => _hud = i),
                        onLongPressEnd: (_) => setState(() => _hud = null),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if ((_hud ?? proto.hud) != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 140,
            child: Center(child: _LargeContentHud(d: _dest[(_hud ?? proto.hud)!])),
          ),
      ],
    );
  }
}

class _LargeContentHud extends StatelessWidget {
  const _LargeContentHud({required this.d});
  final ({String label, IconData icon}) d;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(blurRadius: 24, color: Colors.black26)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(d.icon, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          MediaQuery.withNoTextScaling(
            child: Text(d.label, style: const TextStyle(fontSize: 34)),
          ),
        ],
      ),
    );
  }
}

/// 原型切換器（不是設計的一部分）。
class ProtoSwitcher extends StatelessWidget {
  const ProtoSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: proto,
      builder: (context, _) {
        if (!proto.switcherVisible) {
          return Align(
            alignment: Alignment.topLeft,
            child: SafeArea(
              child: GestureDetector(
                onTap: () {
                  proto.setSwitcher(true);
                },
                child: Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: Color(0x55FF00FF),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          );
        }
        final meta = sceneMeta[proto.scene]!;
        const fg = TextStyle(color: Colors.white, fontSize: 12, height: 1.2);
        Widget btn(String t, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Text(t, style: fg.copyWith(fontWeight: FontWeight.w700)),
          ),
        );
        return SafeArea(
          child: MediaQuery.withNoTextScaling(
            child: Material(
              color: Colors.transparent,
              child: Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xEE7A1FA2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      btn('${meta.title} ▾', () => _pickScene(context)),
                      btn('‹', () => proto.stepVariant(-1)),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 78),
                        child: Text(
                          meta.variants[proto.variant],
                          style: fg,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      btn('›', () => proto.stepVariant(1)),
                      Container(width: 1, height: 16, color: Colors.white38),
                      btn('‹', () => proto.stepState(-1)),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 56),
                        child: Text(
                          meta.states[proto.state],
                          style: fg,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      btn('›', () => proto.stepState(1)),
                      btn('✕', () {
                        proto.setSwitcher(false);
                      }),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _pickScene(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: rootNavKey.currentContext!,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('原型畫面'),
        actions: [
          for (final s in Scene.values)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                proto.go(s);
              },
              child: Text(sceneMeta[s]!.title),
            ),
        ],
      ),
    );
  }
}


/// iPhone SE 顯示縮放（320pt）：以 320pt 寬排版，再整體放大到實際螢幕，
/// 跟 iOS「顯示縮放 › 較大文字」的做法相同。w320=0 關掉回到原生 375pt。
class ZoomFrame extends StatelessWidget {
  const ZoomFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: proto,
      builder: (context, _) {
        final view = View.of(context);
        final base = MediaQueryData.fromView(view);
        if (!proto.w320 || base.size.width <= 320) {
          return MediaQuery(data: base, child: child);
        }
        final scale = base.size.width / 320;
        final logical = Size(320, base.size.height / scale);
        EdgeInsets d(EdgeInsets e) => e / scale;
        final data = base.copyWith(
          size: logical,
          padding: d(base.padding),
          viewPadding: d(base.viewPadding),
          viewInsets: d(base.viewInsets),
          devicePixelRatio: base.devicePixelRatio * scale,
        );
        return MediaQuery(
          data: data,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: logical.width,
              maxWidth: logical.width,
              minHeight: logical.height,
              maxHeight: logical.height,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topLeft,
                child: SizedBox.fromSize(size: logical, child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}
