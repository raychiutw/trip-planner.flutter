import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';

import '../helpers/contrast.dart';

/// 色票守門：值直接抄自 `DESIGN.md` §4.3「色彩」，不從 token 讀回來比。
void main() {
  final light = AppTheme.light().colorScheme;
  final dark = AppTheme.dark().colorScheme;

  for (final (role, read, lightHex, darkHex)
      in <(String, Color Function(ColorScheme), int, int)>[
        ('頁面', (s) => s.surface, 0xFFF4EDE3, 0xFF1E1712),
        ('卡片', (s) => s.surfaceContainerLow, 0xFFFDF9F2, 0xFF2D231B),
        ('主要文字', (s) => s.onSurface, 0xFF2A1F18, 0xFFF3E9DC),
        ('次要文字', (s) => s.onSurfaceVariant, 0xFF655241, 0xFFC3B19E),
        ('分隔線', (s) => s.outlineVariant, 0xFFDCCFBD, 0xFF4A3C30),
        ('主要按鈕底', (s) => s.tintFill, 0xFF8A6038, 0xFFD0A576),
        ('主要按鈕字', (s) => s.onPrimary, 0xFFFDF9F2, 0xFF21170F),
        ('選中底', (s) => s.primaryContainer, 0xFFEBDDCB, 0xFF4A3A2A),
        ('選中字', (s) => s.onPrimaryContainer, 0xFF6A4826, 0xFFE8CAA6),
        ('hero 底', (s) => s.heroSurface, 0xFFE9D8C1, 0xFF3F2F20),
        ('刪除與錯誤的字', (s) => s.error, 0xFFB3261E, 0xFFFF8A7A),
      ]) {
    test('$role 照色票', () {
      expect(read(light), Color(lightHex));
      expect(read(dark), Color(darkHex));
    });
  }

  for (final (tone, fill, container, text) in [
    (
      TpTone.brown,
      (0xFF8A6038, 0xFFD0A576),
      (0xFFEBDDCB, 0xFF4A3A2A),
      (0xFF6A4826, 0xFFE8CAA6),
    ),
    (
      TpTone.caramel,
      (0xFFC99A63, 0xFFE9C897),
      (0xFFF7E8D3, 0xFF4D3D27),
      (0xFF7D5226, 0xFFF2DBB4),
    ),
    (
      TpTone.cocoa,
      (0xFF5A3A22, 0xFFB07D4B),
      (0xFFE8D8C7, 0xFF3D2A1A),
      (0xFF4F3119, 0xFFE3BD92),
    ),
  ]) {
    test('色階 ${tone.name} 照色票', () {
      expect(light.tone(tone).fill, Color(fill.$1));
      expect(dark.tone(tone).fill, Color(fill.$2));
      expect(light.tone(tone).container, Color(container.$1));
      expect(dark.tone(tone).container, Color(container.$2));
      expect(light.tone(tone).foreground, Color(text.$1));
      expect(dark.tone(tone).foreground, Color(text.$2));
    });
  }

  for (final (name, read, fill, container, text) in [
    (
      '高優先',
      (ColorScheme s) => s.alertTone,
      (0xFFB3261E, 0xFFFF8A7A),
      (0xFFFBE3DE, 0xFF4C2A24),
      (0xFFB3261E, 0xFFFF8A7A),
    ),
    (
      '中等',
      (ColorScheme s) => s.cautionTone,
      (0xFFF48C06, 0xFFFAA94B),
      (0xFFFEEED8, 0xFF443526),
      (0xFF9C5600, 0xFFFAA94B),
    ),
    (
      '低',
      (ColorScheme s) => s.calmTone,
      (0xFF077659, 0xFF7EC89A),
      (0xFFE1F1E7, 0xFF2B3627),
      (0xFF077659, 0xFF7EC89A),
    ),
  ]) {
    test('健檢「$name」照色票，文字至少 4.5:1', () {
      for (final (scheme, tone, values) in [
        (light, read(light), (fill.$1, container.$1, text.$1)),
        (dark, read(dark), (fill.$2, container.$2, text.$2)),
      ]) {
        expect(tone.fill, Color(values.$1));
        expect(tone.container, Color(values.$2));
        expect(tone.foreground, Color(values.$3));
        expect(
          wcagContrast(tone.onFill, tone.fill, under: tone.fill),
          greaterThan(4.5),
        );
        for (final surface in [
          tone.container,
          scheme.surface,
          scheme.surfaceContainerLow,
        ]) {
          expect(
            wcagContrast(tone.foreground, surface, under: surface),
            greaterThan(4.5),
          );
        }
      }
    });
  }

  for (final (name, scheme) in [
    ('淺色', light),
    ('深色', dark),
    ('淺色提高對比', AppTheme.light(highContrast: true).colorScheme),
    ('深色提高對比', AppTheme.dark(highContrast: true).colorScheme),
  ]) {
    test('$name 沒有純白與純黑', () {
      for (final color in [
        scheme.surface,
        scheme.surfaceContainerLowest,
        scheme.surfaceContainerLow,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
        scheme.onSurface,
        scheme.onPrimary,
        scheme.onSecondary,
        scheme.onTertiary,
        scheme.onError,
        scheme.inverseSurface,
        scheme.onInverseSurface,
      ]) {
        expect(color, isNot(const Color(0xFFFFFFFF)));
        expect(color, isNot(const Color(0xFF000000)));
      }
    });

    test('$name 文字在每一種底色上至少 4.5:1', () {
      final surfaces = {
        '頁面': scheme.surface,
        '卡片': scheme.surfaceContainerLow,
        '灰底': scheme.surfaceContainerHigh,
        '灰底加深': scheme.surfaceContainerHighest,
        '選中底': scheme.primaryContainer,
        'hero': scheme.heroSurface,
      };
      void check(String label, Color text, Color background) => expect(
        wcagContrast(text, const Color(0x00000000), under: background),
        greaterThanOrEqualTo(4.5),
        reason: label,
      );
      surfaces.forEach((surface, color) {
        check('主要文字在$surface', scheme.onSurface, color);
        check('次要文字在$surface', scheme.onSurfaceVariant, color);
        check('連結與選中字在$surface', scheme.primary, color);
      });
      for (final surface in ['頁面', '卡片', '灰底']) {
        check('紅字在$surface', scheme.error, surfaces[surface]!);
      }
      check('錯誤面板', scheme.onErrorContainer, scheme.errorContainer);
      check('主要按鈕', scheme.onPrimary, scheme.tintFill);
      check('紅底', scheme.onError, scheme.error);
      for (final tone in TpTone.values) {
        final colors = scheme.tone(tone);
        check('${tone.name} 淡底', colors.foreground, colors.container);
        check('${tone.name} 卡片', colors.foreground, surfaces['卡片']!);
        check('${tone.name} 圖示底', colors.onFill, colors.fill);
      }
    });
  }

  test('提高對比時次要文字與分隔線比一般狀態更清楚', () {
    for (final (normal, high) in [
      (light, AppTheme.light(highContrast: true).colorScheme),
      (dark, AppTheme.dark(highContrast: true).colorScheme),
    ]) {
      double onCard(ColorScheme s, Color c) => wcagContrast(
        c,
        const Color(0x00000000),
        under: s.surfaceContainerLow,
      );
      expect(
        onCard(high, high.onSurfaceVariant),
        greaterThan(onCard(normal, normal.onSurfaceVariant) + 1),
      );
      expect(onCard(high, high.outlineVariant), greaterThanOrEqualTo(3));
    }
  });
}
