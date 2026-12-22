import 'package:flutter/material.dart';

/// HIG 淺色系統角色；暖褐主色只用於選取、連結與主要動作。
abstract final class TpSystemColorsLight {
  static const tint = Color(0xFF8A6038);
  static const tintDeep = Color(0xFF6F4C2C);
  static const tintSubtle = Color(0x1F8A6038);
  static const tintBackground = Color(0x268A6038);

  static const background = Color(0xFFFFFFFF);
  static const secondary = Color(0xFFF2F2F7);
  static const tertiary = Color(0xFFE5E5EA);

  /// iOS systemGray4 —— 比 [tertiary] 再高一階的填充層。
  ///
  /// 選取膠囊、骨架屏這類「要浮在容器之上」的填充需要它。缺這一階時
  /// `ColorScheme.surfaceContainerHighest` 會回退成 `surface`（純白／純黑），
  /// 膠囊因此比容器更暗或幾乎同色，等於隱形。
  static const quaternary = Color(0xFFD1D1D6);
  static const hover = Color(0x0F000000);

  static const label = Color(0xFF000000);

  /// iOS 系統值是 60%（對白底 3.44:1），Tripline 提高到 75% 以達 WCAG AA 4.5:1。
  static const secondaryLabel = Color(0xBF3C3C43);
  static const separator = Color(0x493C3C43);
  static const opaqueSeparator = Color(0x5C3C3C43);

  /// iOS 系統紅（#FF3B30）當文字對白底只有 3.55:1；Tripline 改用 Apple 的
  /// 高對比紅 #D70015 以達 WCAG AA 4.5:1（#469）。
  static const destructive = Color(0xFFD70015);
  static const destructiveBackground = Color(0x1AFF3B30);
  static const success = Color(0xFF34C759);
  static const warning = Color(0xFFFF9500);

  static const disabled = Color(0x4D3C3C43);
  static const overlay = Color(0x52000000);
}

/// HIG 深色系統角色；與淺色模式使用相同的語意層級。
abstract final class TpSystemColorsDark {
  static const tint = Color(0xFFD0A576);
  static const tintDeep = Color(0xFFE5C39F);
  static const tintSubtle = Color(0x33D0A576);
  static const tintBackground = Color(0x40D0A576);

  static const background = Color(0xFF000000);
  static const secondary = Color(0xFF1C1C1E);
  static const tertiary = Color(0xFF2C2C2E);

  /// iOS systemGray4 —— 比 [tertiary] 再高一階的填充層。見淺色版說明。
  static const quaternary = Color(0xFF3A3A3C);
  static const hover = Color(0x1FFFFFFF);

  static const label = Color(0xFFFFFFFF);
  static const secondaryLabel = Color(0x99EBEBF5);
  static const separator = Color(0x5C545458);
  static const opaqueSeparator = Color(0x99545458);

  /// iOS 深色系統紅（#FF453A）當文字對 sheet 內 grouped 卡片（#2C2C2E）只有 4.09:1、
  /// 對錯誤面板 3.95:1；改用 Apple 的深色高對比紅 #FF6961（4.94:1／4.77:1），
  /// 與淺色改用 #D70015 同一個理由（#469、#544）。
  static const destructive = Color(0xFFFF6961);
  static const destructiveBackground = Color(0x33FF453A);
  static const success = Color(0xFF30D158);
  static const warning = Color(0xFFFF9F0A);

  static const disabled = Color(0x4DEBEBF5);
  static const overlay = Color(0x99000000);
}

/// 品牌棕的「非文字」用途：底色、邊線、填色。
///
/// 淺色 `colorScheme.primary` 是前景文字／圖示用的深棕 tintDeep（對選中底 6.2:1）；
/// 底色與邊線仍用較淺的 tint #8A6038。深色兩者同為 primary，不變。
extension TpTintFill on ColorScheme {
  Color get tintFill =>
      brightness == Brightness.light ? TpSystemColorsLight.tint : primary;
}

extension TpTintSubtle on ColorScheme {
  Color get tintSubtle => brightness == Brightness.light
      ? TpSystemColorsLight.tintSubtle
      : TpSystemColorsDark.tintSubtle;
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

  /// 停用填色的 alpha(約 12%)。
  static const fillAlpha = 31;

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
