/// PROTOTYPE（#1767，丟棄式）：變體切換宿主與浮動切換列。
///
/// 一句話計畫：「存取權杖」三個變體（A／B／C）與「已連結的應用」兩個變體（A／B），
/// 掛在模擬的 Account「安全性」群組底下，用 `page`／`variant` 參數或底部浮動列切換。
///
/// 只給 owner 簽核版面用，不接 API；release build 不顯示切換列。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_settings_group.dart';
import 'access_tokens_variants.dart';
import 'linked_apps_variants.dart';

enum ProtoPage { tokens, apps }

class _Variant {
  const _Variant(this.key, this.label, this.builder);
  final String key;
  final String label;
  final WidgetBuilder builder;
}

final _variants = <ProtoPage, List<_Variant>>{
  ProtoPage.tokens: [
    _Variant(
      'A',
      AccessTokensVariantA.label,
      (_) => const AccessTokensVariantA(),
    ),
    _Variant(
      'B',
      AccessTokensVariantB.label,
      (_) => const AccessTokensVariantB(),
    ),
    _Variant(
      'C',
      AccessTokensVariantC.label,
      (_) => const AccessTokensVariantC(),
    ),
  ],
  ProtoPage.apps: [
    _Variant('A', LinkedAppsVariantA.label, (_) => const LinkedAppsVariantA()),
    _Variant('B', LinkedAppsVariantB.label, (_) => const LinkedAppsVariantB()),
  ],
};

String _pageLabel(ProtoPage page) =>
    page == ProtoPage.tokens ? '存取權杖' : '已連結的應用';

/// 宿主：[initialPage]／[initialVariant] 來自 web 的 `?page=&variant=` 或
/// `--dart-define=PROTO_PAGE=…`／`PROTO_VARIANT=…`。
class Prototype1767App extends StatefulWidget {
  const Prototype1767App({
    super.key,
    this.initialPage = ProtoPage.tokens,
    this.initialVariant = 'A',
    this.themeMode = ThemeMode.system,
    this.openPageOnStart = true,
    this.themeTransform,
  });

  final ProtoPage initialPage;
  final String initialVariant;
  final ThemeMode themeMode;

  /// true：啟動後直接推進該頁；false：停在模擬的「安全性」設定頁。
  final bool openPageOnStart;

  /// 截圖測試用：flutter_tester 遇到沒指定 fontFamily 的文字會畫成方塊，
  /// 由測試補上字型；實機走系統字，不需要。
  final ThemeData Function(ThemeData theme)? themeTransform;

  @override
  State<Prototype1767App> createState() => _Prototype1767AppState();
}

class _Prototype1767AppState extends State<Prototype1767App> {
  late ProtoPage _page = widget.initialPage;
  late int _index = _indexOf(widget.initialPage, widget.initialVariant);

  static int _indexOf(ProtoPage page, String key) {
    final i = _variants[page]!.indexWhere((v) => v.key == key.toUpperCase());
    return i < 0 ? 0 : i;
  }

  List<_Variant> get _list => _variants[_page]!;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // 輸入框有焦點時不攔方向鍵。
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return false;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _cycle(-1);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _cycle(1);
      return true;
    }
    return false;
  }

  void _cycle(int delta) {
    setState(() => _index = (_index + delta) % _list.length);
  }

  void _togglePage() {
    setState(() {
      _page = _page == ProtoPage.tokens ? ProtoPage.apps : ProtoPage.tokens;
      _index = 0;
    });
  }

  ThemeData _theme(ThemeData base) => widget.themeTransform?.call(base) ?? base;

  @override
  Widget build(BuildContext context) {
    final variant = _list[_index];
    return MaterialApp(
      // 換頁或換變體時整棵重建，導覽堆疊回到起點。
      key: ValueKey('${_page.name}-${variant.key}'),
      title: 'Tripline prototype #1767',
      debugShowCheckedModeBanner: false,
      theme: _theme(AppTheme.light()),
      darkTheme: _theme(AppTheme.dark()),
      themeMode: widget.themeMode,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'TW')],
      locale: const Locale('zh', 'TW'),
      home: _MockSecuritySettings(
        page: _page,
        variant: variant,
        openOnStart: widget.openPageOnStart,
      ),
      builder: (context, child) => Stack(
        children: [
          child ?? const SizedBox.shrink(),
          if (!kReleaseMode)
            _PrototypeSwitcher(
              pageLabel: _pageLabel(_page),
              variantKey: variant.key,
              variantLabel: variant.label,
              onPrev: () => _cycle(-1),
              onNext: () => _cycle(1),
              onTogglePage: _togglePage,
            ),
        ],
      ),
    );
  }
}

/// 模擬 Account sheet 的「安全性」群組，讓變體貼著真實入口被比較。
class _MockSecuritySettings extends StatefulWidget {
  const _MockSecuritySettings({
    required this.page,
    required this.variant,
    required this.openOnStart,
  });

  final ProtoPage page;
  final _Variant variant;
  final bool openOnStart;

  @override
  State<_MockSecuritySettings> createState() => _MockSecuritySettingsState();
}

class _MockSecuritySettingsState extends State<_MockSecuritySettings> {
  @override
  void initState() {
    super.initState();
    if (widget.openOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_open(widget.page));
      });
    }
  }

  Future<void> _open(ProtoPage page) async {
    if (page != widget.page) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: widget.variant.builder));
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.page;
    return Scaffold(
      appBar: const TpAppBar(role: TpAppBarRole.standalone, title: Text('帳號')),
      body: ListView(
        children: [
          TpSettingsGroup(
            title: '安全性',
            children: [
              const TpSettingsRow(
                leading: Icon(CupertinoIcons.lock),
                title: '變更密碼',
              ),
              const TpSettingsRow(
                leading: Icon(CupertinoIcons.device_phone_portrait),
                title: '登入裝置',
              ),
              TpSettingsRow(
                leading: const Icon(CupertinoIcons.lock_shield),
                title: '存取權杖',
                onTap: current == ProtoPage.tokens
                    ? () => unawaited(_open(ProtoPage.tokens))
                    : null,
              ),
              TpSettingsRow(
                leading: const Icon(CupertinoIcons.square_grid_2x2),
                title: '已連結的應用',
                onTap: current == ProtoPage.apps
                    ? () => unawaited(_open(ProtoPage.apps))
                    : null,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s7),
            child: Text(
              'PROTOTYPE #1767：入口位置僅供脈絡，不在本次簽核範圍。'
              '用底部切換列換頁與變體。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 底部置中的高對比膠囊：‹ 變體 ›＋換頁。刻意不像 App 的一部分。
class _PrototypeSwitcher extends StatelessWidget {
  const _PrototypeSwitcher({
    required this.pageLabel,
    required this.variantKey,
    required this.variantLabel,
    required this.onPrev,
    required this.onNext,
    required this.onTogglePage,
  });

  final String pageLabel;
  final String variantKey;
  final String variantLabel;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onTogglePage;

  @override
  Widget build(BuildContext context) {
    const fg = Color(0xFFFFFFFF);
    const textStyle = TextStyle(
      color: fg,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.none,
    );
    Widget button(IconData icon, String label, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 40,
          child: Icon(icon, color: fg, size: 18),
        ),
      ),
    );
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.paddingOf(context).bottom + 12,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Material(
            color: const Color(0xE6111111),
            shape: const StadiumBorder(
              side: BorderSide(color: Color(0xFFFF2D95), width: 2),
            ),
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  button(CupertinoIcons.chevron_left, '上一個變體', onPrev),
                  Flexible(
                    child: Text(
                      '$pageLabel $variantKey · $variantLabel',
                      style: textStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  button(CupertinoIcons.chevron_right, '下一個變體', onNext),
                  Container(
                    width: 1,
                    height: 20,
                    color: const Color(0x66FFFFFF),
                  ),
                  button(
                    CupertinoIcons.arrow_2_squarepath,
                    '切換頁面',
                    onTogglePage,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
