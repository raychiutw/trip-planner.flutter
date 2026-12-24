import 'package:flutter/material.dart';

import 'tokens.dart';

/// 規定的按鈕尺寸（DESIGN.md §4.3「按鈕」）。圓鈕由標題列與地圖的玻璃按鈕提供，
/// 選單欄位由 `TpPickerField` 提供；其餘四種在這裡。
enum TpButtonSize {
  /// 獨立膠囊：高 44、字 17。
  capsule(height: 44, fontSize: 17, lineHeight: 22, horizontalPadding: 16),

  /// 內容裡的膠囊：高 36、字 15，點擊區 44。
  inline(height: 36, fontSize: 15, lineHeight: 20, horizontalPadding: 14),

  /// 日期與時間的目前值：高 36、字 17，點擊區 44。
  value(height: 36, fontSize: 17, lineHeight: 22, horizontalPadding: 14),

  /// 頁面下方的整寬動作：高 50、字 17，regular 寬度最寬 360 並置中。
  wide(height: 50, fontSize: 17, lineHeight: 22, horizontalPadding: 16);

  const TpButtonSize({
    required this.height,
    required this.fontSize,
    required this.lineHeight,
    required this.horizontalPadding,
  });

  final double height;
  final double fontSize;
  final double lineHeight;
  final double horizontalPadding;

  static const wideMaxWidth = 360.0;
}

enum TpButtonRole {
  /// 柔褐實底，每側最多一顆。
  primary,

  /// 灰底。
  secondary,

  /// 灰底紅字：刪除、撤銷、登出、停用。
  destructive,

  /// 沒有底：已經坐在玻璃或橫幅上，或行內連結。
  plain,
}

ButtonStyle tpButtonStyle(
  ThemeData theme, {
  required TpButtonSize size,
  required TpButtonRole role,
}) {
  final scheme = theme.colorScheme;
  final plain = role == TpButtonRole.plain;
  final foreground = switch (role) {
    TpButtonRole.primary => scheme.onPrimary,
    TpButtonRole.secondary =>
      size == TpButtonSize.value ? scheme.primary : scheme.onSurface,
    TpButtonRole.destructive => scheme.error,
    TpButtonRole.plain => scheme.primary,
  };
  final background = switch (role) {
    TpButtonRole.primary => scheme.tintFill,
    TpButtonRole.secondary ||
    TpButtonRole.destructive => scheme.surfaceContainerHigh,
    TpButtonRole.plain => Colors.transparent,
  };
  // 比 44 矮的膠囊靠 padded 補足點擊區；padded 的下限是 48，密度 -1 收成 44，
  // 密度也會從最小高度與內距各扣 4，所以先加回來。
  final padded = size.height < TpSpacing.tapMin;
  final density = padded ? 4.0 : 0.0;
  final vertical = (size.height - size.lineHeight) / 2 - 2;
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => !plain && states.contains(WidgetState.disabled)
          ? scheme.surfaceContainerHigh
          : background,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? scheme.onSurfaceVariant
          : foreground,
    ),
    iconColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? scheme.onSurfaceVariant
          : foreground,
    ),
    overlayColor: WidgetStatePropertyAll(foreground.withValues(alpha: 0.08)),
    elevation: const WidgetStatePropertyAll(0),
    side: const WidgetStatePropertyAll(BorderSide.none),
    iconSize: const WidgetStatePropertyAll(17),
    minimumSize: WidgetStatePropertyAll(
      Size(TpSpacing.tapMin + density, size.height + density),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(
        horizontal: size.horizontalPadding,
        vertical: vertical + density,
      ),
    ),
    visualDensity: padded
        ? const VisualDensity(horizontal: -1, vertical: -1)
        : VisualDensity.standard,
    tapTargetSize: padded
        ? MaterialTapTargetSize.padded
        : MaterialTapTargetSize.shrinkWrap,
    // 用圓角矩形而不是 StadiumBorder：單行時看起來就是膠囊，大字級換行後
    // 圓角不會跟著變大吃到文字。
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(size.height / 2),
      ),
    ),
    textStyle: WidgetStatePropertyAll(
      theme.textTheme.labelLarge?.copyWith(
        fontSize: size.fontSize,
        height: size.lineHeight / size.fontSize,
        fontWeight: size == TpButtonSize.value
            ? FontWeight.w400
            : FontWeight.w600,
        letterSpacing: 0,
      ),
    ),
  );
}
