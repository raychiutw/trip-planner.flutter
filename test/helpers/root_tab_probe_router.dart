import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/root_tabs.dart';
import 'package:tripline/features/shell/app_shell.dart';

String rootTabProbeMarker(RootTab tab) => 'PROBE-${tab.name.toUpperCase()}';

List<StatefulShellBranch> rootTabProbeBranches({
  Map<RootTab, Widget> children = const {},
  Map<RootTab, StatefulShellBranch> branches = const {},
}) => [
  for (final tab in RootTab.values)
    branches[tab] ??
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: tab.path,
              builder: (_, _) => children[tab] ?? Text(rootTabProbeMarker(tab)),
            ),
          ],
        ),
];

GoRouter rootTabProbeRouter({
  String initialLocation = '/bot',
  Map<RootTab, Widget> children = const {},
  Map<RootTab, StatefulShellBranch> branches = const {},
}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: rootTabProbeBranches(children: children, branches: branches),
    ),
  ],
);
