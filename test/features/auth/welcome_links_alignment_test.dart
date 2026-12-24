import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/auth/welcome_screen.dart';
import 'package:tripline/theme/app_theme.dart';

/// 歡迎頁「建立帳號」膠囊的左緣，要跟主標題、
/// 主按鈕的左緣對齊（Android 實機曾縮進約 30px）。iOS 與 Android、
/// 淺色與深色都必須是同一個位置。
void main() {
  const links = {'welcome-signup': '沒有帳號，建立帳號'};

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets('建立帳號膠囊左緣與主標題對齊（${platform.name}／${brightness.name}）', (
        tester,
      ) async {
        const size = Size(390, 844);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final base = brightness == Brightness.light
            ? AppTheme.light()
            : AppTheme.dark();
        await tester.pumpWidget(
          MaterialApp(
            theme: base.copyWith(platform: platform),
            home: MediaQuery(
              data: MediaQueryData(size: size, platformBrightness: brightness),
              child: WelcomeScreen(onLogin: () {}, onSignup: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final headlineLeft = tester
            .getTopLeft(find.byKey(const ValueKey('welcome-headline')))
            .dx;

        for (final MapEntry(:key, :value) in links.entries) {
          final button = find.byKey(ValueKey(key));
          final capsuleLeft = tester
              .getTopLeft(
                find
                    .descendant(of: button, matching: find.byType(Material))
                    .first,
              )
              .dx;
          expect(capsuleLeft, closeTo(headlineLeft, 0.5), reason: value);
          expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        }
      });
    }
  }
}
