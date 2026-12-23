import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/app_feedback.dart';

import '../support/hig_screenshot_scenes.dart';

const _statusBar = 59.0;
final _errorBanner = find.byKey(const ValueKey('app-error-banner'));

void _useStatusBar(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(402, 874);
  tester.view.padding = const FakeViewPadding(top: _statusBar);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBar);
  addTearDown(tester.view.reset);
}

double _contentTopInset(WidgetTester tester) {
  final inset = tester.widget<AppErrorBannerInset>(
    find.byType(AppErrorBannerInset).first,
  );
  return MediaQuery.paddingOf(
    tester.element(find.byWidget(inset.child).first),
  ).top;
}

HigScene _scene(String name) => higScenes().singleWhere((s) => s.name == name);

void main() {
  testWidgets('錯誤橫幅場景之後的場景仍保留狀態列高度', (tester) async {
    _useStatusBar(tester);
    var bannerShown = false;
    await runHigScene(tester, _scene('auth-login-error'), ThemeMode.light, (
      _,
    ) async {
      bannerShown = _errorBanner.evaluate().isNotEmpty;
    });
    expect(bannerShown, isTrue);

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      double? inset;
      await runHigScene(tester, _scene('trips-list'), mode, (_) async {
        expect(_errorBanner, findsNothing);
        inset = _contentTopInset(tester);
      });
      expect(inset, _statusBar, reason: '$mode');
    }
  });

  testWidgets('元件展示頁也會清掉前一個畫面留下的錯誤橫幅狀態', (tester) async {
    _useStatusBar(tester);
    await runHigScene(
      tester,
      _scene('auth-login-error'),
      ThemeMode.light,
      (_) async {},
    );
    await runHigComponentsScene(tester, ThemeMode.light, (_) async {});
    await tester.pumpWidget(
      const MaterialApp(home: AppErrorBannerInset(child: Text('探針'))),
    );
    expect(
      MediaQuery.paddingOf(tester.element(find.text('探針'))).top,
      _statusBar,
    );
  });

  testWidgets('歡迎頁登入失敗時，橫幅下方不再多留一段狀態列高度', (tester) async {
    _useStatusBar(tester);
    final titleTops = <double>[];
    for (final name in ['auth-login', 'auth-login-error']) {
      await runHigScene(tester, _scene(name), ThemeMode.light, (_) async {
        final contentTop = _errorBanner.evaluate().isEmpty
            ? _statusBar
            : tester.getRect(_errorBanner).bottom;
        titleTops.add(
          tester.getRect(find.text('Tripline').first).top - contentTop,
        );
      });
    }
    await tester.pumpWidget(const SizedBox());
    expect(titleTops.last, moreOrLessEquals(titleTops.first, epsilon: 1));
  });
}
