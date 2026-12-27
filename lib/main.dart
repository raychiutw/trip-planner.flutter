/// Tripline app 進入點。
library;

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'api/api_client.dart';
import 'api/cache/cache_migration.dart';
import 'api/cache/drift_cache_store.dart';
import 'api/dpop/proof_key_store.dart';
import 'api/oauth/oauth_providers.dart';
import 'api/oauth/oauth_token_store.dart';
import 'api/providers.dart';
import 'app/hardware_proof_key_store.dart';
import 'app/web_auth_launcher.dart';
import 'app/android_unlock_gate.dart';
import 'app/web_theme.dart';
import 'app/accessibility_scope.dart';
import 'app/app_lock.dart';
import 'app/app_lock_host.dart';
import 'app/server_data_refresh.dart';
import 'app/provider_retry.dart';
import 'app/adaptive.dart';
import 'app/router.dart';
import 'app/shared_preferences_settings_store.dart';
import 'features/account/account_sheet.dart';
import 'features/account/settings/theme_mode_controller.dart';
import 'features/expense/expense_conflict_view.dart' show notAdoptedMessage;
import 'features/offline/offline_sync.dart';
import 'theme/app_theme.dart';
import 'theme/tokens.dart';
import 'ui/tp_app_bar.dart';

/// 現階段所有產品文案均為繁體中文；新增語系前須先完成整套字串在地化。
const kSupportedLocales = [Locale('zh', 'TW')];

/// App-level retry signal. Widget/integration tests override this with an empty
/// stream so they never depend on a registered platform plugin.
final appNetworkAvailabilityProvider = Provider<Stream<bool>>(
  (ref) => networkAvailabilityStream(Connectivity()),
);

/// 先送一次 [Connectivity.checkConnectivity] 的現況，再接後續變化。
/// `onConnectivityChanged` 不發初始值，冷啟動已離線時橫幅會漏報。
@visibleForTesting
Stream<bool> networkAvailabilityStream(Connectivity connectivity) async* {
  bool online(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
  // 先訂閱再查現況，查詢期間的變化緩衝到初始值之後，不會漏掉。
  final changes = StreamController<bool>();
  final subscription = connectivity.onConnectivityChanged
      .map(online)
      .listen(changes.add);
  try {
    yield online(await connectivity.checkConnectivity());
    yield* changes.stream;
  } finally {
    await subscription.cancel();
    // 沒有 listener 時 close() 的 future 不會完成，故不 await。
    unawaited(changes.close());
  }
}

final _triplineGlassTheme = const GlassThemeData.ios27().copyWith(
  light: GlassThemeVariant.ios27Light.copyWith(
    glowColors: const GlassGlowColors(primary: TpSystemColorsLight.tint),
  ),
  dark: GlassThemeVariant.ios27Dark.copyWith(
    glowColors: const GlassGlowColors(primary: TpSystemColorsDark.tint),
  ),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  final settingsStore = SharedPreferencesSettingsStore();
  final initialThemeMode = await loadInitialThemeMode(settingsStore);
  // 冷啟動第一幀就要知道有沒有開 App 鎖，才不會先閃出內容再鎖。
  final initialAppLock = await loadInitialAppLockEnabled(settingsStore);
  // 開永續離線快取 DB（目錄取 app documents），override 預設的記憶體版。
  // 開啟失敗(磁碟/權限/檔案損毀)時退回預設 InMemory,不阻擋 app 啟動。
  DriftCacheStore? cacheStore;
  try {
    final docsDir = await getApplicationDocumentsDirectory();
    cacheStore = DriftCacheStore(openCacheDatabase(docsDir.path));
    // 舊版是 sembast。既有使用者裝置上可能還躺著沒同步的離線編輯 —— 不搬就是
    // 永久遺失，所以先搬再讓 app 起來。失敗不擋啟動(舊檔留著,下次再試)。
    await migrateSembastCacheToDrift(
      directoryPath: docsDir.path,
      target: cacheStore,
    );
  } catch (_) {
    cacheStore = null;
  }
  runApp(
    LiquidGlassWidgets.wrap(
      theme: _triplineGlassTheme,
      adaptiveQuality: true,
      child: AppAccessibilityScope(
        child: ProviderScope(
          retry: appProviderRetry,
          overrides: [
            settingsStoreProvider.overrideWithValue(settingsStore),
            oauthTokenStoreProvider.overrideWithValue(
              createProductionTokenStore(LocalAuthBiometricAuthenticator()),
            ),
            proofKeyStoreProvider.overrideWithValue(
              FallbackProofKeyStore(
                hardware: HardwareProofKeyStore(),
                software: SoftwareProofKeyStore(vault: FlutterSecureVault()),
              ),
            ),
            authorizationLauncherProvider.overrideWithValue(
              const WebAuthLauncher(),
            ),
            webThemeProvider.overrideWith(
              (ref) =>
                  () => resolveWebTheme(
                    ref.read(themeModeProvider),
                    PlatformDispatcher.instance.platformBrightness,
                  ),
            ),
            themeModeProvider.overrideWith(
              () => ThemeModeController(initialMode: initialThemeMode),
            ),
            appLockProvider.overrideWith(
              () => AppLockController(initialEnabled: initialAppLock),
            ),
            if (cacheStore != null)
              cacheStoreProvider.overrideWithValue(cacheStore),
          ],
          child: const TriplineApp(),
        ),
      ),
    ),
  );
}

/// 根 widget：套用 Tripline theme 與 go_router 路由。
/// 啟動與每次回前景時嘗試把離線佇列同步回後端(線上才會真正排空)。
class TriplineApp extends ConsumerStatefulWidget {
  const TriplineApp({super.key});

  @override
  ConsumerState<TriplineApp> createState() => _TriplineAppState();
}

class _TriplineAppState extends ConsumerState<TriplineApp> {
  late final AppLifecycleListener _lifecycle;
  late final StreamSubscription<bool> _connectivity;
  late final ProviderSubscription<ApiClient> _apiClient;
  late final ProviderSubscription<String?> _userId;
  StreamSubscription<NotAdopted>? _notAdopted;
  final List<VoidCallback> _dismissNotAdopted = [];

  @override
  void initState() {
    super.initState();
    _connectivity = ref
        .read(appNetworkAvailabilityProvider)
        .listen(
          (isOnline) => ref
              .read(offlineSyncControllerProvider.notifier)
              .handleNetworkAvailability(isOnline),
          onError: (_) {},
        );
    _apiClient = ref.listenManual(apiClientProvider, (_, client) {
      unawaited(_notAdopted?.cancel());
      _notAdopted = client.notAdopted.listen(_explainNotAdopted);
    }, fireImmediately: true);
    _userId = ref.listenManual(
      authStateProvider.select((auth) => auth.value?.id),
      (_, _) {
        for (final dismiss in _dismissNotAdopted) {
          dismiss();
        }
        _dismissNotAdopted.clear();
      },
    );
    _lifecycle = AppLifecycleListener(onResume: _syncOffline);
    // 冷啟動時也排空上次離線殘留的佇列。
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncOffline());
  }

  void _explainNotAdopted(NotAdopted dropped) {
    final context = ref
        .read(appRouterProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    final message = notAdoptedMessage(dropped.conflict, dropped.fields);
    if (context == null || message == null) return;
    _dismissNotAdopted.add(
      showAppNotice(context, message, visibleFor: const Duration(seconds: 8)),
    );
  }

  void _syncOffline() =>
      ref.read(offlineSyncControllerProvider.notifier).sync();

  @override
  void dispose() {
    unawaited(_connectivity.cancel());
    unawaited(_notAdopted?.cancel());
    _apiClient.close();
    _userId.close();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Tripline',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      highContrastTheme: AppTheme.light(highContrast: true),
      darkTheme: AppTheme.dark(),
      highContrastDarkTheme: AppTheme.dark(highContrast: true),
      themeMode: ref.watch(themeModeProvider),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: kSupportedLocales,
      routerConfig: ref.watch(appRouterProvider),
      builder: (context, child) => RefreshServerDataOnResume(
        child: AppLockHost(
          child: TpAccountActionScope(
            onOpen: (buttonContext) =>
                unawaited(showAccountSheet(buttonContext)),
            child: AppKeyboardDismissRegion(
              child: SlidableAutoCloseBehavior(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
