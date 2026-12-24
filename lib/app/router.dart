/// 全 app 路由：StatefulShellRoute root tab branches + 認證 redirect。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/providers.dart';
import '../features/auth/account_flow_screens.dart';
import '../features/auth/welcome_route.dart';
import '../features/bot/bot_screen.dart';
import '../features/bot/connect/bot_connect_screen.dart';
import '../features/expense/expense_detail_screen.dart';
import '../features/expense/expense_members_screen.dart';
import '../features/expense/expense_pane_link.dart';
import '../features/expense/expense_screen.dart';
import '../features/expense/expense_settlement_screen.dart';
import '../features/favorites/add_to_trip/add_to_trip_screen.dart';
import '../features/favorites/favorites_providers.dart';
import '../features/favorites/favorites_screen.dart';
import '../features/favorites/explore/explore_screen.dart';
import '../features/invite/invite_screen.dart';
import '../features/map/global_map_screen.dart';
import '../features/map/map_adapter.dart';
import '../features/share/public_share_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/invalid_link_screen.dart';
import '../features/trip_detail/entry_action_route_screen.dart';
import '../features/trip_detail/entry_add_route_screen.dart';
import '../features/trip_detail/entry_edit_route_screen.dart';
import '../features/trip_detail/entry_poi_screen.dart';
import '../features/trip_detail/trip_map_screen.dart';
import '../features/trip_detail/trip_notes_screen.dart';
import '../models/note_section.dart';
import '../features/trip_detail/trip_print_screen.dart';
import '../features/trip_detail/trip_timeline_screen.dart';
import '../features/trips/audit/trip_audit_screen.dart';
import '../features/trips/collab/collab_screen.dart';
import '../features/trips/create/create_trip_screen.dart';
import '../features/trips/edit/edit_trip_screen.dart';
import '../features/trips/health/trip_health_screen.dart';
import '../features/trips/share/share_screen.dart';
import '../features/trips/trips_list_screen.dart';
import '../models/add_to_trip.dart';
import 'adaptive.dart' show AppTaskSheetPage;
import 'auth_redirect_policy.dart';
import 'legacy_aliases.dart';
import 'right_pane.dart';
import 'root_tabs.dart';
import 'trip_pane_link.dart';

/// app 路由（redirect 讀 authStateProvider；auth 變化經 refreshListenable 重算）。
final appRouterProvider = Provider<GoRouter>((ref) {
  final mapBuilder = ref.watch(tripMapCanvasBuilderProvider);
  // 橋接 authStateProvider 變化 → GoRouter 重新評估 redirect
  final authChangeNotifier = ValueNotifier<int>(0);
  ref.onDispose(authChangeNotifier.dispose);
  ref.listen(authStateProvider, (previous, next) {
    authChangeNotifier.value++;
  });

  late final GoRouter router;
  bool isOpen(GoRouterState state) {
    bool contains(List<RouteMatchBase> matches) => matches.any(
      (match) =>
          match.matchedLocation == state.matchedLocation ||
          match is ShellRouteMatch && contains(match.matches),
    );
    return contains(router.routerDelegate.currentConfiguration.matches);
  }

  GoRouterRedirect toRightPane(TripPaneTask task) =>
      (context, state) => isOpen(state) || state.extra == tripPaneFullPage
      ? null
      : tripPaneRedirect(context, state.pathParameters, task);

  String? toExpensePane(BuildContext context, GoRouterState state) =>
      state.extra == tripPaneFullPage || isOpen(state)
      ? null
      : expensePaneRedirect(context, state.pathParameters);

  router = GoRouter(
    initialLocation: '/trips',
    errorBuilder: (context, state) => const InvalidLinkScreen(),
    refreshListenable: authChangeNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      return authRedirect(
        isLoading: authState.isLoading,
        isLoggedIn: authState.value != null,
        uri: state.uri,
      );
    },
    routes: [
      // 登入流程只有歡迎頁；舊 /login 連結（驗證信、分享、邀請）轉到歡迎頁。
      GoRoute(
        path: '/login',
        redirect: (context, state) => welcomeLocationFromLogin(state.uri),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => WelcomeRoute(
          emailVerified: state.uri.queryParameters['verified'] == '1',
        ),
      ),
      GoRoute(
        path: '/signup',
        builder: (context, state) => SignupScreen(
          invitationToken: state.uri.queryParameters['invitation'],
        ),
      ),
      GoRoute(
        path: '/signup/check-email',
        builder: (context, state) => EmailVerifyPendingScreen(
          email: state.uri.queryParameters['email'] ?? '',
          invitationError: state.uri.queryParameters['invitationError'],
        ),
      ),
      GoRoute(
        path: '/login/forgot',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/auth/password/reset',
        builder: (context, state) => ResetPasswordScreen(
          key: ValueKey(state.uri.queryParameters['token'] ?? ''),
          token: state.uri.queryParameters['token'] ?? '',
        ),
      ),
      GoRoute(
        path: '/auth/verify-email',
        builder: (context, state) => VerifyEmailScreen(
          key: ValueKey(state.uri.queryParameters['token'] ?? ''),
          token: state.uri.queryParameters['token'] ?? '',
        ),
      ),
      // Web 舊路徑由一張表產生，帳號 sheet 來源由 query 指定。
      ...legacyAliasRoutes(),
      // 建立/編輯行程:shell 外全螢幕表單(避開 /trips/:tripId 衝突)
      GoRoute(
        path: '/new-trip',
        pageBuilder: (context, state) => AppTaskSheetPage<void>(
          key: state.pageKey,
          fallbackLocation: '/trips',
          child: const CreateTripScreen(),
        ),
      ),
      GoRoute(
        path: '/edit-trip/:tripId',
        pageBuilder: (context, state) => AppTaskSheetPage<void>(
          key: state.pageKey,
          fallbackLocation:
              '/trips/${Uri.encodeComponent(state.pathParameters['tripId']!)}',
          child: EditTripScreen(tripId: state.pathParameters['tripId']!),
        ),
      ),
      GoRoute(
        path: '/bot/connect',
        pageBuilder: (context, state) => MaterialPage<bool>(
          fullscreenDialog: true,
          child: BotConnectScreen(
            fromTokenId: state.uri.queryParameters['from'],
          ),
        ),
      ),
      GoRoute(
        path: '/oauth/consent',
        builder: (context, state) =>
            const InvalidLinkScreen(message: '請返回原本的瀏覽器，從該處重新完成授權。'),
      ),
      GoRoute(
        path: '/invite',
        builder: (context, state) =>
            InviteScreen(token: state.uri.queryParameters['token'] ?? ''),
      ),
      GoRoute(
        path: '/s/:token',
        builder: (context, state) =>
            PublicShareScreen(token: state.pathParameters['token']!),
      ),
      // 停留點的新增/編輯/複製/移動與管理地點都是視窗,網址不變。
      GoRoute(
        path: '/trips/:tripId/entries/new',
        pageBuilder: (context, state) => AppTaskSheetPage<void>(
          key: state.pageKey,
          fallbackLocation:
              '/trips/${Uri.encodeComponent(state.pathParameters['tripId']!)}',
          child: EntryAddRouteScreen(
            tripId: state.pathParameters['tripId']!,
            initialDayNum: int.tryParse(state.uri.queryParameters['day'] ?? ''),
            initialMode: _entryAddModeFromQuery(
              state.uri.queryParameters['mode'],
            ),
            initialRegion: state.uri.queryParameters['region'],
            mapBuilder: mapBuilder,
          ),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId/entries/:eid/edit',
        redirect: toRightPane(TripPaneTask.edit),
        pageBuilder: (context, state) => _entrySheetPage(
          state,
          (tripId, entryId) =>
              EntryEditRouteScreen(tripId: tripId, entryId: entryId),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId/entries/:eid/pois',
        redirect: toRightPane(TripPaneTask.pois),
        pageBuilder: (context, state) => _entrySheetPage(
          state,
          (tripId, entryId) => EntryPoiScreen(tripId: tripId, entryId: entryId),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId/entries/:eid/copy',
        redirect: toRightPane(TripPaneTask.copy),
        pageBuilder: (context, state) => _entrySheetPage(
          state,
          (tripId, entryId) => EntryActionRouteScreen(
            tripId: tripId,
            entryId: entryId,
            action: EntryRouteAction.copy,
          ),
        ),
      ),
      GoRoute(
        path: '/trips/:tripId/entries/:eid/move',
        redirect: toRightPane(TripPaneTask.move),
        pageBuilder: (context, state) => _entrySheetPage(
          state,
          (tripId, entryId) => EntryActionRouteScreen(
            tripId: tripId,
            entryId: entryId,
            action: EntryRouteAction.move,
          ),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => Consumer(
          builder: (context, ref, _) => AppShell(
            navigationShell: navigationShell,
            showRootTab:
                isShellContentLocation(state.uri.path) &&
                ref.watch(authStateProvider).value != null &&
                !(state.uri.path == RootTab.favorites.path &&
                    ref.watch(favoritesSelectingProvider)),
            showSidebar: ref.watch(authStateProvider).value != null,
            exploreSelected: state.uri.path == AppShell.explorePath,
            accountPage: state.uri.queryParameters['account'],
            accountReturnLocation: withoutAccount(state.uri),
          ),
        ),
        branches: [
          for (final tab in RootTab.values)
            StatefulShellBranch(
              routes: [
                _rootTabRoute(tab, mapBuilder, toExpensePane),
                if (tab == RootTab.trips) ...[
                  GoRoute(
                    path: '/collab/:tripId',
                    builder: (context, state) =>
                        CollabScreen(tripId: state.pathParameters['tripId']!),
                  ),
                  GoRoute(
                    path: '/share-trip/:tripId',
                    redirect: toRightPane(TripPaneTask.share),
                    builder: (context, state) =>
                        ShareScreen(tripId: state.pathParameters['tripId']!),
                  ),
                ],
              ],
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

GoRoute _rootTabRoute(
  RootTab tab,
  TripMapCanvasBuilder? mapBuilder,
  GoRouterRedirect toExpensePane,
) => switch (tab) {
  RootTab.trips => GoRoute(
    path: tab.path,
    redirect: (context, state) => selectedTripAlias(state.uri),
    builder: (context, state) => const TripsListScreen(),
    routes: [
      GoRoute(
        path: ':tripId',
        builder: (context, state) => AppRightPaneHost(
          subject: state.pathParameters['tripId']!,
          idlePane: (_) => TripMapScreen(
            tripId: state.pathParameters['tripId']!,
            mapBuilder: mapBuilder,
            embedded: true,
          ),
          child: TripTimelineScreen(
            tripId: state.pathParameters['tripId']!,
            initialEntryId: entryFocusFromQuery(state.uri),
            initialDayNum: dayFocusFromQuery(state.uri),
            paneRequest: tripPaneFromQuery(state.uri),
            startSorting: tripSortFromQuery(state.uri),
          ),
        ),
        routes: [
          GoRoute(
            path: 'map',
            redirect: (context, state) =>
                rootMapAlias(state.pathParameters, state.uri),
          ),
          GoRoute(
            path: 'notes',
            builder: (context, state) =>
                TripNotesScreen(tripId: state.pathParameters['tripId']!),
            routes: [
              GoRoute(
                path: ':section',
                redirect: (context, state) => _noteSectionOf(state) == null
                    ? '/trips/${Uri.encodeComponent(state.pathParameters['tripId']!)}/notes'
                    : null,
                builder: (context, state) => TripNotesScreen(
                  tripId: state.pathParameters['tripId']!,
                  section: _noteSectionOf(state),
                ),
              ),
            ],
          ),
          GoRoute(
            path: 'print',
            builder: (context, state) =>
                TripPrintScreen(tripId: state.pathParameters['tripId']!),
          ),
          GoRoute(
            path: 'health',
            builder: (context, state) =>
                TripHealthScreen(tripId: state.pathParameters['tripId']!),
          ),
          GoRoute(
            path: 'audit',
            builder: (context, state) =>
                TripAuditScreen(tripId: state.pathParameters['tripId']!),
          ),
        ],
      ),
    ],
  ),
  RootTab.map => GoRoute(
    path: tab.path,
    builder: (context, state) => GlobalMapScreen(
      initialTripId: state.uri.queryParameters['tripId'],
      initialEntryId: entryFocusFromQuery(state.uri),
      initialDayNum: dayFocusFromQuery(state.uri),
      mapBuilder: mapBuilder,
    ),
  ),
  RootTab.expense => GoRoute(
    path: tab.path,
    builder: (context, state) => ExpenseScreen(
      initialTripId: state.uri.queryParameters['tripId'],
      paneRequest: expensePaneFromQuery(state.uri),
    ),
    routes: [
      GoRoute(
        path: ':tripId/members',
        builder: (context, state) =>
            ExpenseMembersScreen(tripId: state.pathParameters['tripId']!),
      ),
      GoRoute(
        path: ':tripId/settlement',
        redirect: toExpensePane,
        builder: (context, state) =>
            ExpenseSettlementScreen(tripId: state.pathParameters['tripId']!),
      ),
      GoRoute(
        path: ':tripId/expenses/:expenseId',
        redirect: toExpensePane,
        builder: (context, state) => ExpenseDetailScreen(
          tripId: state.pathParameters['tripId']!,
          expenseId: state.pathParameters['expenseId']!,
        ),
      ),
    ],
  ),
  RootTab.favorites => GoRoute(
    path: tab.path,
    builder: (context, state) => const FavoritesScreen(),
    routes: [
      GoRoute(
        path: 'explore',
        builder: (context, state) =>
            ExploreScreen(fromFavorites: state.extra == exploreFromFavorites),
      ),
      GoRoute(
        path: ':favoriteId/add-to-trip',
        builder: (context, state) => AddToTripRouteScreen(
          favoriteMode: true,
          favoriteId: int.tryParse(state.pathParameters['favoriteId'] ?? ''),
          uri: state.uri,
        ),
      ),
      GoRoute(
        path: 'add-to-trip',
        builder: (context, state) => AddToTripRouteScreen(
          args: state.extra is AddToTripArgs
              ? state.extra! as AddToTripArgs
              : null,
          uri: state.uri,
        ),
      ),
    ],
  ),
  RootTab.bot => GoRoute(
    path: tab.path,
    builder: (context, state) => const BotScreen(),
  ),
};

EntryAddMode _entryAddModeFromQuery(
  String? value, {
  EntryAddMode fallback = EntryAddMode.custom,
}) {
  for (final mode in EntryAddMode.values) {
    if (value == mode.name) return mode;
  }
  return fallback;
}

/// shell 外整頁 modal 的轉場(自下滑入),與新增/編輯行程一致。
Page<void> _modalPage(Widget child) =>
    MaterialPage<void>(fullscreenDialog: true, child: child);

Page<void> _entrySheetPage(
  GoRouterState state,
  Widget Function(String tripId, int entryId) build,
) {
  final child = _entryRoute(state, build);
  if (child is InvalidLinkScreen) return _modalPage(child);
  return AppTaskSheetPage<void>(
    key: state.pageKey,
    fallbackLocation:
        '/trips/${Uri.encodeComponent(state.pathParameters['tripId']!)}',
    child: child,
  );
}

/// 所有停留點操作共用的外部 ID 解析；無效值不進入資料畫面。
Widget _entryRoute(
  GoRouterState state,
  Widget Function(String tripId, int entryId) build,
) {
  final rawId = state.pathParameters['eid'];
  final entryId = rawId != null && RegExp(r'^[0-9]+$').hasMatch(rawId)
      ? int.tryParse(rawId)
      : null;
  if (entryId == null || entryId <= 0) return const InvalidLinkScreen();
  return build(state.pathParameters['tripId']!, entryId);
}

NoteSection? _noteSectionOf(GoRouterState state) =>
    NoteSection.values.asNameMap()[state.pathParameters['section']];
