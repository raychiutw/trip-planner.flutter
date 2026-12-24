import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';

import '../helpers/contrast.dart';

void main() {
  test('深色紅色文字在三層底色與錯誤面板上都達 4.5:1（#544 A5）', () {
    final scheme = AppTheme.dark().colorScheme;
    // 三層底色：頁面、卡片，以及灰底按鈕。
    for (final (name, bg) in [
      ('surface', TpSystemColorsDark.background),
      ('grouped', TpSystemColorsDark.secondary),
      ('灰底按鈕', TpSystemColorsDark.tertiary),
    ]) {
      expect(
        wcagContrast(scheme.error, const Color(0x00000000), under: bg),
        greaterThanOrEqualTo(4.5),
        reason: '紅色文字（登出、刪除）在 $name 上',
      );
    }
    // 錯誤面板：errorContainer 疊在 surface／grouped 上，onErrorContainer 文字。
    for (final (name, under) in [
      ('surface', TpSystemColorsDark.background),
      ('grouped', TpSystemColorsDark.secondary),
    ]) {
      expect(
        wcagContrast(
          scheme.onErrorContainer,
          scheme.errorContainer,
          under: under,
        ),
        greaterThanOrEqualTo(4.5),
        reason: '錯誤面板文字在 $name 上',
      );
    }
  });

  test('淺色次要文字在三層底色上都達 WCAG AA 4.5:1', () {
    final scheme = AppTheme.light().colorScheme;
    for (final bg in [
      TpSystemColorsLight.background,
      TpSystemColorsLight.secondary,
      TpSystemColorsLight.tertiary,
    ]) {
      expect(
        wcagContrast(
          scheme.onSurfaceVariant,
          const Color(0x00000000),
          under: bg,
        ),
        greaterThanOrEqualTo(4.5),
        reason: '底色 $bg',
      );
    }
  });

  test('淺色破壞性紅字在白底與紅色淡底上都達 WCAG AA 4.5:1（#469）', () {
    final scheme = AppTheme.light().colorScheme;
    expect(
      wcagContrast(
        scheme.error,
        const Color(0x00000000),
        under: TpSystemColorsLight.background,
      ),
      greaterThanOrEqualTo(4.5),
    );
    final tinted = Color.alphaBlend(
      scheme.errorContainer,
      TpSystemColorsLight.background,
    );
    expect(
      wcagContrast(
        scheme.onErrorContainer,
        const Color(0x00000000),
        under: tinted,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  group('HIG 系統主題', () {
    test('淺色使用 system surfaces、labels 與單一 tint', () {
      final theme = AppTheme.light();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.primary, TpSystemColorsLight.tintDeep);
      expect(theme.colorScheme.tintFill, TpSystemColorsLight.tint);
      expect(theme.colorScheme.surface, TpSystemColorsLight.background);
      expect(
        theme.colorScheme.surfaceContainerLow,
        TpSystemColorsLight.secondary,
      );
      expect(
        theme.colorScheme.surfaceContainerHigh,
        TpSystemColorsLight.tertiary,
      );
      // `surfaceContainerHighest` 若不定義，Flutter 會靜靜回退成 `surface`
      // （color_scheme.dart:1278），淺色變純白、深色變純黑 —— 兩處選取膠囊
      // 因此比容器更暗／幾乎同色，等於隱形，骨架屏也變成白底白條。
      expect(
        theme.colorScheme.surfaceContainerHighest,
        TpSystemColorsLight.quaternary,
      );
      expect(
        theme.colorScheme.surfaceContainerHighest,
        isNot(theme.colorScheme.surface),
        reason: '未定義時會回退成 surface，那是這個 bug 的特徵',
      );
      expect(theme.colorScheme.onSurface, TpSystemColorsLight.label);
      expect(
        theme.colorScheme.onSurfaceVariant,
        TpSystemColorsLight.secondaryLabel,
      );
      expect(theme.colorScheme.error, TpSystemColorsLight.destructive);
      expect(theme.scaffoldBackgroundColor, TpSystemColorsLight.background);
      expect(theme.extensions, isEmpty);
    });

    test('深色使用 system surfaces、labels 與單一 tint', () {
      final theme = AppTheme.dark();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.colorScheme.primary, TpSystemColorsDark.tintDeep);
      expect(theme.colorScheme.surface, TpSystemColorsDark.background);
      expect(
        theme.colorScheme.surfaceContainerLow,
        TpSystemColorsDark.secondary,
      );
      expect(
        theme.colorScheme.surfaceContainerHigh,
        TpSystemColorsDark.tertiary,
      );
      expect(
        theme.colorScheme.surfaceContainerHighest,
        TpSystemColorsDark.quaternary,
      );
      expect(
        theme.colorScheme.surfaceContainerHighest,
        isNot(theme.colorScheme.surface),
        reason: '未定義時會回退成 surface，那是這個 bug 的特徵',
      );
      expect(theme.colorScheme.onSurface, TpSystemColorsDark.label);
      expect(
        theme.colorScheme.onSurfaceVariant,
        TpSystemColorsDark.secondaryLabel,
      );
      expect(theme.colorScheme.error, TpSystemColorsDark.destructive);
      expect(theme.scaffoldBackgroundColor, TpSystemColorsDark.background);
      expect(theme.extensions, isEmpty);
    });

    test('未選取 chip 使用中性 surface，選取才使用 tint', () {
      final theme = AppTheme.dark();
      expect(theme.chipTheme.backgroundColor, TpSystemColorsDark.tertiary);
      expect(theme.chipTheme.selectedColor, TpSystemColorsDark.tintBackground);
    });

    test('淺色提高對比時提升 secondary label、separator 與 disabled', () {
      final normal = AppTheme.light();
      final highContrast = AppTheme.light(highContrast: true);

      expect(
        highContrast.colorScheme.onSurfaceVariant,
        const Color(0xFF463628),
      );
      expect(highContrast.colorScheme.outlineVariant, const Color(0xFF655241));
      expect(highContrast.disabledColor, const Color(0xFF655241));
      double contrast(ThemeData theme) => wcagContrast(
        theme.colorScheme.onSurfaceVariant,
        const Color(0x00000000),
        under: theme.colorScheme.surface,
      );
      expect(contrast(highContrast), greaterThan(contrast(normal)));
    });

    test('深色提高對比時提升 secondary label、separator 與 disabled', () {
      final normal = AppTheme.dark();
      final highContrast = AppTheme.dark(highContrast: true);

      expect(
        highContrast.colorScheme.onSurfaceVariant,
        const Color(0xFFE3D5C5),
      );
      expect(highContrast.colorScheme.outlineVariant, const Color(0xFFC3B19E));
      expect(highContrast.disabledColor, const Color(0xFFC3B19E));
      double contrast(ThemeData theme) => wcagContrast(
        theme.colorScheme.onSurfaceVariant,
        const Color(0x00000000),
        under: theme.colorScheme.surface,
      );
      expect(contrast(highContrast), greaterThan(contrast(normal)));
    });
  });

  group('前景棕與底色棕分工', () {
    final capsule = TpSystemColorsLight.tintBackground;
    const clear = Color(0x00000000);

    test('淺色前景 #6A4826、底色 #8A6038；深色前景 #E8CAA6、底色 #D0A576', () {
      expect(AppTheme.light().colorScheme.primary, const Color(0xFF6A4826));
      expect(AppTheme.light().colorScheme.tintFill, const Color(0xFF8A6038));
      expect(AppTheme.dark().colorScheme.primary, const Color(0xFFE8CAA6));
      expect(AppTheme.dark().colorScheme.tintFill, const Color(0xFFD0A576));
    });

    test('前景對選取底與一般底色都達 4.5:1（原 4.39:1 例外解除）', () {
      final primary = AppTheme.light().colorScheme.primary;
      for (final bg in [
        capsule,
        TpSystemColorsLight.background,
        TpSystemColorsLight.secondary,
      ]) {
        expect(
          wcagContrast(primary, clear, under: bg),
          greaterThanOrEqualTo(6.0),
        );
      }
    });

    test('提高對比與一般狀態前景相同', () {
      expect(
        AppTheme.light(highContrast: true).colorScheme.primary,
        AppTheme.light().colorScheme.primary,
      );
      expect(
        AppTheme.dark(highContrast: true).colorScheme.primary,
        const Color(0xFFE8CAA6),
      );
    });
  });

  group('元件 theme 規格', () {
    test('Card 與 AppBar 使用 hairline，互動控制使用 tint', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        expect(theme.cardTheme.elevation, 0);
        expect(theme.appBarTheme.foregroundColor, theme.colorScheme.primary);
        expect(
          theme.appBarTheme.titleTextStyle?.color,
          theme.colorScheme.onSurface,
        );
        expect(
          theme.navigationBarTheme.indicatorColor,
          theme.colorScheme.primaryContainer,
        );
      }
    });

    test('NavigationBar selected label 與 icon 使用 tint，label 為 11', () {
      final theme = AppTheme.light();
      final selectedLabelStyle = theme.navigationBarTheme.labelTextStyle!
          .resolve({WidgetState.selected});
      final selectedIconTheme = theme.navigationBarTheme.iconTheme!.resolve({
        WidgetState.selected,
      });

      expect(selectedLabelStyle!.fontSize, 11);
      expect(selectedLabelStyle.color, theme.colorScheme.primary);
      expect(selectedIconTheme!.color, theme.colorScheme.primary);
    });

    test('所有按鈕點擊區至少 44pt，主要按鈕是 44pt 高的膠囊', () {
      final theme = AppTheme.light();
      final filledStyle = theme.filledButtonTheme.style!;

      expect(filledStyle.minimumSize!.resolve({})!.height, TpSpacing.tapMin);
      expect(filledStyle.textStyle!.resolve({})!.fontSize, 17);
      final shape = filledStyle.shape!.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(TpSpacing.tapMin / 2));
      expect(
        theme.textButtonTheme.style!.tapTargetSize,
        MaterialTapTargetSize.padded,
      );
      expect(
        theme.outlinedButtonTheme.style!.minimumSize!.resolve({})!.height,
        TpSpacing.tapMin,
      );
      expect(
        theme.iconButtonTheme.style!.minimumSize!.resolve({}),
        const Size.square(TpSpacing.tapMin),
      );
    });

    test('Chip 為 StadiumBorder，輸入框 filled 且 radius 12', () {
      final theme = AppTheme.light();
      expect(theme.chipTheme.shape, isA<StadiumBorder>());
      expect(theme.chipTheme.labelStyle?.fontSize, 11);
      expect(theme.inputDecorationTheme.filled, isTrue);
      final enabledBorder =
          theme.inputDecorationTheme.enabledBorder as OutlineInputBorder;
      expect(enabledBorder.borderRadius, BorderRadius.circular(TpRadius.lg));
    });

    test('AppBar 高 56 且無 elevation', () {
      final theme = AppTheme.light();
      expect(theme.appBarTheme.toolbarHeight, 56);
      expect(theme.appBarTheme.elevation, 0);
    });

    test('HIG type scale 完整映射且中文 letterSpacing 為 0', () {
      final textTheme = AppTheme.light().textTheme;
      expect(textTheme.displaySmall?.fontSize, 28);
      expect(textTheme.headlineMedium?.fontSize, 22);
      expect(textTheme.headlineSmall?.fontSize, 20);
      expect(textTheme.titleLarge?.fontSize, 17);
      expect(textTheme.titleMedium?.fontSize, 17); // Headline
      expect(textTheme.titleSmall?.fontSize, 13);
      expect(textTheme.bodyLarge?.fontSize, 17); // Body：正文預設 17（B1）
      expect(textTheme.bodyMedium?.fontSize, 15); // Subheadline
      expect(textTheme.bodySmall?.fontSize, 13); // Footnote
      expect(textTheme.labelLarge?.fontSize, 17); // 按鈕文字
      expect(textTheme.labelMedium?.fontSize, 12);
      expect(textTheme.labelSmall?.fontSize, 11);
      expect(textTheme.bodyLarge?.letterSpacing, 0);
      expect(textTheme.bodyLarge?.fontFamily, isNot(contains('Inter')));
    });

    test('兩種主題的每個字階角色都 ≥ 11pt 且中文不加字距（B1 守門）', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final t = theme.textTheme;
        final roles = {
          'displaySmall': t.displaySmall,
          'headlineMedium': t.headlineMedium,
          'headlineSmall': t.headlineSmall,
          'titleLarge': t.titleLarge,
          'titleMedium': t.titleMedium,
          'titleSmall': t.titleSmall,
          'bodyLarge': t.bodyLarge,
          'bodyMedium': t.bodyMedium,
          'bodySmall': t.bodySmall,
          'labelLarge': t.labelLarge,
          'labelMedium': t.labelMedium,
          'labelSmall': t.labelSmall,
        };
        for (final entry in roles.entries) {
          expect(entry.value, isNotNull, reason: '${entry.key} 沒有定義');
          expect(
            entry.value!.fontSize!,
            greaterThanOrEqualTo(11),
            reason: '${theme.brightness.name} ${entry.key}',
          );
          expect(entry.value!.letterSpacing, 0, reason: entry.key);
        }
      }
    });

    testWidgets('app 用到的字階全部有定義且 letterSpacing 為 0', (tester) async {
      late TextTheme textTheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) {
              textTheme = Theme.of(context).textTheme;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final roles = <String, TextStyle?>{
        'displaySmall': textTheme.displaySmall,
        'headlineMedium': textTheme.headlineMedium,
        'headlineSmall': textTheme.headlineSmall,
        'titleLarge': textTheme.titleLarge,
        'titleMedium': textTheme.titleMedium,
        'titleSmall': textTheme.titleSmall,
        'bodyLarge': textTheme.bodyLarge,
        'bodyMedium': textTheme.bodyMedium,
        'bodySmall': textTheme.bodySmall,
        'labelLarge': textTheme.labelLarge,
        'labelMedium': textTheme.labelMedium,
        'labelSmall': textTheme.labelSmall,
      };
      for (final MapEntry(key: role, value: style) in roles.entries) {
        expect(style?.letterSpacing, 0, reason: '$role 的 letterSpacing 必須為 0');
      }
    });
  });

  group('tokens', () {
    test('radius、spacing 與 motion 常數', () {
      expect(TpRadius.md, 8.0);
      expect(TpRadius.lg, 12.0);
      expect(TpSpacing.s4, 16.0);
      expect(TpSpacing.tapMin, 44.0);
      expect(TpSpacing.navHeight, 88.0);
      expect(TpMotion.normal, const Duration(milliseconds: 250));
      expect(TpMotion.appleEase, const Cubic(0.2, 0.8, 0.2, 1));
    });

    testWidgets('系統開啟減少動態效果時，motion duration 歸零', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (builderContext) {
              context = builderContext;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(TpMotion.resolve(context, TpMotion.normal), Duration.zero);
    });
  });
}
