import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../app/accessibility_scope.dart';
import '../theme/tokens.dart';
import 'tp_activity_indicator.dart';

/// 「這一段子樹在媒體背景上」(照片或地圖圖磚)的唯一宣告點。
///
/// 由地圖 route / root shell 設定一次;浮動 header、root tab bar、bottom
/// accessory 各自讀它,不再用參數手傳 bool、也不用 tab 索引猜。缺席 = 非媒體。
///
/// 已知差異:root tab bar 掛在 shell 那一層,讀到的是 shell 依分支宣告的值;
/// root 地圖的空 / 載入 / 錯誤狀態把 header 蓋回非媒體,tab bar 仍是媒體樣式
/// (master 用索引判斷時就如此,依 ADR-0001 要真機目視才決定要不要改)。
class TpMediaBackdropScope extends InheritedWidget {
  const TpMediaBackdropScope({
    super.key,
    required this.onMedia,
    required super.child,
  });

  final bool onMedia;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TpMediaBackdropScope>()
          ?.onMedia ??
      false;

  @override
  bool updateShouldNotify(TpMediaBackdropScope oldWidget) =>
      oldWidget.onMedia != onMedia;
}

/// 依 Increased Contrast 與 Reduce Transparency 的個別系統狀態，
/// 將任一 glass recipe 收斂為相同的不透明、無 blur accessibility fallback。
LiquidGlassSettings tpResolveGlassSettings(
  BuildContext context,
  LiquidGlassSettings settings, {
  Color? opaqueColor,
}) {
  if (!_usesOpaqueGlass(context)) return settings;

  final fallback =
      (opaqueColor ?? Theme.of(context).colorScheme.surfaceContainerLow)
          .withValues(alpha: 1);
  return settings.copyWith(
    glassColor: fallback,
    backerColor: fallback,
    platformViewFallbackColor: fallback,
    thickness: 0,
    blur: 0,
    chromaticAberration: 0,
    lightIntensity: 0,
    ambientStrength: 0,
    // `ambientRim` 先前漏在這串之外，fallback 仍帶著材質的邊緣光參數 ——
    // 與「收斂為不透明、無 blur」的意圖不一致，一併歸零。
    ambientRim: 0,
    fresnelStrength: 0,
    whitenStrength: 0,
    edgeAbsorption: 0,
    refractiveIndex: 1,
    saturation: 1,
    glowIntensity: 0,
    standardOpacityMultiplier: 1,
    shadowElevation: 0,
  );
}

/// 選單面板的模糊半徑；導覽玻璃預設 4–5 會讓後方標題字形穿透。
const double tpMenuGlassBlur = 24;

/// 選單與導覽玻璃同色系但更不透明：文字多，要壓得住後方標題。
LiquidGlassSettings tpMenuGlassSettings(BuildContext context) {
  final color = Theme.of(context).colorScheme.menuGlass;
  return tpResolveGlassSettings(
    context,
    tpNavigationGlassSettings(context).copyWith(
      glassColor: color,
      platformViewFallbackColor: color,
      blur: tpMenuGlassBlur,
    ),
  );
}

/// sheet 面板：內容層要和頁面同色，不讓底下的畫面改變色票。
LiquidGlassSettings tpSheetGlassSettings(BuildContext context) {
  final surface = Theme.of(context).colorScheme.surface;
  return tpResolveGlassSettings(
    context,
    tpNavigationGlassSettings(
      context,
    ).copyWith(glassColor: surface, platformViewFallbackColor: surface),
    opaqueColor: surface,
  );
}

/// 玻璃上的字符與文字。玻璃底色跟著 App 的深淺，且不透明到在任何圖磚上都可讀，
/// 所以地圖上與其他頁面用同一組前景。
Color tpBarForeground(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface;

Color tpBarSecondaryForeground(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;

/// 一般模式**不描邊**；「提高對比」才補一條明顯的實心邊。
///
/// 一般模式的邊緣交給套件預設；只在提高對比時補邊界。
/// 舊 shader 的邊緣強度校準歷史保留於 ADR-0004。
class TpGlassEdge extends StatelessWidget {
  const TpGlassEdge({
    super.key,
    required this.borderRadius,
    required this.child,
  });

  final double borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    foregroundDecoration: ShapeDecoration(
      shape: LiquidRoundedSuperellipse(
        borderRadius: borderRadius,
        side: BorderSide(color: tpGlassEdgeColor(context)),
      ),
    ),
    child: child,
  );
}

Color tpGlassEdgeColor(BuildContext context) {
  if (!MediaQuery.highContrastOf(context)) return Colors.transparent;
  return Theme.of(context).colorScheme.outline;
}

/// 套件預設 1.0 的全周 Fresnel 亮環在深色真機量到 Apple 參考的 1.2～2 倍；
/// 減半後 premium 的環幾乎沒變，主要來源是下面的 lightIntensity（#319）。
const double tpNavigationFresnelStrength = 0.5;

/// premium 的邊緣高光 ∝ lightIntensity 且反方向也亮（寫死 0.8）；theme 預設的
/// 0.35 倍讓最強一側落到 Apple 參考頂緣量級，standard 路徑幾乎無感（DESIGN §16.2）。
const double tpNavigationLightIntensityScale = 0.35;

/// standard 路徑的環由套件常數主導，edgeAbsorption 是其末端唯一公開的 rim 壓低項；
/// 只在深色套用，premium 在淺色白底會刻出暗框（DESIGN §16.2）。
const double tpNavigationDarkEdgeAbsorption = 0.3;

const double tpNavigationGlassBlur = 10;

LiquidGlassSettings tpNavigationGlassSettings(BuildContext context) {
  final packageDefaults =
      GlassThemeData.of(
        context,
      ).settingsFor(context)?.applyTo(const LiquidGlassSettings()) ??
      const LiquidGlassSettings();
  final scheme = Theme.of(context).colorScheme;
  final settings = packageDefaults.copyWith(
    glassColor: scheme.glass,
    platformViewFallbackColor: scheme.glass,
    blur: tpNavigationGlassBlur,
    fresnelStrength: math.min(
      packageDefaults.fresnelStrength,
      tpNavigationFresnelStrength,
    ),
    lightIntensity:
        packageDefaults.lightIntensity * tpNavigationLightIntensityScale,
    edgeAbsorption: scheme.brightness == Brightness.dark
        ? tpNavigationDarkEdgeAbsorption
        : packageDefaults.edgeAbsorption,
  );
  return tpResolveGlassSettings(context, settings);
}

/// 無障礙狀態明確走無 shader 材質；1.x 的 blur: 0 仍保留光學效果。
GlassQuality? tpGlassQuality(BuildContext context) =>
    _usesOpaqueGlass(context) ? GlassQuality.minimal : null;

bool _usesOpaqueGlass(BuildContext context) =>
    MediaQuery.highContrastOf(context) ||
    AppAccessibilityScope.reduceTransparencyOf(context);

/// 所有導覽角色共用的配對決策；光學值仍由既有設定函式提供。
class _TpNavigationGlassAppearance {
  _TpNavigationGlassAppearance(BuildContext context)
    : onMedia = TpMediaBackdropScope.of(context),
      quality = tpGlassQuality(context),
      edgeColor = tpGlassEdgeColor(context),
      settings = tpNavigationGlassSettings(context),
      foreground = tpBarForeground(context),
      selectedForeground = Theme.of(context).colorScheme.primary,
      indicatorColor = Theme.of(context).colorScheme.primaryContainer;

  final bool onMedia;
  final GlassQuality? quality;
  final Color edgeColor;
  final LiquidGlassSettings settings;
  final Color foreground;
  final Color selectedForeground;
  final Color indicatorColor;

  Widget wrapForeground(Widget child, {bool selected = false}) =>
      IconTheme.merge(
        data: IconThemeData(color: selected ? selectedForeground : foreground),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: selected ? selectedForeground : foreground),
          child: child,
        ),
      );
}

/// root tab 的材質、選取底與前景成套組裝；套件保留上下兩種配置與指標互動。
/// 呼叫端只提供分頁內容、選取與操作，鍵盤及讀屏 adapter 仍由 root tab 持有。
class TpNavigationGlassTabBar extends StatelessWidget {
  const TpNavigationGlassTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.inline = false,
  });

  final List<GlassTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appearance = _TpNavigationGlassAppearance(context);
    final selectedLabelStyle = theme.textTheme.labelSmall?.copyWith(
      color: appearance.selectedForeground,
      fontWeight: FontWeight.w700,
      fontSize: TpRootTabGeometry.labelFontSize,
      height: TpRootTabGeometry.labelLineHeight,
    );
    final unselectedLabelStyle = theme.textTheme.labelSmall?.copyWith(
      color: appearance.foreground,
      fontWeight: FontWeight.w500,
      fontSize: TpRootTabGeometry.labelFontSize,
      height: TpRootTabGeometry.labelLineHeight,
    );
    final indicatorSettings = tpResolveGlassSettings(
      context,
      appearance.settings,
      opaqueColor: appearance.indicatorColor,
    );
    return inline
        ? GlassTabBar.inline(
            tabs: tabs,
            selectedIndex: selectedIndex,
            onTabSelected: onSelected,
            barHeight: TpRootTabGeometry.barHeight(context),
            barBorderRadius: 32,
            iconSize: TpRootTabGeometry.iconSize,
            iconLabelSpacing: TpRootTabGeometry.iconLabelSpacing,
            horizontalPadding: 0,
            verticalPadding: 0,
            settings: appearance.settings,
            selectedIconColor: appearance.selectedForeground,
            selectedLabelColor: appearance.selectedForeground,
            unselectedIconColor: appearance.foreground,
            unselectedLabelColor: appearance.foreground,
            selectedLabelStyle: selectedLabelStyle,
            unselectedLabelStyle: unselectedLabelStyle,
            indicatorColor: appearance.indicatorColor,
            indicatorSettings: indicatorSettings,
            quality: appearance.quality,
            platformViewBackdrop: appearance.onMedia,
          )
        : GlassTabBar.bottom(
            iconSize: TpRootTabGeometry.iconSize,
            iconLabelSpacing: TpRootTabGeometry.iconLabelSpacing,
            barHeight: TpRootTabGeometry.barHeight(context),
            tabs: tabs,
            selectedIndex: selectedIndex,
            onTabSelected: onSelected,
            horizontalPadding: 0,
            verticalPadding: 0,
            settings: appearance.settings,
            selectedIconColor: appearance.selectedForeground,
            selectedLabelColor: appearance.selectedForeground,
            unselectedIconColor: appearance.foreground,
            unselectedLabelColor: appearance.foreground,
            selectedLabelStyle: selectedLabelStyle,
            unselectedLabelStyle: unselectedLabelStyle,
            indicatorColor: appearance.indicatorColor,
            indicatorSettings: indicatorSettings,
            quality: appearance.quality,
            platformViewBackdrop: appearance.onMedia,
          );
  }
}

/// 日期選擇器的中性軌道、選取底與前景成套組裝，不外包第二層玻璃。
/// 選項內容與再次選取 adapter 由呼叫端提供；套件負責欄寬、捲動與選取。
class TpNavigationGlassSelector extends StatelessWidget {
  const TpNavigationGlassSelector({
    super.key,
    required this.segments,
    required this.selectedIndex,
    required this.onSelected,
    required this.height,
    required this.scrollController,
  });

  final List<GlassSegment> segments;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double height;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final appearance = _TpNavigationGlassAppearance(context);
    return TpGlassEdge(
      borderRadius: height / 2,
      child: GlassSegmentedControl.scrollable(
        segments: [
          for (final (index, segment) in segments.indexed)
            GlassSegment(
              id: segment.id,
              label: segment.label,
              semanticLabel: segment.semanticLabel,
              tooltip: segment.tooltip,
              enabled: segment.enabled,
              icon: segment.icon == null
                  ? null
                  : appearance.wrapForeground(
                      segment.icon!,
                      selected: index == selectedIndex,
                    ),
            ),
        ],
        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
        onSegmentSelected: onSelected,
        labelPadding: EdgeInsets.zero,
        height: height,
        scrollController: scrollController,
        selectionAlignment: SegmentSelectionAlignment.center,
        dragBehavior: SegmentDragBehavior.scroll,
        indicatorColor: appearance.indicatorColor,
        backgroundColor: appearance.settings.glassColor,
        settings: appearance.settings,
        quality: appearance.quality,
        useOwnLayer: true,
      ),
    );
  }
}

/// 浮動 header 行程下拉的玻璃膠囊；呼叫端只保留內容與自然寬度留白。
class TpNavigationGlassTitleSurface extends StatelessWidget {
  const TpNavigationGlassTitleSurface({
    super.key,
    required this.padding,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final appearance = _TpNavigationGlassAppearance(context);
    return TpGlassSurface(
      platformViewBackdrop: appearance.onMedia,
      glassSettings: appearance.settings,
      borderRadius: const BorderRadius.all(
        Radius.circular(TpSpacing.tapMin / 2),
      ),
      padding: padding,
      child: appearance.wrapForeground(child),
    );
  }
}

/// 獨立導覽按鈕的 production 角色；兩者都是圓形（圓角 = 邊長一半）。
enum TpNavigationGlassButtonRole { barButton, floatingControl }

/// 將獨立圖示按鈕的材質、媒體前景與無障礙降級成套組裝。
///
/// 呼叫端只提供角色、內容與操作。媒體情境沿用 [TpMediaBackdropScope]；
/// 忙碌時保留進度與不透明底，不讓套件的 disabled 淡化整片表面。
class TpNavigationGlassButton extends StatelessWidget {
  const TpNavigationGlassButton({
    super.key,
    required this.role,
    required this.tooltip,
    required this.onPressed,
    required this.child,
    this.busy = false,
  });

  final TpNavigationGlassButtonRole role;
  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final appearance = _TpNavigationGlassAppearance(context);
    final radius = switch (role) {
      TpNavigationGlassButtonRole.barButton ||
      TpNavigationGlassButtonRole.floatingControl => TpSpacing.tapMin / 2,
    };

    return TpToolbarGlassButton._resolved(
      tooltip: tooltip,
      onPressed: onPressed,
      busy: busy,
      appearance: appearance,
      borderRadius: radius,
      child: child,
    );
  }
}

/// 固定 bar 與浮動 header 共用的標題字階、省略及語意前景。
class TpHeaderTitle extends StatelessWidget {
  const TpHeaderTitle({super.key, required this.child});

  final Widget child;

  /// 標題字級放大的上限。
  ///
  /// header 內容列固定 44pt(與兩側圓鈕等高),`headlineSmall` 放大到約 1.4 倍
  /// 就會超出而被上下裁掉半截。對標 iOS 導覽列標題在 AX 字級停止放大;
  /// 內文與控制項仍完整跟隨系統字級。
  static const maxScaleFactor = 1.3;

  @override
  Widget build(BuildContext context) {
    final foreground = tpBarForeground(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxScaleFactor,
      child: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: DefaultTextStyle.merge(
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(color: foreground),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          child: child,
        ),
      ),
    );
  }
}

/// 標記「目前在群組容器裡」，讓子按鈕不要再各自畫一片玻璃。
class _TpToolbarGroupScope extends InheritedWidget {
  const _TpToolbarGroupScope({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TpToolbarGroupScope>() !=
      null;

  @override
  bool updateShouldNotify(_TpToolbarGroupScope oldWidget) => false;
}

/// 一列上相關的動作收在同一片玻璃裡，彼此只有間距。
///
/// **不畫分隔線** —— HIG Toolbars 只提間距（SwiftUI 也只有 `ToolbarSpacer`）；
/// 分隔線是選單語彙，選單內部的分組分隔線是另一回事，仍然正確。
/// 不相關的動作各自成一顆容器，一列最多約三組。
class TpToolbarActionGroup extends StatelessWidget {
  const TpToolbarActionGroup({
    super.key,
    this.direction = Axis.horizontal,
    required this.children,
  }) : assert(children.length >= 2, '單一動作不需要群組容器');

  final Axis direction;
  final List<Widget> children;

  /// 橫式群組內按鈕之間的間距，比群組與群組之間更窄；直式各格相連。
  static const innerGap = TpSpacing.s1;

  @override
  Widget build(BuildContext context) {
    final appearance = _TpNavigationGlassAppearance(context);
    return appearance.wrapForeground(
      TpGlassEdge(
        borderRadius: 22,
        child: _TpToolbarGroupScope(
          child: GlassButtonGroup(
            key: const ValueKey('tp-toolbar-action-group'),
            direction: direction,
            showDividers: false,
            useOwnLayer: true,
            borderRadius: 22,
            settings: appearance.settings,
            quality: appearance.quality,
            platformViewBackdrop: appearance.onMedia,
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0 && direction == Axis.horizontal)
                  const SizedBox(width: innerGap),
                children[index],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Header 共用的 44pt 按鈕；材質與前景沿用媒體 scope，群組內不再畫玻璃。
/// 呼叫端只提供內容與操作，獨立圖示的角色配方在 module 內成套傳遞。
class TpToolbarGlassButton extends StatelessWidget {
  const TpToolbarGlassButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.child,
    this.busy = false,
    this.busyLabel,
  }) : _appearance = null,
       _borderRadius = 22;

  const TpToolbarGlassButton._resolved({
    required this.tooltip,
    required this.onPressed,
    required this.child,
    required this.busy,
    required _TpNavigationGlassAppearance appearance,
    required double borderRadius,
  }) : busyLabel = null,
       _appearance = appearance,
       _borderRadius = borderRadius;

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;
  final bool busy;
  final String? busyLabel;
  final _TpNavigationGlassAppearance? _appearance;
  final double _borderRadius;

  @override
  Widget build(BuildContext context) {
    final grouped = _TpToolbarGroupScope.of(context);
    final appearance = _appearance ?? _TpNavigationGlassAppearance(context);
    if (busy) {
      final indicator = SizedBox.square(
        dimension: TpSpacing.tapMin,
        child: Center(
          child: Semantics(
            liveRegion: busyLabel != null,
            label: busyLabel,
            child: TpActivityIndicator(color: appearance.foreground),
          ),
        ),
      );
      return Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Semantics(
          label: tooltip,
          button: true,
          enabled: false,
          child: grouped
              ? indicator
              : TpGlassSurface(
                  borderRadius: BorderRadius.all(
                    Radius.circular(_borderRadius),
                  ),
                  platformViewBackdrop: appearance.onMedia,
                  glassSettings: appearance.settings,
                  child: indicator,
                ),
        ),
      );
    }
    return SizedBox.square(
      dimension: TpSpacing.tapMin,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: GlassButton.custom(
          key: const ValueKey('tp-toolbar-glass-button'),
          label: tooltip,
          width: TpSpacing.tapMin,
          height: TpSpacing.tapMin,
          enabled: onPressed != null,
          onTap: onPressed ?? () {},
          // 群組提供材質，個別按鈕仍由套件處理 pointer、鍵盤與語意。
          style: grouped
              ? GlassButtonStyle.transparent
              : GlassButtonStyle.filled,
          useOwnLayer: !grouped,
          quality: appearance.quality,
          platformViewBackdrop: appearance.onMedia,
          shape: LiquidRoundedSuperellipse(
            borderRadius: _borderRadius,
            side: BorderSide(color: appearance.edgeColor),
          ),
          settings: appearance.settings,
          child: appearance.wrapForeground(child),
        ),
      ),
    );
  }
}

class TpGlassSurface extends StatelessWidget {
  const TpGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding = EdgeInsets.zero,
    this.tintColor,
    this.platformViewBackdrop = false,
    this.glassSettings,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final bool platformViewBackdrop;
  final LiquidGlassSettings? glassSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseSettings = glassSettings ?? tpNavigationGlassSettings(context);
    final resolvedSettings = tpResolveGlassSettings(
      context,
      glassSettings != null || tintColor == null
          ? baseSettings
          : baseSettings.copyWith(glassColor: tintColor),
      opaqueColor: tintColor ?? theme.colorScheme.surfaceContainerLow,
    );
    final border = tpGlassEdgeColor(context);
    final radius = borderRadius.topLeft.x;

    return TpGlassEdge(
      borderRadius: radius,
      child: GlassContainer(
        padding: padding,
        useOwnLayer: true,
        quality: tpGlassQuality(context),
        platformViewBackdrop: platformViewBackdrop,
        allowElevation: true,
        clipBehavior: Clip.antiAlias,
        shape: LiquidRoundedSuperellipse(
          borderRadius: radius,
          side: BorderSide(color: border),
        ),
        settings: resolvedSettings,
        child: child,
      ),
    );
  }
}
