import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/auth_redirect_policy.dart';
import 'package:tripline/app/root_tabs.dart';
import 'package:tripline/features/shell/apple_root_tab_bar.dart';
import 'package:tripline/theme/app_theme.dart';

import '../helpers/root_tab_probe_router.dart';

void main() {
  test('root tab 表格依序是行程、地圖、分帳、收藏、Bot', () {
    expect(
      [for (final tab in RootTab.values) (tab.label, tab.path)],
      [
        ('行程', '/trips'),
        ('地圖', '/map'),
        ('分帳', '/expense'),
        ('收藏', '/favorites'),
        ('Bot', '/bot'),
      ],
    );
  });

  test('分帳 tab 兩態都用 arrow_right_arrow_left_circle_fill', () {
    expect(
      (RootTab.expense.icon, RootTab.expense.activeIcon),
      (
        CupertinoIcons.arrow_right_arrow_left_circle_fill,
        CupertinoIcons.arrow_right_arrow_left_circle_fill,
      ),
    );
  });

  test('每個 root tab 的路徑都是 shell 內容頁', () {
    for (final tab in RootTab.values) {
      expect(isShellContentLocation(tab.path), isTrue, reason: tab.path);
    }
  });

  testWidgets('tab bar 依表格順序列出每個 root tab，點選後到該 tab 的路徑', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = rootTabProbeRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tabBar = tester.widget<AppleRootTabBar>(find.byType(AppleRootTabBar));
    expect(tabBar.focusNodes, hasLength(RootTab.values.length));

    final centers = [
      for (final tab in RootTab.values)
        tester.getCenter(find.byKey(ValueKey('root-tab-${tab.label}'))).dx,
    ];
    expect(centers, orderedEquals([...centers]..sort()));

    for (final tab in RootTab.values) {
      await tester.tap(find.byKey(ValueKey('root-tab-${tab.label}')));
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.path, tab.path);
      expect(find.text(rootTabProbeMarker(tab)), findsOneWidget);
    }
  });
}
