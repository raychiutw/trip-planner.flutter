import 'dart:async';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../app/accessibility_scope.dart';
import '../theme/tokens.dart';
import 'tp_app_bar.dart';
import 'tp_glass_surface.dart';

enum TpRootTitleMode { inline, large, anchored }

@immutable
class TpRootHeaderConfig {
  const TpRootHeaderConfig({
    required this.title,
    this.leading,
    this.actions = const <Widget>[],
    this.showAccount = true,
    this.titleMode = TpRootTitleMode.inline,
    this.largeTitleSubtitle,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final bool showAccount;
  final TpRootTitleMode titleMode;
  final Widget? largeTitleSubtitle;
}

const double tpRootLargeTitleFontSize = 34;

class _TpRootTitleScope extends InheritedWidget {
  const _TpRootTitleScope({
    required this.config,
    required this.anchorPassed,
    required this.scaffoldKey,
    required super.child,
  });

  final TpRootHeaderConfig config;
  final _TpRootTitleController anchorPassed;
  final GlobalKey scaffoldKey;

  static _TpRootTitleScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TpRootTitleScope>();

  @override
  bool updateShouldNotify(_TpRootTitleScope oldWidget) =>
      config != oldWidget.config ||
      anchorPassed != oldWidget.anchorPassed ||
      scaffoldKey != oldWidget.scaffoldKey;
}

class _TpRootTitleController extends ChangeNotifier {
  final _anchors = <Object, bool>{};
  var _disposed = false;

  bool? get passed =>
      _anchors.isEmpty ? null : _anchors.values.every((value) => value);

  void report(Object anchor, bool passed) {
    if (_anchors[anchor] == passed) return;
    _anchors[anchor] = passed;
    notifyListeners();
  }

  void remove(Object anchor) {
    if (_anchors.remove(anchor) == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class TpRootTitleAnchor extends StatefulWidget {
  const TpRootTitleAnchor({super.key, required this.child});

  final Widget child;

  @override
  State<TpRootTitleAnchor> createState() => _TpRootTitleAnchorState();
}

class _TpRootTitleAnchorState extends State<TpRootTitleAnchor> {
  _TpRootTitleScope? _scope;
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _TpRootTitleScope.maybeOf(context);
    if (!identical(scope?.anchorPassed, _scope?.anchorPassed)) {
      _scope?.anchorPassed.remove(this);
    }
    _scope = scope;
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_scheduleMeasure);
      _position = position?..addListener(_scheduleMeasure);
    }
    _scheduleMeasure();
  }

  var _measureScheduled = false;

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      _measure();
    });
  }

  void _measure() {
    final scope = _scope;
    if (!mounted || scope == null) return;
    final box = context.findRenderObject() as RenderBox?;
    final scaffold =
        scope.scaffoldKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || scaffold == null) return;
    final bottom = box
        .localToGlobal(Offset(0, box.size.height), ancestor: scaffold)
        .dy;
    scope.anchorPassed.report(
      this,
      bottom <= TpRootGeometry.headerBottom(context),
    );
  }

  @override
  void dispose() {
    _position?.removeListener(_scheduleMeasure);
    _scope?.anchorPassed.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TpRootLargeTitle extends StatelessWidget {
  const _TpRootLargeTitle({required this.title, this.subtitle});

  final Widget title;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpRootTitleAnchor(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s5,
          0,
          TpSpacing.s5,
          TpSpacing.s2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              key: const ValueKey('tp-root-large-title'),
              header: true,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: TpHeaderTitle.maxScaleFactor,
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: tpRootLargeTitleFontSize,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: theme.colorScheme.onSurface,
                  ),
                  child: title,
                ),
              ),
            ),
            ?subtitle,
          ],
        ),
      ),
    );
  }
}

abstract final class TpRootGeometry {
  static const double topGap = 8;
  static const double horizontalInset = 16;
  static const double headerHeight = 64;
  static const double headerContentInset = 16;
  static const double actionGap = 8;

  static double headerTop(BuildContext context) =>
      MediaQuery.paddingOf(context).top + topGap;

  static double headerBottom(BuildContext context) =>
      headerTop(context) + headerHeight;

  /// 帶狀遮蔽在膠囊下緣之外多留的羽化長度。
  ///
  /// 刻意等於 header 下方既有的 8pt 排版溝槽：日期選擇軌這類 chrome 就坐在
  /// `headerBottom + TpSpacing.s2`，帶剛好收在它的上緣 —— chrome 不會被遮蔽
  /// 層糊掉，內容（起點在 `initialContentTop`）也還在帶外，靜止時是清晰的。
  static const double bandFeather = TpSpacing.s2;

  /// 帶狀遮蔽的下緣。從畫面最頂（含狀態列）一路蓋到這裡。
  static double bandBottom(BuildContext context) =>
      headerBottom(context) + bandFeather;

  static double initialContentTop(BuildContext context) =>
      headerBottom(context) + TpSpacing.s3;
}

/// root 遮蔽帶的模糊強度、衰減與淡出往帶外延伸的距離（DESIGN §16.2）。
abstract final class TpRootBandMaterial {
  static const double maxSigma = 24;
  static const double falloff = 0.6;
  static const double fadeExtension = TpSpacing.s4;
}

/// 釘選在 header 下方的控制列（如 Day selector）後方的遮蔽帶：
/// 頂端到 [accessoryBottom] 為實色，其下 [featherExtent] 淡出。
class TpRootPinnedAccessoryBand extends StatelessWidget {
  const TpRootPinnedAccessoryBand({
    super.key,
    required this.accessoryBottom,
    required this.featherExtent,
  });

  final double accessoryBottom;
  final double featherExtent;

  @override
  Widget build(BuildContext context) => _TpRootBand(
    edge: _TpBandEdge.top,
    onMedia: TpMediaBackdropScope.of(context),
    solidExtent: accessoryBottom,
    featherExtent: featherExtent,
    style: GlassScrollEdgeStyle.hard,
  );
}

/// 告訴子樹底部分頁列目前是否顯示；未包這層時視為顯示。
class TpRootBottomTabsScope extends InheritedWidget {
  const TpRootBottomTabsScope({
    super.key,
    required this.visible,
    required super.child,
  });

  final bool visible;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TpRootBottomTabsScope>()
          ?.visible ??
      true;

  @override
  bool updateShouldNotify(TpRootBottomTabsScope oldWidget) =>
      visible != oldWidget.visible;
}

class TpRootScaffold extends StatefulWidget {
  const TpRootScaffold({super.key, required this.header, required this.body});

  final TpRootHeaderConfig header;
  final Widget body;

  @override
  State<TpRootScaffold> createState() => _TpRootScaffoldState();
}

class _TpRootScaffoldState extends State<TpRootScaffold> {
  final _anchorPassed = _TpRootTitleController();
  final _stackKey = GlobalKey();

  @override
  void dispose() {
    _anchorPassed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    final body = widget.body;
    final onMedia = TpMediaBackdropScope.of(context);
    // 鍵盤開啟時 root tab 會隱藏（見 AppShell），遮蔽帶跟著收掉；否則 Scaffold
    // 把 body 縮到鍵盤上緣，帶會貼在鍵盤上方，把輸入列糊成一團。
    // 外層 AppShell 的 Scaffold 已吃掉 MediaQuery 的 viewInsets，這裡要讀 View。
    final keyboardOpen = View.of(context).viewInsets.bottom > 0;
    final bottomTabsVisible = TpRootBottomTabsScope.of(context);
    return _TpRootTitleScope(
      config: header,
      anchorPassed: _anchorPassed,
      scaffoldKey: _stackKey,
      child: Scaffold(
        extendBody: true,
        body: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(child: body),
            // 遮蔽層夾在內容與膠囊之間：它只取樣底下的內容，膠囊畫在它之上，
            // 所以膠囊自己不會被糊到。六個 root 畫面共用這一條，不是 opt-in。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: TpRootGeometry.bandBottom(context),
              child: _TpRootBand(
                key: const ValueKey('tp-root-header-band'),
                edge: _TpBandEdge.top,
                onMedia: onMedia,
                solidExtent: TpRootGeometry.headerBottom(context),
                featherExtent: TpRootGeometry.bandFeather,
              ),
            ),
            // 底部同一套。root tab bar 自己是玻璃，但玻璃只糊它蓋住的那一塊，
            // 而且 shader 的模糊在模擬器上不渲染 —— 內容照樣清晰地穿過 tab bar
            // 與「行程」「地圖」的文字疊在一起（#167 之後的真機與模擬器皆可見）。
            // 帶狀遮蔽是內容側的處理，與 tab bar 自己的材質不互相取代。
            if (!keyboardOpen && bottomTabsVisible)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height:
                    TpRootTabGeometry.clearance(context) +
                    TpRootTabGeometry.bandExtraHeight,
                child: _TpRootBand(
                  key: const ValueKey('tp-root-tab-band'),
                  edge: _TpBandEdge.bottom,
                  onMedia: onMedia,
                  solidExtent:
                      TpRootTabGeometry.clearance(context) +
                      TpRootTabGeometry.bandExtraHeight,
                  featherExtent: 0,
                ),
              ),
            Positioned(
              top: TpRootGeometry.headerTop(context),
              left: TpRootGeometry.horizontalInset,
              right: TpRootGeometry.horizontalInset,
              child: ListenableBuilder(
                listenable: _anchorPassed,
                builder: (context, _) => TpRootGlassHeader(
                  config: header,
                  showTitle:
                      header.titleMode == TpRootTitleMode.inline ||
                      (_anchorPassed.passed ?? true),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TpRootGlassHeader extends StatelessWidget {
  const TpRootGlassHeader({
    super.key,
    required this.config,
    this.showTitle = true,
  });

  final TpRootHeaderConfig config;

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    assert(
      config.actions.length <= 2 &&
          (config.actions.length <= 1 ||
              tpActionsIncludeMoreMenu(config.actions)),
      'Root headers support one direct action; extra actions use More.',
    );
    // **每個控制項各自成膠囊，不是一整片玻璃板。**
    //
    // iOS 26 的頂部只有按鈕群是玻璃，標題與背景之間沒有玻璃板 —— WWDC25
    // 明講玻璃不取樣玻璃。原本這裡是一整片 64pt 的玻璃板，裡面又塞了標題與
    // 數顆玻璃圓鈕（動作與頭像本來就各自是 `TpToolbarGlassButton`），
    // 玻璃疊玻璃。#111 把這一條列為「本 app 與 iOS 26 觀感差距最大的結構
    // 決定」並暫時擱置，ADR-0004 決定處理。
    //
    // 拆開後返回、動作與頭像各自一顆圓鈕，標題是 bar 上的純文字（#1885），
    // 中間的空隙直接透出底下的內容。
    final actions = [
      for (var index = 0; index < config.actions.length; index++)
        KeyedSubtree(
          key: ValueKey('tp-root-header-action-$index'),
          child: config.actions[index],
        ),
    ];
    bool isPrimary(KeyedSubtree action) =>
        action.child is TpToolbarPrimaryIconButton;
    final trailing = <Widget>[
      ...actions.where((action) => !isPrimary(action)),
      if (config.showAccount) const TpAccountAvatarButton(),
      ...actions.where(isPrimary),
    ];
    return SizedBox(
      key: const ValueKey('tp-root-glass-header'),
      height: TpRootGeometry.headerHeight,
      child: NavigationToolbar(
        middleSpacing: TpSpacing.s2,
        leading: config.leading == null
            ? null
            : Align(
                widthFactor: 1,
                child: SizedBox.square(
                  key: const ValueKey('tp-root-header-leading'),
                  dimension: TpSpacing.tapMin,
                  child: config.leading,
                ),
              ),
        middle: showTitle
            ? _TpRootInlineTitle(
                fadeIn: config.titleMode != TpRootTitleMode.inline,
                child: TpHeaderTitle(
                  key: const ValueKey('tp-root-header-title'),
                  child: config.title,
                ),
              )
            : null,
        trailing: trailing.isEmpty
            ? null
            : TpHeaderActionRow(children: trailing),
      ),
    );
  }
}

class _TpRootInlineTitle extends StatelessWidget {
  const _TpRootInlineTitle({required this.fadeIn, required this.child});

  final bool fadeIn;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: fadeIn ? 0 : 1, end: 1),
    duration: TpMotion.resolve(context, TpMotion.fast),
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: child,
  );
}

/// 已選取的 root tab 再次被點選時，通知目前作用中的 root branch。
class TpRootReselectScope extends InheritedNotifier<ValueNotifier<int>> {
  const TpRootReselectScope({
    super.key,
    required ValueNotifier<int> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static ValueNotifier<int>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TpRootReselectScope>()
      ?.notifier;
}

class TpRootScrollView extends StatefulWidget {
  const TpRootScrollView({
    super.key,
    required this.slivers,
    this.onRefresh,
    this.controller,
    this.physics = const AlwaysScrollableScrollPhysics(),
  });

  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final ScrollPhysics physics;

  @override
  State<TpRootScrollView> createState() => _TpRootScrollViewState();
}

class _TpRootScrollViewState extends State<TpRootScrollView> {
  ScrollController? _fallbackController;
  ValueNotifier<int>? _reselects;
  var _active = true;

  ScrollController get _controller =>
      widget.controller ?? (_fallbackController ??= ScrollController());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    final next = TpRootReselectScope.maybeOf(context);
    if (next == _reselects) return;
    _reselects?.removeListener(_scrollToTop);
    _reselects = next?..addListener(_scrollToTop);
  }

  @override
  void didUpdateWidget(covariant TpRootScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == null && widget.controller != null) {
      _fallbackController?.dispose();
      _fallbackController = null;
    }
  }

  void _scrollToTop() {
    if (!_active || !_controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(0);
      return;
    }
    unawaited(
      _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  void dispose() {
    _reselects?.removeListener(_scrollToTop);
    _fallbackController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = _TpRootTitleScope.maybeOf(context)?.config;
    final scrollView = CustomScrollView(
      key: const ValueKey('tp-root-scroll-view'),
      controller: _controller,
      physics: widget.physics,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(height: TpRootGeometry.initialContentTop(context)),
        ),
        if (header != null && header.titleMode == TpRootTitleMode.large)
          SliverToBoxAdapter(
            child: _TpRootLargeTitle(
              title: header.title,
              subtitle: header.largeTitleSubtitle,
            ),
          ),
        ...widget.slivers,
        SliverToBoxAdapter(
          child: SizedBox(
            key: const ValueKey('root-scroll-bottom-inset'),
            height:
                TpRootTabGeometry.clearance(context) +
                TpRootTabGeometry.bandExtraHeight,
          ),
        ),
      ],
    );
    return widget.onRefresh == null
        ? scrollView
        : RefreshIndicator.adaptive(
            onRefresh: widget.onRefresh!,
            child: scrollView,
          );
  }
}

enum _TpBandEdge { top, bottom }

/// 套件接手上下 edge 的漸進模糊與淡出，App 保留內容層級與無障礙整合。
class _TpRootBand extends StatelessWidget {
  const _TpRootBand({
    super.key,
    required this.edge,
    required this.onMedia,
    required this.solidExtent,
    required this.featherExtent,
    this.style = GlassScrollEdgeStyle.soft,
  });

  final _TpBandEdge edge;
  final bool onMedia;
  final double solidExtent;
  final double featherExtent;
  final GlassScrollEdgeStyle style;

  bool get _top => edge == _TpBandEdge.top;

  @override
  Widget build(BuildContext context) {
    final opaqueFallback =
        MediaQuery.highContrastOf(context) ||
        AppAccessibilityScope.reduceTransparencyOf(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final height = solidExtent + featherExtent;
    if (opaqueFallback) {
      // 套件 blur 與 soft effect 不會自行回應 App 的降低透明度。
      // 頂部保留狀態列至控制項的不透明區，底部整條遮住 tab 下的內容。
      return IgnorePointer(
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: _top ? solidExtent : height,
              child: ColoredBox(color: background),
            ),
            if (_top && featherExtent > 0)
              Positioned(
                top: solidExtent,
                left: 0,
                right: 0,
                height: featherExtent,
                child: GlassScrollEdgeEffect(
                  fadeBottom: false,
                  topFadeHeight: featherExtent,
                  fadeColor: background,
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        ),
      );
    }
    final fadeColor = onMedia
        ? Colors.black.withValues(alpha: tpMediaScrimOpacity)
        : background;
    final blur = ProgressiveBlur(
      maxSigma: TpRootBandMaterial.maxSigma,
      falloff: TpRootBandMaterial.falloff,
      direction: _top
          ? ProgressiveBlurDirection.topToBottom
          : ProgressiveBlurDirection.bottomToTop,
    );
    if (style == GlassScrollEdgeStyle.hard) {
      return IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            blur,
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    fadeColor,
                    fadeColor,
                    fadeColor.withValues(alpha: 0),
                  ],
                  stops: [0, height == 0 ? 1 : solidExtent / height, 1],
                ),
              ),
            ),
          ],
        ),
      );
    }
    final fadeHeight = height + TpRootBandMaterial.fadeExtension;
    return IgnorePointer(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ProgressiveBlur 本身裁切 route 邊界；放在淡出之下、控制項之下，
          // 不讓標題和動作參與 backdrop 取樣。材質參數見 TpRootBandMaterial。
          Positioned.fill(child: blur),
          Positioned(
            top: _top ? 0 : null,
            bottom: _top ? null : 0,
            left: 0,
            right: 0,
            height: fadeHeight,
            child: GlassScrollEdgeEffect(
              fadeTop: _top,
              fadeBottom: !_top,
              topFadeHeight: fadeHeight,
              bottomFadeHeight: fadeHeight,
              fadeColor: fadeColor,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}
