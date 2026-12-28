import 'package:flutter/material.dart';

/// 淺色色票，與 Web 共用（DESIGN.md §4.3「色彩」）。
abstract final class TpSystemColorsLight {
  static const tint = Color(0xFF8A6038);
  static const onTint = Color(0xFFFDF9F2);

  /// 前景文字、圖示與選中字。
  static const tintDeep = Color(0xFF6A4826);

  /// 選中底。
  static const tintBackground = Color(0xFFEBDDCB);
  static const hero = Color(0xFFE9D8C1);

  /// 頁面底。
  static const background = Color(0xFFF4EDE3);

  /// 卡片底。
  static const secondary = Color(0xFFFDF9F2);

  /// 灰底：次要按鈕、篩選標籤、分段軌道。
  static const tertiary = Color(0xFFE4DACD);

  /// 比 [tertiary] 再深一階的填充，骨架屏的條紋用。
  static const quaternary = Color(0xFFDCCFC0);
  static const hover = Color(0x0F2A1F18);

  static const label = Color(0xFF2A1F18);
  static const secondaryLabel = Color(0xFF655241);
  static const secondaryLabelHighContrast = Color(0xFF463628);
  static const separator = Color(0xFFDCCFBD);
  static const opaqueSeparator = Color(0xFF8F7A65);

  static const destructive = Color(0xFFB3261E);
  static const destructiveBackground = Color(0xFFFBE3DE);

  static const disabled = Color(0x66655241);
  static const overlay = Color(0x522A1F18);

  /// 導覽玻璃與選單的底色；在任何地圖圖磚上都要讓文字達 4.5:1。
  static const glass = Color(0xE6FDF9F2);
  static const menuGlass = Color(0xF5FDF9F2);
}

/// 深色色票，語意層級與淺色相同。
abstract final class TpSystemColorsDark {
  static const tint = Color(0xFFD0A576);
  static const onTint = Color(0xFF21170F);
  static const tintDeep = Color(0xFFE8CAA6);
  static const tintBackground = Color(0xFF4A3A2A);
  static const hero = Color(0xFF3F2F20);

  static const background = Color(0xFF1E1712);
  static const secondary = Color(0xFF2D231B);
  static const tertiary = Color(0xFF42372D);
  static const quaternary = Color(0xFF4F4236);
  static const hover = Color(0x1FF3E9DC);

  static const label = Color(0xFFF3E9DC);
  static const secondaryLabel = Color(0xFFC3B19E);
  static const secondaryLabelHighContrast = Color(0xFFE3D5C5);
  static const separator = Color(0xFF4A3C30);
  static const opaqueSeparator = Color(0xFF8A7560);

  static const destructive = Color(0xFFFF8A7A);
  static const destructiveBackground = Color(0xFF4C2A24);

  static const disabled = Color(0x66C3B19E);
  static const overlay = Color(0x99120C08);

  static const glass = Color(0xED372C23);
  static const menuGlass = Color(0xF5372C23);
}

/// `ColorScheme` 沒有對應角色的共用色。
extension TpLookColors on ColorScheme {
  bool get _isLight => brightness == Brightness.light;

  /// 主要按鈕、開關與選取框的實底；文字與圖示改用 [primary]。
  Color get tintFill =>
      _isLight ? TpSystemColorsLight.tint : TpSystemColorsDark.tint;

  Color get heroSurface =>
      _isLight ? TpSystemColorsLight.hero : TpSystemColorsDark.hero;

  Color get glass =>
      _isLight ? TpSystemColorsLight.glass : TpSystemColorsDark.glass;

  Color get menuGlass =>
      _isLight ? TpSystemColorsLight.menuGlass : TpSystemColorsDark.menuGlass;

  /// 健檢「高優先」。
  TpToneColors get alertTone => TpToneColors(
    fill: error,
    onFill: onError,
    container: _isLight
        ? TpSystemColorsLight.destructiveBackground
        : TpSystemColorsDark.destructiveBackground,
    foreground: error,
  );

  /// 健檢「中等」。
  TpToneColors get cautionTone => _isLight
      ? const TpToneColors(
          fill: Color(0xFFF48C06),
          onFill: TpSystemColorsLight.label,
          container: Color(0xFFFEEED8),
          foreground: Color(0xFF9C5600),
        )
      : const TpToneColors(
          fill: Color(0xFFFAA94B),
          onFill: TpSystemColorsDark.onTint,
          container: Color(0xFF443526),
          foreground: Color(0xFFFAA94B),
        );

  /// 健檢「低」。
  TpToneColors get calmTone => _isLight
      ? const TpToneColors(
          fill: Color(0xFF077659),
          onFill: TpSystemColorsLight.onTint,
          container: Color(0xFFE1F1E7),
          foreground: Color(0xFF077659),
        )
      : const TpToneColors(
          fill: Color(0xFF7EC89A),
          onFill: TpSystemColorsDark.onTint,
          container: Color(0xFF2B3627),
          foreground: Color(0xFF7EC89A),
        );

  TpToneColors tone(TpTone tone) => switch ((tone, _isLight)) {
    (TpTone.brown, true) => const TpToneColors(
      fill: TpSystemColorsLight.tint,
      onFill: TpSystemColorsLight.onTint,
      container: TpSystemColorsLight.tintBackground,
      foreground: TpSystemColorsLight.tintDeep,
    ),
    (TpTone.brown, false) => const TpToneColors(
      fill: TpSystemColorsDark.tint,
      onFill: TpSystemColorsDark.onTint,
      container: TpSystemColorsDark.tintBackground,
      foreground: TpSystemColorsDark.tintDeep,
    ),
    (TpTone.caramel, true) => const TpToneColors(
      fill: Color(0xFFC99A63),
      onFill: TpSystemColorsLight.label,
      container: Color(0xFFF7E8D3),
      foreground: Color(0xFF7D5226),
    ),
    (TpTone.caramel, false) => const TpToneColors(
      fill: Color(0xFFE9C897),
      onFill: TpSystemColorsDark.onTint,
      container: Color(0xFF4D3D27),
      foreground: Color(0xFFF2DBB4),
    ),
    (TpTone.cocoa, true) => const TpToneColors(
      fill: Color(0xFF5A3A22),
      onFill: TpSystemColorsLight.onTint,
      container: Color(0xFFE8D8C7),
      foreground: Color(0xFF4F3119),
    ),
    (TpTone.cocoa, false) => const TpToneColors(
      fill: Color(0xFFB07D4B),
      onFill: TpSystemColorsDark.onTint,
      container: Color(0xFF3D2A1A),
      foreground: Color(0xFFE3BD92),
    ),
  };
}

/// 分類色階：同一柔褐色相，只分深淺；一律搭配圖示或文字。
enum TpTone {
  /// 景點、購物、活動與其餘。
  brown,

  /// 住宿、交通、Bot。
  caramel,

  /// 餐飲、收藏。
  cocoa;

  /// [poiType] 是 `mapGooglePrimaryTypeToPoiType` 的結果。
  static TpTone forPoiType(String poiType) => switch (poiType) {
    'hotel' || 'transport' || 'parking' => caramel,
    'restaurant' => cocoa,
    _ => brown,
  };
}

class TpToneColors {
  const TpToneColors({
    required this.fill,
    required this.onFill,
    required this.container,
    required this.foreground,
  });

  /// 圖示底。
  final Color fill;
  final Color onFill;

  /// 淡底。
  final Color container;

  /// 淡底、卡片與頁面上的文字。
  final Color foreground;
}

/// 圓角 token；md 8 為卡片/按鈕主力。
abstract final class TpRadius {
  static const xs = 4.0;
  static const sm = 6.0;
  static const md = 8.0;
  static const lg = 12.0;
  static const xl = 16.0;
  static const cell = 14.0;
  static const card = 24.0;
  static const grouped = 26.0;
  static const hero = 28.0;

  /// 膠囊(半徑大於任何高度,等同完全圓角)。
  static const pill = 999.0;
}

/// 停用態的共用不透明度,讓各控制項的「變淡」程度一致。
abstract final class TpDisabled {
  /// 停用文字／符號的 alpha(約 38%)。
  static const contentAlpha = 97;

  /// 整個控制項停用時的視覺不透明度。
  static const controlOpacity = 0.4;
}

/// 間距 token（4px grid）。
abstract final class TpSpacing {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
  static const s5 = 20.0;
  static const s6 = 24.0;
  static const s7 = 28.0;
  static const s8 = 32.0;
  static const s9 = 36.0;
  static const s10 = 40.0;

  /// 最小 tap target 44×44。
  static const tapMin = 44.0;

  /// 行動版 bottom nav 高度（含 safe area）。
  static const navHeight = 88.0;
}

abstract final class TpCappedLabel {
  static const maxScale = 1.35;

  static TextScaler scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxScale);

  static bool isCapped(BuildContext context, double fontSize) =>
      MediaQuery.textScalerOf(context).scale(fontSize) > fontSize * maxScale;
}

/// 告訴子樹底部分頁列目前是否顯示；未包這層時視為顯示。
class TpRootBottomTabsScope extends InheritedWidget {
  const TpRootBottomTabsScope({
    super.key,
    required this.visible,
    this.reservesSpace = true,
    required super.child,
  });

  final bool visible;

  /// 這個版面有沒有底部分頁列；鍵盤暫時蓋住分頁列時仍為 true。
  final bool reservesSpace;

  static TpRootBottomTabsScope? _maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TpRootBottomTabsScope>();

  static bool of(BuildContext context) => _maybeOf(context)?.visible ?? true;

  static bool reservesSpaceOf(BuildContext context) =>
      _maybeOf(context)?.reservesSpace ?? true;

  @override
  bool updateShouldNotify(TpRootBottomTabsScope oldWidget) =>
      visible != oldWidget.visible || reservesSpace != oldWidget.reservesSpace;
}

/// 浮動五分頁的實際佔位；地圖 accessory 與 root scroll 共用。
abstract final class TpRootTabGeometry {
  static const horizontalMargin = 16.0;
  static const expandedBarHeight = 64.0;
  static const iconSize = 24.0;
  static const iconLabelSpacing = 4.0;
  static const labelFontSize = 11.0;
  static const labelLineHeight = 1.3;

  /// App 指定的字符、行距與文字尺寸；只提供公開 barHeight 所需的佔位。
  /// 保留上下各 8pt，避免套件為了固定高度再次縮小 Dynamic Type 文字。
  static double barHeight(BuildContext context) {
    final contentHeight =
        iconSize +
        iconLabelSpacing +
        TpCappedLabel.scaler(context).scale(labelFontSize) * labelLineHeight +
        16;
    return contentHeight > expandedBarHeight
        ? contentHeight
        : expandedBarHeight;
  }

  /// 底部帶狀遮蔽比 tab bar 多出的高度；浮在 tab 上方的元件要避開它，
  /// 否則玻璃下緣會被遮蔽層壓出一條黑帶。
  static const bandExtraHeight = TpSpacing.s4;

  static const bottomSpacing = 16.0;
  static const safeAreaOverlap = 24.0;

  static double bottomOffsetFor(double bottomInset) {
    final offset = bottomInset - safeAreaOverlap;
    return offset > bottomSpacing ? offset : bottomSpacing;
  }

  static double bottomOffset(BuildContext context) =>
      bottomOffsetFor(MediaQuery.viewPaddingOf(context).bottom);

  static double expandedHeightFor(double bottomInset) =>
      bottomOffsetFor(bottomInset) + expandedBarHeight;

  static double expandedHeight(BuildContext context) =>
      bottomOffset(context) + barHeight(context);

  static double clearance(BuildContext context) {
    final shellInset = MediaQuery.paddingOf(context).bottom;
    if (!TpRootBottomTabsScope.reservesSpaceOf(context)) {
      return shellInset > bottomSpacing ? shellInset : bottomSpacing;
    }
    final fallback = expandedHeight(context);
    return shellInset > fallback ? shellInset : fallback;
  }
}

/// Motion token（Apple 曲線體系）。
abstract final class TpMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
  static const slow = Duration(milliseconds: 350);

  static const appleEase = Cubic(0.2, 0.8, 0.2, 1);
  static const springEase = Cubic(0.32, 1.28, 0.6, 1);
  static const sheetClose = Cubic(0.4, 0, 1, 1);

  /// 系統要求減少動態效果時，保留狀態變更但移除過場時間。
  static Duration resolve(BuildContext context, Duration preferred) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : preferred;
}
