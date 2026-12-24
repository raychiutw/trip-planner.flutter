import 'package:flutter/cupertino.dart' show CupertinoColors;
import 'package:flutter/material.dart';

import 'button_styles.dart';
import 'tokens.dart';

/// Tripline ThemeData 工廠。
///
/// 字型不指定 fontFamily → 走各平台系統字(iOS: SF Pro、Android: Roboto,
/// CJK 由系統 PingFang/Noto 自動 fallback),最貼 HIG 且拿到真 Dynamic Type。
abstract final class AppTheme {
  /// 淺色主題；頁面、卡片、文字與分隔線用和 Web 相同的暖色。
  static ThemeData light({bool highContrast = false}) {
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      // primary 是前景（文字、圖示）用的深棕；底色與邊線改取 tintFill。
      primary: TpSystemColorsLight.tintDeep,
      onPrimary: TpSystemColorsLight.onTint,
      primaryContainer: TpSystemColorsLight.tintBackground,
      onPrimaryContainer: TpSystemColorsLight.tintDeep,
      secondary: TpSystemColorsLight.secondaryLabel,
      onSecondary: TpSystemColorsLight.onTint,
      secondaryContainer: TpSystemColorsLight.tertiary,
      onSecondaryContainer: TpSystemColorsLight.label,
      tertiary: TpSystemColorsLight.secondaryLabel,
      onTertiary: TpSystemColorsLight.onTint,
      tertiaryContainer: TpSystemColorsLight.tertiary,
      onTertiaryContainer: TpSystemColorsLight.label,
      surface: TpSystemColorsLight.background,
      surfaceContainerLow: TpSystemColorsLight.secondary,
      surfaceContainer: TpSystemColorsLight.secondary,
      surfaceContainerHigh: TpSystemColorsLight.tertiary,
      surfaceContainerHighest: TpSystemColorsLight.quaternary,
      onSurface: TpSystemColorsLight.label,
      onSurfaceVariant: highContrast
          ? TpSystemColorsLight.secondaryLabelHighContrast
          : TpSystemColorsLight.secondaryLabel,
      outline: highContrast
          ? TpSystemColorsLight.label
          : TpSystemColorsLight.opaqueSeparator,
      outlineVariant: highContrast
          ? TpSystemColorsLight.secondaryLabel
          : TpSystemColorsLight.separator,
      error: TpSystemColorsLight.destructive,
      onError: TpSystemColorsLight.onTint,
      errorContainer: TpSystemColorsLight.destructiveBackground,
      onErrorContainer: TpSystemColorsLight.destructive,
      scrim: TpSystemColorsLight.overlay,
    );
    return _buildTheme(
      colorScheme: colorScheme,
      hover: TpSystemColorsLight.hover,
      disabled: highContrast
          ? TpSystemColorsLight.secondaryLabel
          : TpSystemColorsLight.disabled,
      scaffoldBackground: TpSystemColorsLight.background,
    );
  }

  /// 深色主題；語意層級與淺色相同。
  static ThemeData dark({bool highContrast = false}) {
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: TpSystemColorsDark.tintDeep,
      onPrimary: TpSystemColorsDark.onTint,
      primaryContainer: TpSystemColorsDark.tintBackground,
      onPrimaryContainer: TpSystemColorsDark.tintDeep,
      secondary: TpSystemColorsDark.secondaryLabel,
      onSecondary: TpSystemColorsDark.background,
      secondaryContainer: TpSystemColorsDark.tertiary,
      onSecondaryContainer: TpSystemColorsDark.label,
      tertiary: TpSystemColorsDark.secondaryLabel,
      onTertiary: TpSystemColorsDark.background,
      tertiaryContainer: TpSystemColorsDark.tertiary,
      onTertiaryContainer: TpSystemColorsDark.label,
      surface: TpSystemColorsDark.background,
      surfaceContainerLow: TpSystemColorsDark.secondary,
      surfaceContainer: TpSystemColorsDark.secondary,
      surfaceContainerHigh: TpSystemColorsDark.tertiary,
      surfaceContainerHighest: TpSystemColorsDark.quaternary,
      onSurface: TpSystemColorsDark.label,
      onSurfaceVariant: highContrast
          ? TpSystemColorsDark.secondaryLabelHighContrast
          : TpSystemColorsDark.secondaryLabel,
      outline: highContrast
          ? TpSystemColorsDark.label
          : TpSystemColorsDark.opaqueSeparator,
      outlineVariant: highContrast
          ? TpSystemColorsDark.secondaryLabel
          : TpSystemColorsDark.separator,
      error: TpSystemColorsDark.destructive,
      onError: TpSystemColorsDark.onTint,
      errorContainer: TpSystemColorsDark.destructiveBackground,
      onErrorContainer: TpSystemColorsDark.destructive,
      scrim: TpSystemColorsDark.overlay,
    );
    return _buildTheme(
      colorScheme: colorScheme,
      hover: TpSystemColorsDark.hover,
      disabled: highContrast
          ? TpSystemColorsDark.secondaryLabel
          : TpSystemColorsDark.disabled,
      scaffoldBackground: TpSystemColorsDark.background,
    );
  }

  /// iOS `CupertinoSwitch` 關閉狀態的軌道填色（secondarySystemFill）。
  static Color _iosSwitchOffTrack(Brightness brightness) =>
      brightness == Brightness.dark
      ? CupertinoColors.secondarySystemFill.darkColor
      : CupertinoColors.secondarySystemFill.color;

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color hover,
    required Color disabled,
    required Color scaffoldBackground,
  }) {
    final textTheme = _textTheme();

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      hoverColor: hover,
      disabledColor: disabled,
      textTheme: textTheme,
      iconTheme: IconThemeData(color: colorScheme.onSurface),
      datePickerTheme: DatePickerThemeData(
        subHeaderForegroundColor: colorScheme.onSurfaceVariant,
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.tintFill
              : null,
        ),
        todayBackgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.tintFill
              : null,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(TpRadius.card)),
        ),
        margin: EdgeInsets.zero,
      ),
      // Android 的 Switch 與 iOS 的 CupertinoSwitch 外觀一致：關閉狀態沿用 iOS 的
      // 軌道填色（Material 預設在深色下會融進底色），滑塊不用純白。
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(TpSystemColorsLight.secondary),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.tintFill
              : _iosSwitchOffTrack(colorScheme.brightness),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      adaptations: const [_TpSwitchAdaptation()],
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(TpSpacing.tapMin),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        elevation: 0,
        backgroundColor: colorScheme.surfaceContainerHigh,
        selectedColor: colorScheme.primaryContainer,
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(TpRadius.lg)),
          borderSide: BorderSide(color: colorScheme.outlineVariant, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(TpRadius.lg)),
          borderSide: BorderSide(color: colorScheme.tintFill, width: 1.5),
        ),
        border: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(TpRadius.lg)),
          borderSide: BorderSide(color: colorScheme.outlineVariant, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: TpSpacing.navHeight,
        elevation: 0,
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            letterSpacing: 0,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      appBarTheme: AppBarThemeData(
        toolbarHeight: 56,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.primary,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
        ),
        shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
    );
    return theme.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: tpButtonStyle(
          theme,
          size: TpButtonSize.capsule,
          role: TpButtonRole.primary,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: tpButtonStyle(
          theme,
          size: TpButtonSize.capsule,
          role: TpButtonRole.secondary,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: tpButtonStyle(
          theme,
          size: TpButtonSize.inline,
          role: TpButtonRole.secondary,
        ),
      ),
    );
  }

  /// 將 HIG 字階對應到 Material 角色；中文 letterSpacing 一律為 0。
  static TextTheme _textTheme() {
    return const TextTheme(
      displaySmall: TextStyle(
        fontSize: 28,
        height: 34 / 28,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      // HIG title3：內容主體的 hero 標題（行程名等），不是頁面標題。
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 25 / 20,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      titleLarge: TextStyle(
        fontSize: 17,
        height: 22 / 17,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      // HIG headline：列標題與卡片標題。與 titleLarge 同為 17，靠權重與行高區分層級。
      titleMedium: TextStyle(
        fontSize: 17,
        height: 22 / 17,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      // HIG footnote：區塊小標。未定義時會 fallback 到 Material 預設的
      // 14/w500/letterSpacing 0.1 —— 那個字距違反「中文不加字距」。
      titleSmall: TextStyle(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      // HIG body：正文預設 17pt（檢查表 B1）。
      bodyLarge: TextStyle(
        fontSize: 17,
        height: 22 / 17,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
      ),
      // HIG subheadline：次要說明文字。
      bodyMedium: TextStyle(
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
      ),
      // HIG footnote：日期、數量等第三層資訊。
      bodySmall: TextStyle(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      // 按鈕文字：iOS 的文字按鈕與主要按鈕用 body 17。
      labelLarge: TextStyle(
        fontSize: 17,
        height: 22 / 17,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        height: 13 / 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
    );
  }
}

/// iOS 的 `Switch.adaptive` 預設忽略 `switchTheme`；讓兩個平台都吃同一份。
class _TpSwitchAdaptation extends Adaptation<SwitchThemeData> {
  const _TpSwitchAdaptation();

  @override
  SwitchThemeData adapt(ThemeData theme, SwitchThemeData defaultValue) =>
      defaultValue;
}
