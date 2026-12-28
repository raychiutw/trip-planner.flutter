/// HIG 修補（#415–#430）的截圖情境：每個情境用 fixture／provider override 灌資料，
/// 淺色與深色都走 App 自己的 `themeModeProvider`（`ThemeModeController(initialMode:)`），
/// 不依賴 `simctl ui appearance`。全部走 mock repository，不碰 prod。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart'
    show
        CupertinoActionSheetAction,
        CupertinoIcons,
        CupertinoDatePicker,
        CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:dio/dio.dart'
    show DioException, DioExceptionType, RequestOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/auth_repository.dart' show AccountDeletionPreview;
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/api/cache/cache_store.dart'
    show ConflictKind, ConflictRecord, QueuedMutation;
import 'package:tripline/api/oauth/oauth_login_service.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/settings_store.dart';
import 'package:tripline/api/share_repository.dart';
import 'package:tripline/app/app_form_page.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/app/app_feedback.dart' show showAppError;
import 'package:tripline/app/app_lock.dart';
import 'package:tripline/app/app_version.dart';
import 'package:tripline/app/router.dart';
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/account/settings/theme_mode_controller.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart';
import 'package:tripline/features/favorites/favorites_providers.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/features/trip_detail/trip_providers.dart';
import 'package:tripline/features/trips/edit/edit_trip_screen.dart';
import 'package:tripline/main.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/segment.dart';
import 'package:tripline/models/place_details.dart';
import 'package:tripline/models/place_prediction.dart';
import 'package:tripline/models/poi_favorite.dart';
import 'package:tripline/models/day.dart' show TripDay;
import 'package:tripline/models/entry.dart'
    show EntryPoiInfo, TimelineEntry, Travel;
import 'package:tripline/models/note_section.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/models/oauth.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/models/share.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_audit.dart';
import 'package:tripline/models/trip_health.dart';
import 'package:tripline/models/trip_poi_health.dart';
import 'package:tripline/models/trip_member.dart';
import 'package:tripline/models/trip_share.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_chip.dart';
import 'package:tripline/ui/tp_picker_field.dart';
import 'package:tripline/ui/tp_segmented_control.dart';
import 'package:tripline/ui/tp_form.dart';

import '../helpers/fake_biometric.dart';
import 'app_flow_fixture.dart';
import 'menu_probe.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

class MockShareRepository extends Mock implements ShareRepository {}

class MockPoiRepository extends Mock implements PoiRepository {}

const higUser = UserInfo(
  id: 'u-1',
  email: 'ray@example.com',
  displayName: 'Ray',
  emailVerified: true,
);

/// 一個情境用的全部 fake（每個情境、每種明暗都重建，避免狀態外洩）。
class HigFakes {
  HigFakes._(this.fixture, this.account, this.share, this.poi);

  final AppFlowFixture fixture;
  final MockAccountRepository account;
  final MockShareRepository share;
  final MockPoiRepository poi;

  /// 預設 offline 假訊號；情境可改成 false 觸發「目前離線」橫幅。
  Stream<bool> network = const Stream<bool>.empty();

  /// App 鎖情境：非 null 時以此初始狀態啟動；[biometric] 預設永不回應，
  /// 畫面才會停在鎖定頁而不是自動解鎖。
  bool? appLockEnabled;

  /// 預設裝置沒有生物辨識：否則每個已登入場景都會被「要用 Face ID 登入嗎？」詢問蓋住，
  /// 截圖與量測量到的是對話框而不是畫面本體。需要的場景自行換成 [_PendingBiometric]。
  BiometricAuthenticator biometric = _NoBiometric();

  /// 停留點詳情的 watch 流（[_entryDetailLive] 建立）：場景在 act 裡往裡面送「協作者的新版本」，
  /// 造出編輯 sheet 的「遠端衝突」狀態。用 StreamController 而不是 Stream.value，是因為衝突要在
  /// 使用者已經改了欄位之後才發生，順序無法靠一次性 stub 表達。
  StreamController<TimelineEntry>? entryDetail;

  /// 交通段目前「伺服器上的」內容：每次（重新）訂閱 watchSegments 都回這份。交通 sheet 是 409 後
  /// 才 invalidate 並重新訂閱來取得對方版本，所以改這個欄位就等於協作者改了資料。
  List<TripSegment> segmentsNow = const [];

  MockAuthRepositoryAlias get auth => fixture.auth;
  MockTripRepository get trips => fixture.trips;
  MockMapRepository get map => fixture.map;
  MockExpenseRepository get expense => fixture.expense;
  StreamController<List<PoiFavorite>> get favoritesStream =>
      fixture.favoritesStream;

  factory HigFakes.create({required ThemeMode mode, required bool loggedIn}) {
    final fixture = AppFlowFixture.loggedOut(initialThemeMode: mode);
    final account = MockAccountRepository();
    final share = MockShareRepository();
    final poi = MockPoiRepository();
    when(fixture.auth.fetchAccountDeletionPreview).thenAnswer(
      (_) async => const AccountDeletionPreview(
        hasPassword: true,
        tripsOwned: 2,
        collaboratorsAffected: 3,
      ),
    );
    if (loggedIn) {
      fixture.session.signedIn = true;
      when(fixture.auth.currentUser).thenAnswer((_) async => higUser);
    }
    when(() => account.fetchAccountStats()).thenAnswer(
      (_) async =>
          const AccountStats(tripCount: 3, totalDays: 10, collaboratorCount: 4),
    );
    when(() => account.fetchAccountSessions()).thenAnswer(
      (_) async => AccountSessionsPage.fromJson({
        'current_sid': 's1',
        'sessions': [
          {
            'sid': 's1',
            'ua_summary': 'Tripline iOS · iPhone',
            'ip_hash_prefix': 'a1b2c3',
            'created_at': '2026-10-01T08:00:00Z',
            'last_seen_at': '2026-10-10T08:00:00Z',
            'is_current': true,
          },
          {
            'sid': 's2',
            'ua_summary': 'Safari · macOS',
            'ip_hash_prefix': 'd4e5f6',
            'created_at': '2026-09-20T08:00:00Z',
            'last_seen_at': '2026-10-08T08:00:00Z',
            'is_current': false,
          },
        ],
      }),
    );
    when(() => account.fetchConnectedApps()).thenAnswer(
      (_) async => [
        ConnectedApp.fromJson({
          'client_id': 'https://claude.ai/oauth/mcp-client-metadata',
          'app_name': 'Claude',
          'kind': 'mcp_oauth',
          'status': 'active',
          'scopes': ['trips:read', 'trips:write', 'favorites:read'],
          'trip_range': {'kind': 'all'},
          'granted_at': 1760000000000,
        }),
      ],
    );
    registerFallbackValue(const TripRange.all());
    when(
      () => account.fetchAccessTokens(),
    ).thenAnswer((_) async => [higAccessToken()]);
    when(
      () => account.createAccessToken(
        name: any(named: 'name'),
        scopes: any(named: 'scopes'),
        tripRange: any(named: 'tripRange'),
        expiresInDays: any(named: 'expiresInDays'),
      ),
    ).thenAnswer(
      (invocation) async => CreatedAccessToken(
        token: 'tripline_pat_7Hq2xV9mK4pL8nR3sT6wY1zB5cD0eF2g',
        accessToken: AccessToken(
          id: 'at_new',
          name: invocation.namedArguments[#name] as String,
          tokenHint: 'eF2g',
          scopes: invocation.namedArguments[#scopes] as List<String>,
          tripRange: invocation.namedArguments[#tripRange] as TripRange,
          expiresAt: '2027-01-11T00:00:00Z',
          createdAt: '2026-12-12T00:00:00Z',
        ),
      ),
    );
    when(() => account.revokeAccessToken(any())).thenAnswer((_) async {});
    when(() => account.fetchDeveloperApps()).thenAnswer(
      (_) async => [
        DeveloperApp.fromJson({
          'client_id': 'dev1',
          'client_type': 'confidential',
          'app_name': '我的小工具',
          'redirect_uris': ['https://example.com/cb'],
          'allowed_scopes': ['trips:read'],
          'status': 'active',
          'created_at': '2026-09-01T00:00:00Z',
          'updated_at': '2026-09-02T00:00:00Z',
        }),
      ],
    );
    when(() => account.fetchDeveloperApp('dev1')).thenAnswer(
      (_) async => DeveloperApp.fromJson({
        'client_id': 'dev1',
        'client_type': 'confidential',
        'app_name': '我的小工具',
        'redirect_uris': ['https://example.com/cb'],
        'allowed_scopes': ['trips:read'],
        'status': 'active',
        'created_at': '2026-09-01T00:00:00Z',
        'updated_at': '2026-09-02T00:00:00Z',
      }),
    );
    when(() => share.fetchShares(any())).thenAnswer((_) async => const []);
    when(
      () => share.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async => const ShareLink(
        id: 11,
        token: 'demo-token-0123456789',
        url: '/s/demo-token-0123456789',
        label: '給家人',
      ),
    );
    when(
      () => poi.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => [
        PoiSearchResult.fromJson({
          'place_id': 'p1',
          'name': '淺草寺',
          'address': '東京都台東區淺草 2-3-1',
          'category': 'attraction',
          'rating': 4.5,
          'lat': 35.71,
          'lng': 139.79,
        }),
        PoiSearchResult.fromJson({
          'place_id': 'p2',
          'name': '一蘭拉麵 新宿中央東口店',
          'address': '東京都新宿區新宿 3-34-11',
          'category': 'restaurant',
          'rating': 4.2,
          'lat': 35.69,
          'lng': 139.70,
        }),
      ],
    );
    when(
      () => poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer(
      (_) async => (
        results: [
          PoiSearchResult.fromJson({
            'place_id': 'p1',
            'name': '淺草寺',
            'address': '東京都台東區淺草 2-3-1',
            'category': 'attraction',
            'rating': 4.5,
            'lat': 35.71,
            'lng': 139.79,
          }),
          PoiSearchResult.fromJson({
            'place_id': 'p2',
            'name': '一蘭拉麵 新宿中央東口店',
            'address': '東京都新宿區新宿 3-34-11',
            'category': 'restaurant',
            'rating': 4.2,
            'lat': 35.69,
            'lng': 139.70,
          }),
        ],
        nextPageToken: null,
      ),
    );
    when(
      fixture.favorites.fetchFavorites,
    ).thenAnswer((_) async => releaseSmokeFavorites);
    when(() => fixture.collab.fetchInvitation(any())).thenAnswer(
      (_) async => const InvitationDetails(
        tripId: 'okinawa',
        tripTitle: '沖繩家族之旅',
        invitedEmail: 'ray@example.com',
        inviterDisplayName: 'Mia',
        inviterEmail: 'mia@example.com',
        expiresAt: '2026-11-01T00:00:00Z',
      ),
    );
    when(
      () => fixture.trips.fetchDays(any()),
    ).thenAnswer((_) async => releaseSmokeDays);
    when(
      () => fixture.trips.fetchNotes(any()),
    ).thenAnswer((_) async => higNotes);
    when(
      () => fixture.trips.fetchFreshNotes(any()),
    ).thenAnswer((_) async => higNotes);
    when(
      () => fixture.trips.watchNotes('okinawa'),
    ).thenAnswer((_) => Stream.value(higNotes));
    when(
      () => fixture.trips.fetchPublicTripShare(any()),
    ).thenAnswer((_) async => higPublicShare);
    return HigFakes._(fixture, account, share, poi);
  }

  /// 與 `AppFlowFixture.app` 相同的 override 鏈，再補 account／share／poi 與網路訊號。
  Widget buildApp({
    double textScale = 1.0,
    bool highContrast = false,
    bool reduceTransparency = false,
  }) {
    final f = fixture;
    final app = ProviderScope(
      key: UniqueKey(),
      // 與 widget test 慣例相同:關掉自動 retry,才拍得到真正的錯誤態
      // (產品行為見 #471)。
      retry: (retryCount, error) => null,
      overrides: [
        ...f.authOverrides,
        biometricAuthenticatorProvider.overrideWithValue(biometric),
        appLockProvider.overrideWith(
          () => AppLockController(initialEnabled: appLockEnabled ?? false),
        ),
        apiClientProvider.overrideWithValue(f.apiClient),
        authRepositoryProvider.overrideWithValue(f.auth),
        tripRepositoryProvider.overrideWithValue(f.trips),
        collabRepositoryProvider.overrideWithValue(f.collab),
        favoritesRepositoryProvider.overrideWithValue(f.favorites),
        favoritesProvider.overrideWith((ref) => f.favoritesStream.stream),
        offlinePendingCountProvider.overrideWith(
          (ref) => f.pendingCountStream.stream,
        ),
        mapRepositoryProvider.overrideWithValue(f.map),
        expenseRepositoryProvider.overrideWithValue(f.expense),
        settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
        tripMapCanvasBuilderProvider.overrideWithValue(f.mapCanvasBuilder),
        appNetworkAvailabilityProvider.overrideWithValue(network),
        appVersionProvider.overrideWith(
          (ref) async => releaseSmokeFixtureAppVersion,
        ),
        themeModeProvider.overrideWith(
          () => ThemeModeController(initialMode: f.initialThemeMode!),
        ),
        accountRepositoryProvider.overrideWithValue(account),
        shareRepositoryProvider.overrideWithValue(share),
        poiRepositoryProvider.overrideWithValue(poi),
      ],
      child: const TriplineApp(),
    );
    return _DisplayHost(
      initial: (
        textScale: textScale,
        highContrast: highContrast,
        reduceTransparency: reduceTransparency,
      ),
      child: app,
    );
  }
}

typedef MockAuthRepositoryAlias = MockAuthRepository;

/// 沒有生物辨識的裝置：不會跳出任何生物辨識詢問。
class _NoBiometric implements BiometricAuthenticator {
  @override
  String? get lastFailureCode => null;

  @override
  Future<BiometricKind?> availableKind() async => null;

  @override
  Future<BiometricKind?> biometricLoginKind() async => null;

  @override
  Future<BiometricOutcome> authenticate({
    required String reason,
    bool biometricOnly = false,
  }) => Completer<BiometricOutcome>().future;
}

/// 永遠等待使用者操作的驗證器(Face ID 裝置)。
class _PendingBiometric implements BiometricAuthenticator {
  @override
  String? get lastFailureCode => null;

  @override
  Future<BiometricKind?> availableKind() async => BiometricKind.faceId;

  @override
  Future<BiometricKind?> biometricLoginKind() async => BiometricKind.faceId;

  @override
  Future<BiometricOutcome> authenticate({
    required String reason,
    bool biometricOnly = false,
  }) => Completer<BiometricOutcome>().future;
}

/// 以 MediaQuery 覆寫模擬系統設定：文字大小、提高對比。
typedef _Display = ({
  double textScale,
  bool highContrast,
  bool reduceTransparency,
});

class _DisplayHost extends StatefulWidget {
  const _DisplayHost({required this.initial, required this.child});

  final _Display initial;
  final Widget child;

  @override
  State<_DisplayHost> createState() => _DisplayHostState();
}

class _DisplayHostState extends State<_DisplayHost> {
  late _Display display = widget.initial;

  void show(_Display value) => setState(() => display = value);

  @override
  Widget build(BuildContext context) => AppAccessibilityScope(
    reduceTransparency: display.reduceTransparency,
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(display.textScale),
        highContrast: display.highContrast,
      ),
      child: widget.child,
    ),
  );
}

Future<void> showHigDisplay(
  WidgetTester tester,
  HigScene scene, {
  required ThemeMode theme,
  double? textScale,
  bool highContrast = false,
  bool reduceTransparency = false,
}) async {
  tester.state<_DisplayHostState>(find.byType(_DisplayHost)).show((
    textScale: textScale ?? scene.textScale,
    highContrast: highContrast,
    reduceTransparency: reduceTransparency,
  ));
  unawaited(
    ProviderScope.containerOf(
      tester.element(find.byType(TriplineApp)),
    ).read(themeModeProvider.notifier).setMode(theme),
  );
  await tester.pump();
  await tester.pump(kThemeAnimationDuration);
  await higSettle(tester, settle: scene.settle);
}

final higNotes = TripNotes.fromJson({
  'flights': [
    {
      'id': 1,
      'airline': '長榮航空',
      'flightNo': 'BR108',
      'departAirport': 'TPE',
      'arriveAirport': 'OKA',
      'departAt': '2026-11-01T09:00',
      'arriveAt': '2026-11-01T11:30',
      'cabinClass': '經濟艙',
    },
    {
      'id': 6,
      'sortOrder': 1,
      'airline': '長榮航空',
      'flightNo': 'BR107',
      'departAirport': 'OKA',
      'arriveAirport': 'TPE',
      'departAt': '2026-11-03T12:30',
      'arriveAt': '2026-11-03T13:10',
      'botName': 'MuseBot',
      'botWrittenAt': '2026-10-20 02:00:00',
    },
  ],
  'lodgings': [
    {
      'id': 2,
      'name': '那霸海濱飯店',
      'address': '沖繩縣那霸市西 1-2-3',
      'checkInAt': '2026-11-01',
      'checkOutAt': '2026-11-03',
    },
  ],
  'reservations': [
    {
      'id': 3,
      'kind': 'restaurant',
      'title': '牧志市場燒肉',
      'reservedAt': '2026-11-01T19:00',
      'partySize': 4,
    },
  ],
  'pretripNotes': [
    {
      'id': 4,
      'section': 'pretrip',
      'title': '行前確認',
      'content': '- 護照效期\n- 租車駕照日文譯本',
      'origin': 'ai',
      'managedBy': 'human',
    },
    {
      'id': 7,
      'sortOrder': 1,
      'section': 'pretrip',
      'title': '入境申報',
      'content': '出發前填好 Visit Japan Web，截圖存在手機。',
      'origin': 'ai',
      'managedBy': 'ai',
    },
  ],
  'emergencyContacts': [
    {'id': 5, 'name': '駐那霸辦事處', 'phone': '+81-98-862-7008', 'kind': 'embassy'},
  ],
});

final higPublicShare = PublicTripShare(
  name: 'okinawa',
  title: '沖繩家族之旅',
  countries: 'JP',
  sharedBy: 'Ray',
  destinations: const ['那霸', '首里'],
  days: releaseSmokeDays,
  notes: higNotes,
);

typedef HigCapture = Future<void> Function(String name);

/// 一個要拍的畫面。[tickets] 是這個畫面主要驗的票號。
class HigScene {
  const HigScene(
    this.name,
    this.tickets, {
    this.location,
    this.over = false,
    this.loggedIn = true,
    this.stub,
    this.act,
    this.textScale = 1.0,
    this.settle = true,
    this.proof,
  });

  final String name;
  final String tickets;
  final String? location;

  /// 疊在行程列表上開啟（底部視窗、置中視窗），而不是取代它。
  final bool over;
  final bool loggedIn;
  final FutureOr<void> Function(HigFakes f)? stub;
  final Future<void> Function(WidgetTester tester, HigFakes f)? act;
  final double textScale;

  /// false 時只固定跑幾幀（畫面上有永不停止的動畫，例如載入中）。
  final bool settle;

  /// 證明場景真的渲染出預期畫面（不是空白或錯誤頁）。截圖前會斷言它至少找到一個 widget。
  final Finder Function()? proof;
}

Future<void> higSettle(WidgetTester tester, {bool settle = true}) async {
  if (!settle) {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return;
  }
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
  } on FlutterError {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _resetErrorBanner(WidgetTester tester) async {
  final page = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      home: Scaffold(key: page),
    ),
  );
  final context = page.currentContext!;
  showAppError(context, '');
  ScaffoldMessenger.of(context).removeCurrentMaterialBanner();
  await tester.pump();
}

void _rejectRevokePassword(HigFakes f, String code) {
  f.biometric = FakeBiometricAuthenticator(outcomes: [BiometricOutcome.failed]);
  when(
    () => f.account.revokeOtherAccountSessions(
      password: any(named: 'password', that: isNotNull),
    ),
  ).thenAnswer(
    (_) async => throw ApiError(status: 403, code: code, message: code),
  );
}

Future<void> _submitRevokePassword(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'account-sessions-revoke-others');
  await _tapText(tester, '登出全部');
  await tester.enterText(
    find.byKey(const ValueKey('session-revoke-password')),
    'fake-password',
  );
  await higSettle(tester);
  await _tapKey(tester, 'session-revoke-submit');
}

/// iPad 直向與橫向，[higPadScenes] 兩種都要跑。
const higPadSizes = [Size(834, 1194), Size(1194, 834)];

/// 只在 iPad 寬度成立的場景（#768）；不列入以手機量測的 [higScenes]。
List<HigScene> higPadScenes() => [
  const HigScene('pad-trips-list', '#768', location: '/trips'),
  HigScene(
    'pad-trips-search',
    'flutter#755',
    location: '/trips',
    act: (tester, f) async {
      await _showSidebar(tester, f);
      await _searchTrips(tester, '東京');
    },
    proof: () => find.byTooltip('結束搜尋'),
  ),
  HigScene(
    'pad-trips-search-condition',
    'flutter#755',
    location: '/trips',
    act: (tester, f) async {
      await _showSidebar(tester, f);
      await _searchTrips(tester, '東京');
      await tester.tapAt(
        tester.getBottomRight(find.byType(Scaffold).first) -
            const Offset(20, 200),
      );
      await higSettle(tester);
    },
    proof: () => find.byKey(const ValueKey('trips-search-condition')),
  ),
  HigScene(
    'pad-sidebar',
    '#768',
    location: '/trips/okinawa',
    act: _showSidebar,
    proof: () => find.byKey(const ValueKey('trip-sidebar-item-okinawa')),
  ),
  const HigScene('pad-timeline', '#768', location: '/trips/okinawa'),
  HigScene(
    'pad-timeline-scrolled',
    'flutter#764',
    location: '/trips/okinawa',
    stub: _daysToMove,
    act: (tester, f) async {
      await tester.drag(
        find.byKey(const ValueKey('entry-more-11')),
        const Offset(0, -400),
      );
      await higSettle(tester);
    },
    proof: () => find.byKey(const ValueKey('trip-title-button')),
  ),
  HigScene(
    'pad-stop-expanded',
    'flutter#760',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: _expandStop,
    proof: () => find.byKey(const ValueKey('entry-note-11')),
  ),
  HigScene(
    'pad-trips-list-menu',
    'flutter#765',
    location: '/trips',
    act: (tester, f) async {
      await _tapKey(tester, 'trips-sort-button');
    },
    proof: () => find.byKey(const ValueKey('trips-list-import-trigger')),
  ),
  HigScene(
    'pad-trip-menu',
    'flutter#761',
    location: '/trips/okinawa',
    act: _openTripMenu,
    proof: () => find.byKey(const ValueKey('trip-action-archive')),
  ),
  HigScene(
    'pad-trip-card-menu',
    'flutter#761',
    location: '/trips',
    act: _openTripCardMenu,
    proof: () => find.byKey(const ValueKey('trip-menu-delete-okinawa')),
  ),
  HigScene(
    'pad-stop-menu',
    'flutter#761',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: _openStopMenu,
    proof: () => find.byKey(const ValueKey('entry-delete-11')),
  ),
  const HigScene(
    'pad-trip-create',
    'flutter#753',
    location: '/new-trip',
    over: true,
  ),
  HigScene(
    'pad-trip-create-discard-menu',
    'flutter#753',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _addOkinawa(tester);
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('捨棄變更'),
  ),
  HigScene(
    'pad-trip-create-flexible',
    'flutter#754',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _addOkinawa(tester);
      await _tapText(tester, '大概時間');
    },
    proof: () => find.text('建立後再邀請'),
  ),
  HigScene(
    'pad-trip-edit-days',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: (tester, f) => _showEditRow(tester, 'edit-add-day-end'),
    proof: () => find.text('11/1（日）· 3 個停留點 · 17\u00a0km'),
  ),
  HigScene(
    'pad-trip-edit-shift-preview',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: _pickNewStart,
    proof: () => find.text('11/1（日）→ 11/8（日）'),
  ),
  HigScene(
    'pad-trip-edit-publish-confirm',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: (tester, f) async {
      await _showEditRow(tester, 'edit-published');
      await _tapKey(tester, 'edit-published');
    },
    proof: () => find.text('公開後，任何知道網址的人都能看到完整行程，包含訂位資訊、備註與緊急聯絡人。'),
  ),
  HigScene(
    'pad-trip-edit',
    'flutter#753',
    location: '/trips/okinawa',
    stub: _editableTrip,
    act: (tester, f) async {
      await _tapKey(tester, 'trip-actions-menu');
      await _tapKey(tester, 'trip-action-edit-info');
    },
    proof: () => find.byKey(const ValueKey('edit-done')),
  ),
  HigScene(
    'pad-entry-add',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1&mode=search',
    over: true,
    act: _pickSearchedPlaces,
    proof: () => find.text('新增 2 個停留點'),
  ),
  HigScene(
    'pad-entry-add-custom-incomplete',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    act: (tester, f) async {
      await tester.enterText(
        find.byKey(const ValueKey('custom-stop-name')),
        '集合點',
      );
      await _openAddSearch(tester);
      await _pickSearchedPlaces(tester, f);
    },
    proof: () => find.text('自訂停留點還沒填完：缺位置。補完或清除後才能加入。'),
  ),
  HigScene(
    'pad-entry-add-custom',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: _addressFound,
    act: _pickAddress,
    proof: () => find.textContaining('已選定：首里城公園'),
  ),
  HigScene(
    'pad-pane-edit',
    '#768 flutter#756',
    location: '/trips/okinawa',
    stub: _entryWithPois,
    act: _openEntryEditor,
    proof: () => _inRightPane(find.text('管理地點')),
  ),
  HigScene(
    'pad-pane-places',
    'flutter#756',
    location: '/trips/okinawa',
    stub: _entryWithPois,
    act: (tester, f) async {
      await _openEntryEditor(tester, f);
      await _tapKey(tester, 'entry-edit-manage-pois');
    },
    proof: () => _inRightPane(find.text('時間軸與地圖會顯示這個地點')),
  ),
  HigScene(
    'pad-pane-poi-info',
    'flutter#756',
    location: '/trips/okinawa',
    stub: _entryWithPois,
    act: (tester, f) async {
      await _openEntryEditor(tester, f);
      await _tapKey(tester, 'entry-edit-manage-pois');
      await _tapKey(tester, 'poi-edit-master');
    },
    proof: () => _inRightPane(find.text('訂位資訊')),
  ),
  HigScene(
    'pad-pane-swap',
    'flutter#756',
    location: '/trips/okinawa',
    stub: _entryWithPois,
    act: _swapSearched,
    proof: () => _inRightPane(find.text('10:00–11:00 · 時間不變')),
  ),
  HigScene(
    'pad-pane-swap-custom',
    'flutter#756',
    location: '/trips/okinawa',
    stub: (f) {
      _entryWithPois(f);
      _addressFound(f);
    },
    act: _swapCustom,
    proof: () => _inRightPane(find.textContaining('已選定：首里城公園')),
  ),
  HigScene(
    'pad-pane-move',
    '#768 flutter#757',
    location: '/trips/okinawa',
    stub: _daysToMove,
    act: (tester, f) async {
      await _tapKey(tester, 'entry-more-11');
      await _tapKey(tester, 'entry-move-11');
    },
    proof: () => _inRightPane(find.text('首里城要移動到')),
  ),
  HigScene(
    'pad-pane-share',
    '#768',
    location: '/trips/okinawa',
    act: (tester, f) async {
      await _tapKey(tester, 'trip-actions-menu');
      await _tapKey(tester, 'trip-action-share');
    },
    proof: () => _inRightPane(find.text('分享連結')),
  ),
  HigScene(
    'pad-pane-audit',
    '#768',
    location: '/trips/okinawa',
    stub: (f) => when(
      () => f.fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => const <TripAuditRow>[]),
    act: (tester, f) async {
      await _tapKey(tester, 'trip-actions-menu');
      await _tapKey(tester, 'trip-action-audit');
    },
    proof: () => _inRightPane(find.text('異動紀錄')),
  ),
  HigScene(
    'pad-pane-from-health',
    '#768',
    location: '/trips/okinawa',
    stub: (f) {
      _entryDetailOk(f);
      _poiHealthOk(f);
      when(() => f.fixture.trips.fetchHealthReport(any())).thenAnswer(
        (_) async => const TripHealthReport(
          tripId: 'okinawa',
          userId: 'u-1',
          status: TripHealthStatus.completed,
          createdAt: '2026-10-10T00:00:00Z',
          completedAt: '2026-10-10T00:01:00Z',
          findings: [
            TripHealthFinding(
              severity: TripHealthSeverity.high,
              title: '停留時間太短',
              description: '只停留一小時。',
              actionTarget: TripHealthActionTarget(day: 1, entryId: 11),
            ),
          ],
        ),
      );
    },
    act: (tester, f) async {
      await _tapKey(tester, 'trip-actions-menu');
      await _tapKey(tester, 'trip-action-health');
      await _tapText(tester, '停留時間太短');
      expect(find.text('停留時間太短'), findsNothing);
    },
    proof: () => _inRightPane(find.text('管理地點')),
  ),
  HigScene(
    'pad-trip-health-report',
    '#812',
    location: '/trips/okinawa/health',
    stub: _healthReport,
    proof: () => find.text('3 件事可以調整'),
  ),
  HigScene(
    'pad-travel-edit',
    '#759',
    location: '/trips/okinawa',
    stub: _travelDriving,
    act: (tester, f) async => _tapKey(tester, 'travel-edit-50'),
    proof: () => find.text('5.3 km · 自動計算'),
  ),
  const HigScene('pad-notes', '#768 #763', location: '/trips/okinawa/notes'),
  HigScene(
    'pad-note-edit',
    '#763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async {
      await _tapKey(tester, 'note-add-flights');
      await tester.tap(find.byKey(const ValueKey('note-date-depart_at')));
      await higSettle(tester);
    },
    proof: () => find.byType(CalendarDatePicker),
  ),
  const HigScene('pad-explore', '#768', location: '/favorites/explore'),
  HigScene(
    'pad-explore-custom-region',
    'flutter#764',
    location: '/favorites/explore',
    act: (tester, f) async {
      await _tapKey(tester, 'explore-region');
      await _tapText(tester, '自訂地區…');
    },
    proof: () => find.byKey(const ValueKey('explore-custom-region-field')),
  ),
  HigScene(
    'pad-favorites',
    'flutter#764',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _tapKey(tester, 'favorites-type-restaurant');
    },
    proof: () => find.byKey(const ValueKey('favorites-filter-summary')),
  ),
  HigScene(
    'pad-favorites-menu',
    'flutter#765',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _tapKey(tester, 'favorites-sort-action');
    },
    proof: () => find.byKey(const ValueKey('favorites-select-action')),
  ),
  HigScene(
    'pad-favorites-selecting',
    'flutter#764',
    location: '/favorites',
    act: _selectFirstFavorite,
    proof: () => find.byKey(const ValueKey('favorites-delete-selected')),
  ),
  HigScene(
    'pad-collab-members',
    'flutter#764',
    location: '/collab/okinawa',
    stub: _collabMembers,
    proof: () => find.byKey(const ValueKey('member-actions-2')),
  ),
  const HigScene(
    'pad-account-sessions',
    'flutter#764',
    location: '/trips?account=sessions',
    over: true,
  ),
  HigScene(
    'pad-settlement',
    '#768',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(f),
    proof: () => _inRightPane(find.byKey(const ValueKey('settle-hero'))),
  ),
  HigScene(
    'pad-expense-detail',
    '#763',
    location: '/expense/okinawa/expenses/e-ramen',
    stub: _stubLedgerWithExpenses,
    proof: () =>
        _inRightPane(find.byKey(const ValueKey('expense-detail-content'))),
  ),
  HigScene(
    'pad-expense-menu',
    'flutter#765',
    location: '/expense?tripId=okinawa',
    stub: _stubTableLedger,
    act: (tester, f) async {
      await _tapKey(tester, 'expense-more');
    },
    proof: () => find.byKey(const ValueKey('expense-menu-members')),
  ),
  HigScene(
    'pad-expense-table',
    'flutter#773',
    location: '/expense?tripId=okinawa',
    stub: _stubTableLedger,
    act: (tester, f) => _seedLedgerConflicts(tester),
    proof: () => find.byKey(const ValueKey('expense-table-header')),
  ),
  HigScene(
    'pad-expense-table-selected',
    'flutter#773',
    location: '/expense/okinawa/expenses/e-taxi',
    stub: _stubTableLedger,
    act: (tester, f) => _seedLedgerConflicts(tester),
    proof: () => find.byKey(const ValueKey('expense-row-e-taxi')),
  ),
  HigScene(
    'pad-ax-expense-table-3x',
    'flutter#773',
    location: '/expense?tripId=okinawa',
    textScale: 3,
    stub: _stubTableLedger,
    act: (tester, f) async {
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('expense-row-e-ramen'))),
        alignment: 0.5,
      );
      await higSettle(tester);
    },
    proof: () => find.byKey(const ValueKey('expense-row-e-ramen')),
  ),
  HigScene(
    'pad-expense-add',
    '#763',
    location: '/expense?tripId=okinawa',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) async {
      await _tapKey(tester, 'expense-add');
      await _fillExpense(tester);
    },
    proof: () => find.byKey(const ValueKey('expense-amount-field')),
  ),
  HigScene(
    'pad-map',
    '#768',
    location: '/trips/okinawa/map',
    stub: _day1WithTwoEntries,
    proof: () => find.byKey(const ValueKey('entry-card-12')),
  ),
  const HigScene('pad-expense', '#768', location: '/expense'),
  HigScene(
    'pad-ax-sidebar-3x',
    '#768',
    location: '/trips/okinawa',
    textScale: 3,
    act: _showSidebar,
    proof: () => find.byKey(const ValueKey('sidebar-tab-行程')),
  ),
];

Finder _inRightPane(Finder matching) => find.descendant(
  of: find.byKey(const ValueKey('app-right-pane')),
  matching: matching,
);

void _collabMembers(HigFakes f) {
  when(() => f.fixture.collab.fetchMembers(any())).thenAnswer(
    (_) async => const [
      TripMember(
        id: 1,
        email: 'ray@example.com',
        displayName: 'Ray',
        role: 'owner',
      ),
      TripMember(
        id: 2,
        email: 'mei@example.com',
        displayName: '小美',
        role: 'member',
      ),
      TripMember(id: 3, email: 'mina@example.com', role: 'viewer'),
    ],
  );
  when(() => f.fixture.collab.fetchInvites(any())).thenAnswer(
    (_) async => const [
      TripInvite(id: 'i-1', invitedEmail: 'kai@example.com', daysRemaining: 5),
    ],
  );
}

Future<void> _selectFirstFavorite(WidgetTester tester, HigFakes f) async {
  f.favoritesStream.add(releaseSmokeFavorites);
  await higSettle(tester);
  await _tapKey(tester, 'favorites-sort-action');
  await _tapKey(tester, 'favorites-select-action');
  await _tapKeyPrefix(tester, 'favorite-card-');
}

Future<void> _showSidebar(WidgetTester tester, HigFakes f) async {
  if (find.byKey(const ValueKey('app-sidebar')).evaluate().isNotEmpty) return;
  await _tapKey(tester, 'app-sidebar-open');
}

/// 以 [mode] 把 [scene] 跑到定位並呼叫 [capture]。
Future<void> runHigScene(
  WidgetTester tester,
  HigScene scene,
  ThemeMode mode,
  HigCapture capture, {
  double? textScale,
  bool highContrast = false,
  bool reduceTransparency = false,
}) async {
  await _resetErrorBanner(tester);
  final f = HigFakes.create(mode: mode, loggedIn: scene.loggedIn);
  addTearDown(f.fixture.dispose);
  await scene.stub?.call(f);
  await tester.pumpWidget(
    f.buildApp(
      textScale: textScale ?? scene.textScale,
      highContrast: highContrast,
      reduceTransparency: reduceTransparency,
    ),
  );
  await higSettle(tester, settle: scene.settle);
  final loc = scene.location;
  if (loc != null) {
    final ctx = tester.element(find.byType(TriplineApp));
    final router = ProviderScope.containerOf(ctx).read(appRouterProvider);
    if (scene.over) {
      unawaited(router.push(loc));
    } else {
      router.go(loc);
    }
    await higSettle(tester, settle: scene.settle);
  }
  if (scene.act != null) {
    await scene.act!(tester, f);
    await higSettle(tester, settle: scene.settle);
  }
  final proof = scene.proof;
  if (proof != null) {
    expect(proof(), findsWidgets, reason: '場景 ${scene.name} 沒有渲染出預期畫面');
  }
  await capture(scene.name);
}

Future<void> _searchTrips(WidgetTester tester, String query) async {
  await _tapKey(tester, 'trips-search-field');
  await tester.enterText(
    find.byKey(const ValueKey('trips-search-field')),
    query,
  );
  await higSettle(tester);
}

void _stubAddress(HigFakes f, List<PlacePrediction> predictions) => when(
  () => f.poi.autocompletePlaces(
    q: any(named: 'q'),
    sessionToken: any(named: 'sessionToken'),
    regionCode: any(named: 'regionCode'),
  ),
).thenAnswer((_) async => predictions);

void _addressFound(HigFakes f) {
  _stubAddress(f, const [
    PlacePrediction(
      placeId: 'shuri',
      primaryText: '首里城公園',
      secondaryText: '那霸市首里金城町 1-2',
    ),
    PlacePrediction(
      placeId: 'station',
      primaryText: '首里站',
      secondaryText: '那霸市首里汀良町 3 丁目',
    ),
  ]);
  when(
    () => f.poi.resolvePlace(any(), sessionToken: any(named: 'sessionToken')),
  ).thenAnswer(
    (_) async =>
        const PlaceDetails(placeId: 'shuri', lat: 26.217, lng: 127.719),
  );
}

void _addFailsAfterFirst(HigFakes f) {
  var added = 0;
  when(() => f.poi.resolvePlace(any())).thenAnswer((_) async => throw _failure);
  when(
    () => f.trips.addEntryToDay(
      tripId: any(named: 'tripId'),
      dayNum: any(named: 'dayNum'),
      title: any(named: 'title'),
      note: any(named: 'note'),
      poiType: any(named: 'poiType'),
      lat: any(named: 'lat'),
      lng: any(named: 'lng'),
      source: any(named: 'source'),
    ),
  ).thenAnswer((_) async {
    if (added++ > 0) throw _failure;
  });
}

Future<void> _pickSearchedPlaces(WidgetTester tester, HigFakes f) async {
  await tester.enterText(
    find.byKey(const ValueKey('entry-add-search-field')),
    '東京',
  );
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await higSettle(tester);
  await _tapKey(tester, 'entry-add-poi-p1');
  await _tapKey(tester, 'entry-add-poi-p2');
}

Future<void> _openAddSearch(WidgetTester tester) async {
  await tester.drag(
    find.byKey(const ValueKey('custom-stop-note')),
    const Offset(0, 900),
  );
  await higSettle(tester);
  await _tapText(tester, '搜尋');
}

Future<void> _lookUpAddress(WidgetTester tester, String address) async {
  await tester.enterText(find.byKey(const ValueKey('custom-stop-name')), '集合點');
  final field = find.byKey(const ValueKey('custom-stop-address'));
  await tester.ensureVisible(field);
  await tester.enterText(field, address);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await higSettle(tester);
}

Future<void> _pickAddress(WidgetTester tester, HigFakes f) async {
  await _lookUpAddress(tester, '首里');
  await _tapKey(tester, 'custom-stop-place-shuri');
  await Scrollable.ensureVisible(
    tester.element(find.byKey(const ValueKey('custom-stop-name'))),
  );
  await higSettle(tester);
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  if (finder.hitTestable().evaluate().isNotEmpty) return;
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  expect(finder, findsWidgets, reason: 'key $key');
  await _reveal(tester, finder.first);
  await tester.tap(finder.first);
  await higSettle(tester);
}

/// 與 [_tapKeyPrefix] 相同，但點完不 settle（給要在計時器消失前拍到畫面的場景）。
Future<void> _tapKeyPrefixNoSettle(WidgetTester tester, String prefix) async {
  final finder = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
  );
  expect(finder, findsWidgets, reason: 'key prefix $prefix');
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 點第一個 key 字串以 [prefix] 開頭的 widget（key 帶動態 id 時用）。
Future<void> _tapKeyPrefix(WidgetTester tester, String prefix) async {
  final finder = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
  );
  expect(finder, findsWidgets, reason: 'key prefix $prefix');
  await _reveal(tester, finder.first);
  await tester.tap(finder.first);
  await higSettle(tester);
}

/// 左滑刪除：拖開第一個 key 以 [prefix] 開頭的列，點出現的刪除鈕（要在確認框跳出前拍）。
Future<void> _swipeDeleteFirst(WidgetTester tester, String prefix) async {
  final finder = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
  );
  expect(finder, findsWidgets, reason: 'key prefix $prefix');
  final dismissKey = finder.first.evaluate().first.widget.key! as ValueKey;
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.drag(finder.first, const Offset(-500, 0));
  await higSettle(tester);
  await tester.tap(
    find.byKey(ValueKey<Object>(('swipe-delete-action', dismissKey))),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// 新增行程選好一個目的地並回到第一頁。
/// 編輯行程的資料：三天，11/3 沒有這一天，只有第一天有距離。
void _editableTrip(HigFakes f) {
  when(() => f.trips.fetchTrip('okinawa')).thenAnswer(
    (_) async => const Trip(
      id: 'okinawa',
      name: 'okinawa',
      title: '沖繩家族之旅',
      description: '四天三夜',
      lang: 'zh-TW',
      countries: 'JP',
      startDate: '2026-11-01',
      endDate: '2026-11-04',
      destinations: [TripDestination(name: '沖繩', country: 'JP')],
    ),
  );
  TimelineEntry stop(int id, String title, [int? distanceM]) => TimelineEntry(
    id: id,
    sortOrder: id,
    version: 0,
    title: title,
    travel: distanceM == null
        ? null
        : Travel(type: 'driving', distanceM: distanceM),
  );
  when(() => f.trips.fetchDays('okinawa')).thenAnswer(
    (_) async => [
      TripDay(
        id: 1,
        dayNum: 1,
        date: '2026-11-01',
        label: '那霸市區',
        version: 0,
        timeline: [
          stop(1, '那霸機場', 12400),
          stop(2, '首里城', 4700),
          stop(3, '國際通'),
        ],
      ),
      TripDay(
        id: 2,
        dayNum: 2,
        date: '2026-11-02',
        label: '美國村',
        version: 0,
        timeline: [stop(4, '美國村')],
      ),
      const TripDay(id: 3, dayNum: 3, date: '2026-11-04', version: 0),
    ],
  );
}

Future<void> _showEditRow(WidgetTester tester, String key) async {
  final row = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find
        .descendant(
          of: find.byType(EditTripScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(row);
  await higSettle(tester);
}

Future<void> _pickNewStart(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'edit-shift-days');
  final picker = find.byType(CalendarDatePicker);
  await tester.ensureVisible(picker);
  await tester.pump();
  await tester.tap(
    find.descendant(of: picker, matching: find.text('8')).hitTestable(),
  );
  await higSettle(tester);
}

Future<void> _addOkinawa(WidgetTester tester) async {
  await _tapKey(tester, 'create-destinations');
  await _tapKey(tester, 'dest-hot-沖繩');
  await tester.tap(find.byIcon(CupertinoIcons.back).last);
  await higSettle(tester);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  expect(finder, findsWidgets, reason: 'text $text');
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first);
  await higSettle(tester);
}

/// 以 [Navigator] 目前最上層頁面為準，捲到頂 / 底。
Future<void> _scrollDown(WidgetTester tester, [double dy = -600]) async {
  final scrollables = find.byType(Scrollable);
  if (scrollables.evaluate().isEmpty) return;
  await tester.drag(scrollables.first, Offset(0, dy));
  await higSettle(tester);
}

/// 把 [count] 筆「同欄位三方不同」的衝突紀錄寫進場景的 cacheStore。
Future<void> _seedConflicts(WidgetTester tester, int count) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(TriplineApp)),
  );
  const titles = ['首里城', '國際通散步', '美麗海水族館', '古宇利大橋', '瀨長島露台'];
  for (var i = 0; i < count; i++) {
    await container
        .read(cacheStoreProvider)
        .appendConflict(
          ConflictRecord(
            id: 'c$i',
            type: 'update-entry',
            path: '/trips/okinawa/entries/${i + 1}',
            body: const {},
            args: {'title': titles[i % titles.length]},
            cacheKey: 'trips/okinawa',
            ours: {
              'title': titles[i % titles.length],
              'startTime': '${10 + i}:00',
              'description': '你離線時改的說明',
            },
            theirs: {
              'title': '${titles[i % titles.length]}（協作者改名）',
              'startTime': '${(8 + i).toString().padLeft(2, '0')}:30',
              'description': '協作者改的說明',
            },
            newVersion: 3,
            conflictFields: const ['title', 'startTime', 'description'],
            createdAt: '2026-10-10T00:00:00Z',
          ),
        );
  }
  await higSettle(tester);
}

/// 預設 fixture 每天只有一個有座標的停留點，這裡給第 1 天補第二個，湊出相鄰兩點
/// （路線抓取、停留點之間的交通方式鈕都需要它）。
void _day1WithTwoEntries(HigFakes f) {
  final day1 = releaseSmokeDays.first;
  final days = [
    TripDay(
      id: day1.id,
      dayNum: day1.dayNum,
      title: day1.title,
      version: day1.version,
      timeline: [
        ...day1.timeline,
        TimelineEntry(
          id: 12,
          sortOrder: 1,
          version: 0,
          startTime: '12:00',
          endTime: '13:00',
          title: '國際通',
          master: const EntryPoiInfo(
            poiId: 1003,
            name: '國際通',
            lat: 26.2142,
            lng: 127.6879,
            type: 'sight',
          ),
        ),
      ],
    ),
    ...releaseSmokeDays.skip(1),
  ];
  when(
    () => f.trips.watchDays('okinawa'),
  ).thenAnswer((_) => Stream.value(days));
}

/// 第一站各種資料都有：評分、備註、訂位與備選；第二站沒有時間與評分。
/// [swapped]：正選已從首里城換成玉陵。
void _stopWithDetails(HigFakes f, {bool swapped = false}) {
  const shuri = EntryPoiInfo(
    poiId: 1001,
    name: '首里城',
    lat: 26.217,
    lng: 127.7195,
    type: 'attraction',
    rating: 4.5,
    hours: '08:30–18:00',
    note: '先看正殿，再走石板路',
    reservation: '線上購票，現場換票',
  );
  const tamaudun = EntryPoiInfo(
    poiId: 1002,
    name: '玉陵',
    type: 'attraction',
    rating: 4.1,
  );
  final day = TripDay(
    id: 1,
    dayNum: 1,
    title: '那霸市區',
    version: 0,
    timeline: [
      TimelineEntry(
        id: 11,
        sortOrder: 0,
        version: 0,
        startTime: '11:30',
        endTime: '13:00',
        title: swapped ? '玉陵' : '首里城',
        travel: const Travel(type: 'car', min: 20, distanceM: 6100),
        master: swapped ? tamaudun : shuri,
        alternates: [swapped ? shuri : tamaudun],
      ),
      const TimelineEntry(
        id: 12,
        sortOrder: 1,
        version: 0,
        title: '波上宮',
        master: EntryPoiInfo(
          poiId: 1003,
          name: '波上宮',
          lat: 26.2205,
          lng: 127.6712,
          type: 'attraction',
        ),
      ),
    ],
  );
  when(
    () => f.trips.watchDays('okinawa'),
  ).thenAnswer((_) => Stream.value([day, ...releaseSmokeDays.skip(1)]));
}

void _daysToMove(HigFakes f) {
  TimelineEntry stop(int id, String title, String start, String end) =>
      TimelineEntry(
        id: id,
        sortOrder: id % 10,
        version: 1,
        title: title,
        startTime: start,
        endTime: end,
        travel: const Travel(type: 'car', min: 15, distanceM: 8400),
      );
  when(() => f.trips.watchDays('okinawa')).thenAnswer(
    (_) => Stream.value([
      TripDay(
        id: 1,
        dayNum: 1,
        date: '2026-07-01',
        version: 0,
        timeline: [
          stop(11, '首里城', '11:30', '13:00'),
          stop(12, '國際通', '14:00', '16:00'),
          stop(13, '第一牧志公設市場', '17:00', '18:30'),
        ],
      ),
      TripDay(
        id: 2,
        dayNum: 2,
        date: '2026-07-02',
        version: 0,
        timeline: [
          stop(21, '美麗海水族館', '10:00', '12:30'),
          stop(22, '古宇利島', '14:00', '16:00'),
        ],
      ),
      TripDay(
        id: 3,
        dayNum: 3,
        date: '2026-07-03',
        version: 0,
        timeline: [stop(31, '瀨長島', '10:00', '12:00')],
      ),
      const TripDay(
        id: 4,
        dayNum: 4,
        date: '2026-07-04',
        version: 0,
        timeline: [],
      ),
    ]),
  );
}

void _asViewer(HigFakes f) => when(f.trips.watchMyTrips).thenAnswer(
  (_) => Stream.value([
    for (final trip in releaseSmokeTrips)
      TripSummary(
        tripId: trip.tripId,
        name: trip.name,
        title: trip.title,
        role: 'viewer',
      ),
  ]),
);

const _tripMenuOutput = ['列印', '下載 PDF', '匯出 JSON'];

/// 行程詳情「⋯」的完整內容；行程卡多最後一組刪除。
const _ownerTripMenu = [
  '分享',
  '共編',
  '健檢',
  '｜',
  '編輯行程',
  '調整順序',
  '行程筆記',
  '｜',
  ..._tripMenuOutput,
  '異動紀錄',
  '｜',
  '歸檔',
];

Future<void> _openTripMenu(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'trip-actions-menu');
  expect(openMenuEntries(tester), _ownerTripMenu);
}

Future<void> _openTripCardMenu(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'trip-card-more-okinawa');
  expect(openMenuEntries(tester), [..._ownerTripMenu, '｜', '刪除行程']);
}

Future<void> _openStopMenu(WidgetTester tester, HigFakes f) async {
  await _scrollTimelineTo(tester, 'entry-card-11');
  await _tapKey(tester, 'entry-more-11');
  expect(openMenuEntries(tester), [
    '在地圖開啟',
    '｜',
    '編輯停留點',
    '編輯備註',
    '換景點',
    '｜',
    '調整順序',
    '×上移一格',
    '下移一格',
    '移到其他天',
    '複製到其他天',
    '｜',
    '刪除停留點',
  ]);
}

Future<void> _expandStop(WidgetTester tester, HigFakes f) async {
  await _tapText(tester, '首里城');
  await _scrollTimelineTo(tester, 'entry-card-11');
}

Future<void> _scrollTimelineTo(WidgetTester tester, String key) async {
  final target = tester.element(find.byKey(ValueKey(key)));
  await Scrollable.ensureVisible(target, alignment: 0.3);
  final position = Scrollable.of(target).position;
  position.jumpTo(position.pixels.roundToDouble());
  await higSettle(tester);
}

/// 停留點詳情改走可手動送值的 StreamController（見 [HigFakes.entryDetail]）。
void _entryDetailLive(HigFakes f) {
  final c = StreamController<TimelineEntry>.broadcast();
  addTearDown(c.close);
  f.entryDetail = c;
  when(
    () => f.fixture.trips.watchEntry(
      tripId: any(named: 'tripId'),
      entryId: any(named: 'entryId'),
    ),
  ).thenAnswer((_) => c.stream);
}

const _higEntryBase = TimelineEntry(
  id: 11,
  sortOrder: 0,
  version: 1,
  startTime: '10:00',
  endTime: '11:00',
  title: '那霸機場',
);

/// 開停留點編輯 sheet → 改備註 → 協作者同時改了備註與起始時間（版本較新）。
/// 備註兩邊都動 = 真衝突，起始時間只有對方動 = 直接採用（畫面上會變 9:30，當作「新版本確實進來了」的證據）。
Future<void> _entryEditWithRemoteConflict(
  WidgetTester tester,
  HigFakes f,
) async {
  await _tapKeyPrefix(tester, 'entry-more-');
  await _tapKeyPrefix(tester, 'entry-edit-');
  f.entryDetail!.add(_higEntryBase);
  await higSettle(tester);
  await tester.enterText(find.byKey(const ValueKey('entry-edit-desc')), '我的草稿');
  await tester.pump();
  f.entryDetail!.add(
    const TimelineEntry(
      id: 11,
      sortOrder: 0,
      version: 2,
      startTime: '09:30',
      endTime: '11:00',
      title: '那霸機場',
      description: '協作者的備註',
    ),
  );
  await higSettle(tester);
}

/// 筆記與交通沒有「即時推送」：都是第一次儲存吃 409，重新載入對方版本，第二次儲存才跳確認。
/// 所以兩者的造法是「讓寫入回 409、讓重新載入回較新版本」，再連按兩次儲存。
void _noteConflictStub(HigFakes f) {
  when(
    () => f.trips.updateNote(
      NoteSection.flights,
      seen: any(named: 'seen'),
      tripId: any(named: 'tripId'),
      rowId: any(named: 'rowId'),
      fields: any(named: 'fields'),
      expectedVersion: any(named: 'expectedVersion'),
    ),
  ).thenAnswer(
    (_) async => throw const ApiError(
      status: 409,
      code: 'STALE_ENTRY',
      message: '版本已更新',
    ),
  );
  when(() => f.trips.fetchFreshNotes(any())).thenAnswer(
    (_) async => const TripNotes(
      flights: [TripFlight(id: 1, sortOrder: 0, version: 9, airline: '協作者航空')],
    ),
  );
}

void _travelConflictStub(HigFakes f) {
  _day1WithTwoEntries(f);
  f.segmentsNow = const [
    TripSegment(
      id: 50,
      fromEntryId: 11,
      toEntryId: 12,
      mode: 'driving',
      min: 10,
      source: 'manual',
      version: 1,
    ),
  ];
  when(
    () => f.trips.watchSegments(tripId: 'okinawa'),
  ).thenAnswer((_) => Stream.value(f.segmentsNow));
  when(
    () => f.trips.updateSegment(
      tripId: any(named: 'tripId'),
      segmentId: any(named: 'segmentId'),
      mode: any(named: 'mode'),
      submode: any(named: 'submode'),
      clearSubmode: any(named: 'clearSubmode'),
      min: any(named: 'min'),
      noTravel: any(named: 'noTravel'),
      expectedVersion: any(named: 'expectedVersion'),
    ),
  ).thenAnswer(
    (_) async =>
        throw const ApiError(status: 409, code: 'STALE_ENTRY', message: '版本衝突'),
  );
}

/// 兩站之間駕車 11 分、5.3 公里，由系統算好。
void _travelDriving(HigFakes f) {
  _day1WithTwoEntries(f);
  when(() => f.trips.watchSegments(tripId: 'okinawa')).thenAnswer(
    (_) => Stream.value(const [
      TripSegment(
        id: 50,
        fromEntryId: 11,
        toEntryId: 12,
        mode: 'driving',
        min: 11,
        distanceM: 5300,
        source: 'google',
        version: 1,
      ),
    ]),
  );
}

Future<void> _travelOtherDraft(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'travel-edit-50');
  await _scrollFormTo(
    tester,
    find.byKey(const ValueKey('travel-mode-transit')),
  );
  await _tapKey(tester, 'travel-mode-transit');
  final name = find.byKey(const ValueKey('travel-other-name'));
  await _scrollFormTo(tester, name);
  await tester.enterText(name, '渡輪');
  final minutes = find.byKey(const ValueKey('travel-min'));
  await _scrollFormTo(tester, minutes);
  await tester.enterText(minutes, '1500');
  await higSettle(tester);
}

/// 表單是延遲建立的清單，下面的欄位要捲到才會出現。
Future<void> _scrollFormTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    160,
    scrollable: find
        .descendant(
          of: find.byType(AppFormPage),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await higSettle(tester);
}

void _entryDetailOk(HigFakes f) =>
    when(
      () => f.fixture.trips.watchEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      // 編輯表單只採用比種子（version 0）新的詳情，所以版本要大於 0。
      (_) => Stream.value(
        const TimelineEntry(
          id: 11,
          sortOrder: 0,
          version: 1,
          startTime: '10:00',
          endTime: '11:00',
          title: '那霸機場',
        ),
      ),
    );

/// 停留點的管理地點頁：有正選與備選（編輯資訊、左滑移除備選才有東西可點）。
void _entryWithPois(HigFakes f) =>
    when(
      () => f.fixture.trips.watchEntry(
        tripId: any(named: 'tripId'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      (_) => Stream.value(
        const TimelineEntry(
          id: 11,
          sortOrder: 0,
          version: 1,
          startTime: '10:00',
          endTime: '11:00',
          title: '那霸機場',
          description: '先領行李，再到一樓搭車',
          master: EntryPoiInfo(
            poiId: 1001,
            name: '那霸機場',
            type: 'transport',
            rating: 4.2,
            lat: 26.2064,
            lng: 127.6465,
          ),
          alternates: [
            EntryPoiInfo(
              poiId: 1002,
              name: '首里城',
              type: 'attraction',
              rating: 4.5,
            ),
            EntryPoiInfo(
              poiId: 1003,
              name: '暖暮拉麵 牧志店',
              type: 'restaurant',
              rating: 4.3,
              reservation: '已訂 11:30，4 位',
              reservationUrl: 'https://book.example/abc',
              note: '排隊約 30 分鐘',
            ),
          ],
        ),
      ),
    );

Future<void> _openEntryEditor(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'entry-more-11');
  await _tapKey(tester, 'entry-edit-11');
}

Future<void> _openSwap(WidgetTester tester, HigFakes f) async {
  await _tapKey(tester, 'entry-more-11');
  await _tapKey(tester, 'entry-change-poi-11');
}

Future<void> _swapSearched(WidgetTester tester, HigFakes f) async {
  await _openSwap(tester, f);
  await tester.enterText(
    find.byKey(const ValueKey('entry-add-search-field')),
    '東京',
  );
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await higSettle(tester);
  await _tapKey(tester, 'entry-add-poi-p1');
}

Future<void> _swapCustom(WidgetTester tester, HigFakes f) async {
  await _openSwap(tester, f);
  await _tapText(tester, '自訂');
  await _pickAddress(tester, f);
}

void _healthReport(HigFakes f) {
  when(() => f.fixture.trips.fetchPoiHealth(any())).thenAnswer(
    (_) async => const TripPoiHealthReport(
      version: 1,
      closed: 1,
      missing: 0,
      items: [
        TripPoiHealthItem(
          poiId: 9001,
          poiName: '舊海軍壕',
          status: TripPoiHealthStatus.closed,
          reason: 'CLOSED_PERMANENTLY',
        ),
      ],
    ),
  );
  when(() => f.fixture.trips.fetchHealthReport(any())).thenAnswer(
    (_) async => const TripHealthReport(
      tripId: 'okinawa',
      userId: 'u-1',
      status: TripHealthStatus.completed,
      createdAt: '2026-10-10T00:00:00Z',
      sourceBotName: 'MuseBot',
      findings: [
        TripHealthFinding(
          severity: TripHealthSeverity.high,
          dimension: TripHealthDimension.timing,
          title: '飛機還沒到就要取車',
          description: '航班 11:00 抵達，租車卻約在 10:30。',
          suggestion: '取車改到 11:45，下一站往後移一小時。',
          actionTarget: TripHealthActionTarget(day: 1, entryId: 11),
        ),
        TripHealthFinding(
          severity: TripHealthSeverity.medium,
          dimension: TripHealthDimension.meals,
          title: 'Day 1 沒有安排午餐',
          description: '首里城 13:00 結束，13:30 就到下一站。',
          actionTarget: TripHealthActionTarget(day: 1),
        ),
        TripHealthFinding(
          severity: TripHealthSeverity.low,
          dimension: TripHealthDimension.distance,
          title: '第二天要開 31 km',
          description: '這是整趟最長的一段。',
        ),
      ],
    ),
  );
}

void _poiHealthOk(HigFakes f) =>
    when(() => f.fixture.trips.fetchPoiHealth(any())).thenAnswer(
      (_) async => const TripPoiHealthReport(version: 1, closed: 0, missing: 0),
    );

Future<void> _submitResetPassword(WidgetTester tester, HigFakes f) async {
  await tester.enterText(
    find.byKey(const ValueKey('reset-password-field')),
    'Passw0rd!x1',
  );
  await tester.enterText(
    find.byKey(const ValueKey('reset-password-confirm-field')),
    'Passw0rd!x1',
  );
  await tester.pump();
  await _tapKey(tester, 'reset-password-submit-button');
}

final _failure = ApiError(status: 500, code: 'SERVER_ERROR', message: 'boom');

void _stubExplore(
  HigFakes f,
  Future<List<PoiSearchResult>> Function() reply, {
  String? q,
}) => when(
  () => f.poi.searchPoiPage(
    q: q ?? any(named: 'q'),
    limit: any(named: 'limit'),
    region: any(named: 'region'),
    pageToken: any(named: 'pageToken'),
    cancelToken: any(named: 'cancelToken'),
  ),
).thenAnswer((_) async => (results: await reply(), nextPageToken: null));

/// 還有下一頁，但下一頁載入失敗。
void _stubExplorePages(HigFakes f, {required int firstPage}) =>
    when(
      () => f.poi.searchPoiPage(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        pageToken: any(named: 'pageToken'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((invocation) async {
      if (invocation.namedArguments[#pageToken] != null) throw _failure;
      return (
        results: [
          for (final (index, name) in const [
            '淺草寺',
            '上野恩賜公園',
            '東京鐵塔',
            '明治神宮',
            '國立新美術館',
            '築地場外市場',
            '六本木之丘展望台',
            '井之頭公園',
            '根津神社',
            '東京車站',
          ].take(firstPage).indexed)
            PoiSearchResult(
              placeId: 'p$index',
              name: name,
              category: 'tourist_attraction',
              rating: 4.3,
            ),
        ],
        nextPageToken: 't2',
      );
    });

Future<void> _scrollExploreToEnd(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const ValueKey('explore-results-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
  position.jumpTo(position.maxScrollExtent);
  await higSettle(tester);
}

Future<void> _searchExplore(WidgetTester tester, String text) async {
  await tester.enterText(
    find.byKey(const ValueKey('explore-search-field')),
    text,
  );
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await higSettle(tester);
}

/// 全部情境（依使用者清單排列）。
List<HigScene> higScenes() => [
  // ── auth ──
  const HigScene(
    'auth-welcome',
    '#423 #428',
    location: '/welcome',
    loggedIn: false,
  ),
  const HigScene(
    'auth-login',
    '#420 #424',
    location: '/welcome',
    loggedIn: false,
  ),
  HigScene(
    'auth-login-error',
    '#420 #424',
    location: '/welcome',
    loggedIn: false,
    stub: (f) => f.fixture.session.loginError = OAuthLoginException(
      'boom',
      userMessage: 'Tripline 登入失敗，請稍後再試',
    ),
    act: (tester, f) async => _tapKey(tester, 'welcome-login-hero'),
  ),
  const HigScene(
    'auth-signup',
    '#424 #428',
    location: '/signup',
    loggedIn: false,
  ),
  const HigScene(
    'auth-forgot-password',
    '#420 #424',
    location: '/login/forgot',
    loggedIn: false,
  ),

  HigScene(
    'auth-check-email',
    '#534',
    location: '/signup/check-email?email=demo@example.com',
    loggedIn: false,
    proof: () => find.byKey(const ValueKey('verify-pending-page')),
  ),
  HigScene(
    'auth-reset-password',
    '#534',
    location: '/auth/password/reset?token=demo-token',
    loggedIn: false,
    proof: () => find.byKey(const ValueKey('reset-password-field')),
  ),
  HigScene(
    'auth-reset-password-success',
    '#534',
    location: '/auth/password/reset?token=demo-token',
    loggedIn: false,
    stub: (f) => when(
      () => f.auth.resetPassword(
        token: any(named: 'token'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => null),
    act: _submitResetPassword,
    proof: () => find.byKey(const ValueKey('reset-password-success')),
  ),
  HigScene(
    'auth-reset-password-expired',
    '#534',
    location: '/auth/password/reset?token=demo-token',
    loggedIn: false,
    stub: (f) =>
        when(
          () => f.auth.resetPassword(
            token: any(named: 'token'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          ApiError(
            status: 400,
            code: 'RESET_TOKEN_INVALID',
            message: 'invalid',
          ),
        ),
    act: _submitResetPassword,
    // 要證明的是「連結過期」那一種錯誤，不是任何一種錯誤（code 對不上時畫面會顯示通用的「暫時無法處理」）。
    proof: () => find.descendant(
      of: find.byKey(const ValueKey('reset-password-error')),
      matching: find.textContaining('重設連結無效或已過期'),
    ),
  ),
  HigScene(
    'auth-verify-email',
    '#534',
    location: '/auth/verify-email?token=demo-token',
    loggedIn: false,
    proof: () => find.byKey(const ValueKey('verify-email-confirm-button')),
  ),
  HigScene(
    'auth-verify-email-success',
    '#534',
    location: '/auth/verify-email?token=demo-token',
    loggedIn: false,
    stub: (f) =>
        when(() => f.auth.verifyEmail(any())).thenAnswer((_) async => true),
    act: (tester, f) async => _tapKey(tester, 'verify-email-confirm-button'),
    proof: () => find.byKey(const ValueKey('verify-email-success')),
  ),
  HigScene(
    'auth-verify-email-incomplete',
    '#534',
    location: '/auth/verify-email',
    loggedIn: false,
    proof: () => find.byKey(const ValueKey('verify-email-error')),
  ),
  HigScene(
    'oauth-consent-invalid',
    '#534',
    location: '/oauth/consent',
    loggedIn: false,
    proof: () => find.text('請返回原本的瀏覽器，從該處重新完成授權。'),
  ),
  HigScene(
    'account-logout-confirm',
    '#534',
    location: '/trips?account=sessions',
    act: (tester, f) async => _tapKey(tester, 'account-sessions-logout'),
    proof: () => find.text('登出帳號'),
  ),

  // ── Bot（我的 Bot）──
  HigScene(
    'bot-logged-out',
    '#664',
    location: '/bot',
    loggedIn: false,
    proof: () => find.byKey(const ValueKey('bot-login')),
  ),
  HigScene(
    'bot-my-bots',
    '#664',
    location: '/bot',
    proof: () => find.byKey(const ValueKey('bot-connect-new')),
  ),
  HigScene(
    'bot-my-bots-empty',
    '#664',
    location: '/bot',
    stub: (f) {
      when(
        () => f.account.fetchAccessTokens(),
      ).thenAnswer((_) async => const []);
      when(
        () => f.account.fetchConnectedApps(),
      ).thenAnswer((_) async => const []);
    },
    proof: () => find.byKey(const ValueKey('my-bots-empty')),
  ),
  HigScene(
    'bot-my-bots-expiring',
    '#664',
    location: '/bot',
    stub: _stubExpiringToken,
    proof: () => find.text('即將到期'),
  ),
  HigScene(
    'bot-detail-token',
    '#664',
    location: '/bot',
    act: (tester, f) async => _tapKeyPrefix(tester, 'my-bot-row-access-token:'),
    proof: () => find.byKey(const ValueKey('my-bot-recreate')),
  ),
  HigScene(
    'bot-detail-oauth',
    '#664',
    location: '/bot',
    act: (tester, f) async => _tapKeyPrefix(tester, 'my-bot-row-oauth:'),
    proof: () => find.text('帳號登入'),
  ),
  HigScene(
    'bot-detail-expiring',
    '#664',
    location: '/bot',
    stub: _stubExpiringToken,
    act: (tester, f) async => _tapKeyPrefix(tester, 'my-bot-row-access-token:'),
    proof: () => find.textContaining('快到期了'),
  ),
  HigScene(
    'bot-revoke-confirm',
    '#664',
    location: '/bot',
    act: (tester, f) async {
      await _tapKeyPrefix(tester, 'my-bot-row-access-token:');
      await _tapKey(tester, 'my-bot-revoke');
    },
    proof: () => find.byType(TpAlertDialog),
  ),

  // ── 行程列表／建立／編輯 ──
  const HigScene('trips-list', '#426 #427', location: '/trips'),
  HigScene(
    'trips-list-searching',
    'flutter#755',
    location: '/trips',
    act: (tester, f) async => _searchTrips(tester, '東京'),
    proof: () => find.byTooltip('結束搜尋'),
  ),
  HigScene(
    'trips-list-load-failed',
    '#418',
    location: '/trips',
    stub: (f) =>
        when(f.trips.watchMyTrips).thenAnswer((_) => Stream.error(_failure)),
  ),
  HigScene(
    'trips-list-empty',
    '#418 #427',
    location: '/trips',
    stub: (f) => when(
      f.trips.watchMyTrips,
    ).thenAnswer((_) => Stream.value(const <TripSummary>[])),
  ),
  const HigScene(
    'trip-create',
    '#424 #426 flutter#753',
    location: '/new-trip',
    over: true,
  ),
  HigScene(
    'trip-create-destinations',
    'flutter#753',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _tapKey(tester, 'create-destinations');
      await _tapKey(tester, 'dest-hot-沖繩');
    },
    proof: () => find.byKey(const ValueKey('dest-0-沖繩')),
  ),
  HigScene(
    'trip-create-currencies',
    'flutter#753',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _addOkinawa(tester);
      await _tapKey(tester, 'create-currencies');
    },
    proof: () => find.byKey(const ValueKey('trip-currency-section')),
  ),
  HigScene(
    'trip-create-flexible',
    'flutter#754',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _addOkinawa(tester);
      await _tapText(tester, '大概時間');
    },
    proof: () => find.text('建立後再邀請'),
  ),
  HigScene(
    'trip-create-discard-menu',
    'flutter#753',
    location: '/new-trip',
    over: true,
    act: (tester, f) async {
      await _addOkinawa(tester);
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('捨棄變更'),
  ),
  HigScene(
    'trip-create-submitting',
    'flutter#753',
    location: '/new-trip',
    over: true,
    settle: false,
    stub: (f) => when(
      () => f.trips.createTrip(
        name: any(named: 'name'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) => Completer<Never>().future),
    act: (tester, f) async {
      await _addOkinawa(tester);
      await _tapText(tester, '大概時間');
      await tester.tap(find.byKey(const ValueKey('create-submit')));
      await tester.pump();
    },
    proof: () => find.bySemanticsLabel('建立中'),
  ),
  HigScene(
    'trip-edit',
    '#417 #424 #546',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    proof: () => find.byKey(const ValueKey('edit-done')),
  ),
  HigScene(
    'trip-edit-delete-day-confirm',
    '#560',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: (tester, f) async {
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('edit-day-menu-1')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tapKey(tester, 'edit-day-menu-1');
      await _tapKey(tester, 'edit-delete-day-1');
    },
    proof: () => find.text('刪除 Day 1？'),
  ),
  HigScene(
    'trip-edit-days',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: (tester, f) => _showEditRow(tester, 'edit-add-day-end'),
    proof: () => find.text('11/1（日）· 3 個停留點 · 17\u00a0km'),
  ),
  HigScene(
    'trip-edit-shift-preview',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: _pickNewStart,
    proof: () => find.text('11/1（日）→ 11/8（日）'),
  ),
  HigScene(
    'trip-edit-publish-confirm',
    'flutter#754',
    location: '/edit-trip/okinawa',
    over: true,
    stub: _editableTrip,
    act: (tester, f) async {
      await _showEditRow(tester, 'edit-published');
      await _tapKey(tester, 'edit-published');
    },
    proof: () => find.text('公開後，任何知道網址的人都能看到完整行程，包含訂位資訊、備註與緊急聯絡人。'),
  ),
  HigScene(
    'trip-edit-save-failed',
    '#549',
    location: '/edit-trip/okinawa',
    over: true,
    stub: (f) {
      _editableTrip(f);
      when(
        () => f.trips.updateTrip(
          any(),
          title: any(named: 'title'),
          description: any(named: 'description'),
          lang: any(named: 'lang'),
          published: any(named: 'published'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer((_) async => throw _failure);
    },
    // 改標題後離開欄位 → 送出失敗：輸入保留，錯誤與「重試」就在標題欄位下方。
    act: (tester, f) async {
      await tester.enterText(
        find.byKey(const ValueKey('edit-title')),
        '沖繩家族之旅（改）',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await higSettle(tester);
    },
    proof: () => find.byKey(const ValueKey('edit-retry-title')),
  ),
  HigScene(
    'trip-edit-finish-blocked-confirm',
    '#549',
    location: '/edit-trip/okinawa',
    over: true,
    stub: (f) {
      _editableTrip(f);
      when(
        () => f.trips.updateTrip(
          any(),
          title: any(named: 'title'),
          description: any(named: 'description'),
          lang: any(named: 'lang'),
          published: any(named: 'published'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer((_) async => throw _failure);
    },
    // 改標題後離開欄位 → 送出失敗，接著按「完成」被攔截。
    act: (tester, f) async {
      await tester.enterText(
        find.byKey(const ValueKey('edit-title')),
        '沖繩家族之旅（改）',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await higSettle(tester);
      // 再按「完成」：送出仍失敗，攔截框說出未送出的欄位，選「重試」或「放棄變更」。
      await _tapKey(tester, 'edit-done');
    },
    proof: () => find.text('有變更尚未送出'),
  ),
  HigScene(
    'trip-edit-load-failed',
    '#417',
    location: '/edit-trip/okinawa',
    over: true,
    stub: (f) => when(
      () => f.trips.fetchTrip('okinawa'),
    ).thenAnswer((_) async => throw _failure),
  ),

  // ── 行程詳情 ──
  const HigScene('trip-timeline', '#421 #423', location: '/trips/okinawa'),
  HigScene(
    'trip-stop-expanded',
    'flutter#760',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: _expandStop,
    proof: () => find.byKey(const ValueKey('entry-note-11')),
  ),
  HigScene(
    'trip-stop-time-edit',
    'flutter#760',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: (tester, f) async {
      await _tapKey(tester, 'entry-time-11');
      await _tapKey(tester, 'entry-time-end');
      await _scrollTimelineTo(tester, 'entry-card-11');
    },
    proof: () => find.byType(CupertinoDatePicker),
  ),
  HigScene(
    'trip-stop-note-failed',
    'flutter#760',
    location: '/trips/okinawa',
    stub: (f) {
      _stopWithDetails(f);
      when(
        () => f.trips.updateEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poiId: any(named: 'poiId'),
          note: any(named: 'note'),
        ),
      ).thenAnswer((_) async => throw _failure);
    },
    act: (tester, f) async {
      await _expandStop(tester, f);
      await _tapText(tester, '先看正殿，再走石板路');
      await tester.enterText(
        find.byKey(const ValueKey('entry-note-field-11')),
        '改走小路',
      );
      await tester.pump();
      await _tapKey(tester, 'inline-edit-done');
      await _scrollTimelineTo(tester, 'entry-card-11');
    },
    proof: () => find.text('放棄修改'),
  ),
  HigScene(
    'trip-stop-place-changed',
    'flutter#793',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: (tester, f) async {
      await _expandStop(tester, f);
      await _tapText(tester, '先看正殿，再走石板路');
      await tester.enterText(
        find.byKey(const ValueKey('entry-note-field-11')),
        '先看正殿，再走石板路到龍潭',
      );
      _stopWithDetails(f, swapped: true);
      ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('entry-card-11'))),
      ).invalidate(tripDaysProvider('okinawa'));
      await higSettle(tester);
      await _scrollTimelineTo(tester, 'entry-card-11');
    },
    proof: () => find.text('存到玉陵'),
  ),
  HigScene(
    'trip-stop-viewer',
    'flutter#760',
    location: '/trips/okinawa',
    stub: (f) {
      _stopWithDetails(f);
      _asViewer(f);
    },
    act: _expandStop,
    proof: () => find.byKey(const ValueKey('entry-reservation-11')),
  ),
  HigScene(
    'trips-list-menu',
    'flutter#765',
    location: '/trips',
    act: (tester, f) async {
      await _tapKey(tester, 'trips-sort-button');
    },
    proof: () => find.byKey(const ValueKey('trips-list-import-trigger')),
  ),
  HigScene(
    'trip-menu',
    'flutter#761',
    location: '/trips/okinawa',
    act: _openTripMenu,
    proof: () => find.byKey(const ValueKey('trip-action-archive')),
  ),
  HigScene(
    'trip-menu-viewer',
    'flutter#761',
    location: '/trips/okinawa',
    stub: _asViewer,
    act: (tester, f) async {
      await _tapKey(tester, 'trip-actions-menu');
      expect(openMenuEntries(tester), [
        '共編',
        '健檢',
        '｜',
        '行程筆記',
        '｜',
        ..._tripMenuOutput,
      ]);
    },
    proof: () => find.byKey(const ValueKey('trip-action-notes')),
  ),
  HigScene(
    'trip-card-menu',
    'flutter#761',
    location: '/trips',
    act: _openTripCardMenu,
    proof: () => find.byKey(const ValueKey('trip-menu-delete-okinawa')),
  ),
  HigScene(
    'trip-card-hold',
    'flutter#761',
    location: '/trips',
    act: (tester, f) async {
      await tester.longPress(find.text('沖繩家族之旅').first);
      await higSettle(tester);
      expect(openMenuEntries(tester), [
        '分享',
        '共編',
        '健檢',
        '｜',
        '編輯行程',
        '行程筆記',
        '｜',
        '刪除行程',
      ]);
    },
    proof: () => find.byKey(const ValueKey('trip-menu-delete-okinawa')),
  ),
  HigScene(
    'trip-stop-menu',
    'flutter#761',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: _openStopMenu,
    proof: () => find.byKey(const ValueKey('entry-delete-11')),
  ),
  HigScene(
    'trip-stop-hold',
    'flutter#761',
    location: '/trips/okinawa',
    stub: _stopWithDetails,
    act: (tester, f) async {
      await _scrollTimelineTo(tester, 'entry-card-11');
      await tester.longPress(find.text('首里城').first);
      await higSettle(tester);
      expect(openMenuEntries(tester), [
        '在地圖開啟',
        '｜',
        '編輯停留點',
        '移到其他天',
        '｜',
        '刪除停留點',
      ]);
    },
    proof: () => find.byKey(const ValueKey('entry-delete-11')),
  ),
  HigScene(
    'trip-sort',
    'flutter#761',
    location: '/trips/okinawa?sort=1',
    stub: _stopWithDetails,
    act: (tester, f) async {
      expect(find.byKey(const ValueKey('entry-more-11')), findsNothing);
      await _scrollTimelineTo(tester, 'entry-card-11');
    },
    proof: () => find.byKey(const ValueKey('entry-drag-21')),
  ),
  const HigScene('trip-map', '#418', location: '/trips/okinawa/map'),
  HigScene(
    'trip-switcher',
    'flutter#755',
    location: '/trips/okinawa/map',
    act: (tester, f) async => _tapKey(tester, 'trip-title-button'),
    proof: () => find.byKey(const ValueKey('trip-picker-search')),
  ),
  HigScene(
    'trip-map-type-menu',
    '#762',
    location: '/trips/okinawa/map',
    act: (tester, f) async {
      await _tapKey(tester, 'trip-map-type-button');
      await _tapKey(tester, 'trip-map-type-satellite');
      await _tapKey(tester, 'trip-map-type-button');
    },
    proof: () => find.descendant(
      of: find.byKey(const ValueKey('trip-map-type-satellite')),
      matching: find.byIcon(CupertinoIcons.check_mark),
    ),
  ),
  HigScene(
    'trip-map-route-failed',
    '#418',
    location: '/trips/okinawa/map',
    stub: (f) {
      // 路線根本不會被抓取（湊不出相鄰兩點）就看不到失敗提示，所以補第二個停留點並讓抓取失敗。
      _day1WithTwoEntries(f);
      when(
        () => f.map.fetchRoute(
          fromLat: any(named: 'fromLat'),
          fromLng: any(named: 'fromLng'),
          toLat: any(named: 'toLat'),
          toLng: any(named: 'toLng'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => throw ApiError.fromResponse(503, {
          'error': {'code': 'MAPS_LOCKED', 'message': '地圖查詢暫停中，請稍後再試'},
        }),
      );
    },
    proof: () => find.byKey(const ValueKey('trip-map-route-error')),
  ),
  HigScene(
    'trip-notes',
    '#419 #422 #763',
    location: '/trips/okinawa/notes',
    proof: () => find.byKey(const ValueKey('notes-tile-emergency')),
  ),
  for (final (section, proof) in [
    (NoteSection.flights, '出發 · 經濟艙'),
    (NoteSection.lodgings, '11/1 – 11/3 · 2 晚'),
    (NoteSection.reservations, ' · 4 人'),
    (NoteSection.pretrip, 'Bot 維護'),
    (NoteSection.emergency, '駐外館處 · +81-98-862-7008'),
  ])
    HigScene(
      'trip-notes-${section.name}',
      '#763',
      location: '/trips/okinawa/notes/${section.name}',
      proof: () => find.textContaining(proof),
    ),
  HigScene(
    'trip-notes-empty',
    '#763',
    location: '/trips/okinawa/notes/flights',
    stub: (f) => when(
      () => f.trips.watchNotes('okinawa'),
    ).thenAnswer((_) => Stream.value(const TripNotes())),
    proof: () => find.text('還沒有資料'),
  ),
  HigScene(
    'trip-notes-viewer',
    '#763',
    location: '/trips/okinawa/notes/flights',
    stub: _asViewer,
    proof: () => find.textContaining('出發機場：TPE'),
  ),
  const HigScene('trip-print', '#419', location: '/trips/okinawa/print'),
  HigScene(
    'trip-print-menu',
    'flutter#765',
    location: '/trips/okinawa/print',
    act: (tester, f) async {
      await _tapKey(tester, 'trip-print-more');
    },
    proof: () => find.byKey(const ValueKey('trip-print-pdf')),
  ),

  // ── 收藏／探索 ──
  HigScene(
    'favorites',
    '#418 #426',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
    },
  ),
  HigScene(
    'favorites-menu',
    'flutter#765',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _tapKey(tester, 'favorites-sort-action');
    },
    proof: () => find.byKey(const ValueKey('favorites-select-action')),
  ),
  HigScene(
    'favorite-card-menu',
    'flutter#765',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _tapKey(tester, 'favorite-card-more-7');
    },
    proof: () => find.byKey(const ValueKey('favorite-menu-delete-7')),
  ),
  HigScene(
    'favorites-load-failed',
    '#418',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.addError(StateError('fixture'));
    },
  ),
  HigScene(
    'explore',
    '#418 #426 flutter#771',
    location: '/favorites/explore',
    proof: () => find.text('推薦景點'),
  ),
  HigScene(
    'explore-search-results',
    'flutter#771',
    location: '/favorites/explore',
    act: (tester, f) => _searchExplore(tester, '拉麵'),
    proof: () => find.text('搜尋結果'),
  ),
  HigScene(
    'explore-load-more',
    'flutter#772',
    location: '/favorites/explore',
    stub: (f) => _stubExplorePages(f, firstPage: 4),
    proof: () => find.text('載入更多'),
  ),
  HigScene(
    'explore-load-more-failed',
    'flutter#772',
    location: '/favorites/explore',
    stub: (f) => _stubExplorePages(f, firstPage: 10),
    act: (tester, f) async {
      await _scrollExploreToEnd(tester);
      await _scrollExploreToEnd(tester);
    },
    proof: () => find.text('重試載入更多'),
  ),
  HigScene(
    'explore-search-no-results',
    'flutter#771',
    location: '/favorites/explore',
    stub: (f) => _stubExplore(f, q: '拉麵', () async => const []),
    act: (tester, f) => _searchExplore(tester, '拉麵'),
    proof: () => find.text('沒有找到「拉麵」的結果'),
  ),
  HigScene(
    'explore-search-failed-keeps-results',
    'flutter#771',
    location: '/favorites/explore',
    stub: (f) => _stubExplore(f, q: '拉麵', () async => throw _failure),
    act: (tester, f) => _searchExplore(tester, '拉麵'),
    proof: () => find.textContaining('仍顯示先前結果'),
  ),
  HigScene(
    'explore-quota-exhausted',
    'flutter#771',
    location: '/favorites/explore',
    stub: (f) => _stubExplore(
      f,
      () async => throw const ApiError(
        status: 429,
        code: 'MAPS_QUOTA_EXHAUSTED',
        message: '本月查詢額度已用完',
        payload: {
          'error': {'reason': 'monthly_limit', 'resumeDate': '2027-01-01'},
        },
      ),
    ),
    proof: () => find.text('本月查詢額度已用完，1 月 1 日恢復'),
  ),
  HigScene(
    'explore-empty-results',
    '#418 flutter#771',
    location: '/favorites/explore',
    stub: (f) => _stubExplore(f, () async => const []),
    proof: () => find.text('試試這些'),
  ),
  HigScene(
    'explore-search-failed',
    '#418 flutter#771',
    location: '/favorites/explore',
    stub: (f) => _stubExplore(f, () async => throw _failure),
    proof: () => find.text('搜尋暫時失敗'),
  ),

  // ── 帳號 ──
  HigScene(
    'account-home',
    '#425 flutter#770',
    location: '/trips?account=home',
    proof: () => find.text('10 天'),
  ),
  HigScene(
    'account-home-stats-loading',
    'flutter#770',
    location: '/trips?account=home',
    stub: (f) => when(
      () => f.account.fetchAccountStats(),
    ).thenAnswer((_) => Completer<AccountStats>().future),
    proof: () => find.text('…'),
  ),
  HigScene(
    'account-home-stats-failed',
    'flutter#770',
    location: '/trips?account=home',
    stub: (f) => when(
      () => f.account.fetchAccountStats(),
    ).thenAnswer((_) async => throw _failure),
    proof: () => find.text('無法載入統計'),
  ),
  const HigScene(
    'account-sessions',
    '#425',
    location: '/trips?account=sessions',
  ),
  HigScene(
    'account-sessions-load-failed',
    '#425 #418',
    location: '/trips?account=sessions',
    stub: (f) => when(
      () => f.account.fetchAccountSessions(),
    ).thenAnswer((_) async => throw _failure),
  ),
  HigScene(
    'account-sessions-revoke-others-confirm',
    'flutter#769',
    location: '/trips?account=sessions',
    act: (tester, f) async => _tapKey(tester, 'account-sessions-revoke-others'),
    proof: () => find.text('登出其他所有裝置？'),
  ),
  HigScene(
    'account-sessions-revoke-others-failed',
    'flutter#769',
    location: '/trips?account=sessions',
    stub: (f) {
      f.biometric = FakeBiometricAuthenticator();
      when(
        () => f.account.revokeOtherAccountSessions(),
      ).thenAnswer((_) async => throw _failure);
    },
    act: (tester, f) async {
      await _tapKey(tester, 'account-sessions-revoke-others');
      await _tapText(tester, '登出全部');
    },
    proof: () => find.text('登出其他裝置失敗，其他裝置可能仍保持登入。'),
  ),
  HigScene(
    'account-sessions-password',
    'flutter#769',
    location: '/trips?account=sessions',
    stub: (f) => _rejectRevokePassword(f, 'SESSION_REVOKE_PASSWORD_INVALID'),
    act: _submitRevokePassword,
    proof: () => find.text('密碼不正確，請重新輸入'),
  ),
  HigScene(
    'account-sessions-no-password',
    'flutter#769',
    location: '/trips?account=sessions',
    stub: (f) => _rejectRevokePassword(f, 'SESSION_REVOKE_NO_PASSWORD'),
    act: _submitRevokePassword,
    proof: () => find.text('還沒有設定密碼'),
  ),
  HigScene(
    'account-session-offline',
    'flutter#769',
    location: '/trips?account=sessions',
    stub: (f) => f.network = Stream<bool>.value(false),
    act: (tester, f) => _tapKey(tester, 'account-session-row-s2'),
    proof: () => find.text('目前離線，連線後才能登出裝置。'),
  ),
  HigScene(
    'account-sessions-offline',
    'flutter#769',
    location: '/trips?account=sessions',
    stub: (f) => f.network = Stream<bool>.value(false),
    proof: () => find.text('目前離線，連線後才能登出其他裝置。'),
  ),
  const HigScene(
    'account-developer-apps',
    '#425',
    location: '/trips?account=developer-apps',
  ),
  const HigScene(
    'account-developer-app-new',
    '#424 #425',
    location: '/trips?account=developer-apps/new',
  ),
  const HigScene(
    'account-settings-appearance',
    '#426',
    location: '/trips?account=appearance',
  ),
  const HigScene(
    'account-settings-profile',
    '#424',
    location: '/trips?account=profile',
  ),
  HigScene(
    'account-change-password',
    '#529',
    location: '/trips?account=home',
    act: (tester, f) async => _tapKey(tester, 'settings-change-password'),
    proof: () => find.byKey(const ValueKey('change-password-current')),
  ),
  HigScene(
    'account-delete-dialog',
    '#425',
    location: '/trips?account=home',
    act: (tester, f) async {
      await _scrollDown(tester, -1200);
      await _tapKey(tester, 'settings-delete-account');
    },
  ),

  // ── #536：協作、健檢、稽核、停留點路由 ──
  HigScene(
    'collab',
    '#536',
    location: '/collab/okinawa',
    proof: () => find.byKey(const ValueKey('collab-content')),
  ),
  HigScene(
    'collab-members',
    'flutter#764',
    location: '/collab/okinawa',
    stub: _collabMembers,
    proof: () => find.byKey(const ValueKey('member-actions-2')),
  ),
  HigScene(
    'collab-member-menu',
    'flutter#765',
    location: '/collab/okinawa',
    stub: _collabMembers,
    act: (tester, f) async {
      await _tapKey(tester, 'member-actions-2');
    },
    proof: () => find.byKey(const ValueKey('member-remove-2')),
  ),
  HigScene(
    'collab-load-failed',
    '#536',
    location: '/collab/okinawa',
    stub: (f) => when(
      () => f.fixture.collab.fetchMembers(any()),
    ).thenAnswer((_) async => throw _failure),
    proof: () => find.byKey(const ValueKey('collab-page-error')),
  ),
  HigScene(
    'trip-health-not-run',
    '#536',
    location: '/trips/okinawa/health',
    stub: (f) {
      _poiHealthOk(f);
      when(
        () => f.fixture.trips.fetchHealthReport(any()),
      ).thenAnswer((_) async => null);
    },
    proof: () => find.byKey(const ValueKey('trip-health-content')),
  ),
  HigScene(
    'trip-health-findings',
    '#536',
    location: '/trips/okinawa/health',
    stub: (f) {
      _poiHealthOk(f);
      when(() => f.fixture.trips.fetchHealthReport(any())).thenAnswer(
        (_) async => const TripHealthReport(
          tripId: 'okinawa',
          userId: 'u-1',
          status: TripHealthStatus.completed,
          createdAt: '2026-10-10T00:00:00Z',
          completedAt: '2026-10-10T00:01:00Z',
          findings: [
            TripHealthFinding(
              severity: TripHealthSeverity.high,
              title: '第一天行程過滿',
              description: '10:00 到 21:00 之間沒有休息時間。',
              suggestion: '把其中一個景點移到第二天。',
            ),
            TripHealthFinding(
              severity: TripHealthSeverity.low,
              title: '午餐尚未安排',
              description: '第二天沒有用餐停留點。',
            ),
          ],
        ),
      );
    },
    proof: () => find.text('第一天行程過滿'),
  ),
  HigScene(
    'trip-health-load-failed',
    '#536',
    location: '/trips/okinawa/health',
    stub: (f) {
      _poiHealthOk(f);
      when(() => f.fixture.trips.fetchHealthReport(any())).thenThrow(_failure);
    },
    proof: () => find.byKey(const ValueKey('trip-health-load-error')),
  ),
  HigScene(
    'trip-audit',
    '#536',
    location: '/trips/okinawa/audit',
    stub: (f) =>
        when(
          () =>
              f.fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
        ).thenAnswer(
          (_) async => const [
            TripAuditRow(
              id: 1,
              tripId: 'okinawa',
              tableName: 'trip_entries',
              action: TripAuditAction.update,
              createdAt: '2026-10-10T00:00:00Z',
              recordId: 11,
              changedBy: 'ray@example.com',
              diffJson:
                  '{"end_time":{"old":"12:30","new":"13:00"},'
                  '"note":{"old":"帶傘","new":null}}',
            ),
            TripAuditRow(
              id: 2,
              tripId: 'okinawa',
              tableName: 'trip_entries',
              action: TripAuditAction.insert,
              createdAt: '2026-10-09T00:00:00Z',
              recordId: 12,
              changedBy: 'ray@example.com',
            ),
          ],
        ),
    proof: () => find.byKey(const ValueKey('trip-audit-row-1')),
  ),
  HigScene(
    'trip-audit-empty',
    '#536',
    location: '/trips/okinawa/audit',
    stub: (f) => when(
      () => f.fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenAnswer((_) async => const <TripAuditRow>[]),
    proof: () => find.byKey(const ValueKey('trip-audit-empty')),
  ),
  HigScene(
    'trip-audit-load-failed',
    '#536',
    location: '/trips/okinawa/audit',
    stub: (f) => when(
      () => f.fixture.trips.fetchAuditLog(any(), limit: any(named: 'limit')),
    ).thenThrow(_failure),
    proof: () => find.byKey(const ValueKey('trip-audit-error')),
  ),
  HigScene(
    'entry-add',
    '#536 flutter#758',
    location: '/trips/okinawa/entries/new?day=1&mode=search',
    over: true,
    act: _pickSearchedPlaces,
    proof: () => find.text('新增 2 個停留點'),
  ),
  HigScene(
    'entry-add-with-custom',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: _addressFound,
    act: (tester, f) async {
      await _pickAddress(tester, f);
      await _openAddSearch(tester);
      await _pickSearchedPlaces(tester, f);
    },
    proof: () => find.text('新增 3 個停留點'),
  ),
  HigScene(
    'entry-add-custom-incomplete',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    act: (tester, f) async {
      await tester.enterText(
        find.byKey(const ValueKey('custom-stop-name')),
        '集合點',
      );
      await _openAddSearch(tester);
      await _pickSearchedPlaces(tester, f);
    },
    proof: () => find.text('自訂停留點還沒填完：缺位置。補完或清除後才能加入。'),
  ),
  HigScene(
    'entry-add-partly-failed',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1&mode=search',
    over: true,
    stub: _addFailsAfterFirst,
    act: (tester, f) async {
      await _pickSearchedPlaces(tester, f);
      await _tapKey(tester, 'entry-add-submit');
    },
    proof: () => find.text('已加入 1 個，「一蘭拉麵 新宿中央東口店」沒有加入。'),
  ),
  HigScene(
    'entry-add-custom',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: _addressFound,
    act: _pickAddress,
    proof: () => find.textContaining('已選定：首里城公園'),
  ),
  HigScene(
    'entry-add-address-candidates',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: _addressFound,
    act: (tester, f) => _lookUpAddress(tester, '首里'),
    proof: () => find.text('選擇地址'),
  ),
  HigScene(
    'entry-add-address-missing',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: (f) => _stubAddress(f, const []),
    act: (tester, f) => _lookUpAddress(tester, '不存在的路 1 號'),
    proof: () => find.textContaining('找不到「不存在的路 1 號」'),
  ),
  HigScene(
    'entry-edit',
    '#536 flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    proof: () => find.text('停留時間會自動算出。'),
  ),
  HigScene(
    'entry-edit-time',
    'flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) => _tapKey(tester, 'entry-edit-start'),
    proof: () => find.byType(CupertinoDatePicker),
  ),
  HigScene(
    'entry-edit-invalid-time',
    'flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) async {
      await _tapKey(tester, 'entry-edit-start');
      tester
          .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
          .onDateTimeChanged(DateTime(2026, 7, 1, 12));
      await higSettle(tester);
      await _tapKey(tester, 'entry-edit-start');
    },
    proof: () => find.text('結束時間要晚於開始時間。'),
  ),
  HigScene(
    'entry-edit-discard-menu',
    'flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) async {
      await tester.enterText(
        find.byKey(const ValueKey('entry-edit-desc')),
        '改過的說明',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('取消'));
    },
    proof: () => find.text('捨棄變更'),
  ),
  HigScene(
    'entry-edit-delete-confirm',
    'flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) => _tapKey(tester, 'entry-edit-delete'),
    proof: () => find.text('刪除停留點？'),
  ),
  HigScene(
    'entry-copy',
    '#536 flutter#757',
    location: '/trips/okinawa/entries/11/copy',
    over: true,
    stub: _daysToMove,
    act: (tester, f) async {
      await _tapKey(tester, 'entry-action-day-1');
      await _tapKey(tester, 'entry-action-slot-dinner');
    },
    proof: () => find.text('首里城要複製到'),
  ),
  HigScene(
    'entry-move',
    '#536 flutter#757',
    location: '/trips/okinawa/entries/11/move',
    over: true,
    stub: _daysToMove,
    proof: () => find.text('首里城要移動到'),
  ),
  HigScene(
    'entry-move-custom',
    'flutter#757',
    location: '/trips/okinawa/entries/11/move',
    over: true,
    stub: _daysToMove,
    act: (tester, f) async {
      await _tapKey(tester, 'entry-action-day-2');
      await _tapKey(tester, 'entry-action-slot-custom');
      await _tapKey(tester, 'entry-action-start');
    },
    proof: () => find.byType(CupertinoDatePicker),
  ),
  HigScene(
    'entry-move-failed',
    'flutter#757',
    location: '/trips/okinawa/entries/11/move',
    over: true,
    stub: (f) {
      _daysToMove(f);
      when(
        () => f.trips.reorderEntries(
          tripId: any(named: 'tripId'),
          updates: any(named: 'updates'),
        ),
      ).thenThrow(_failure);
    },
    act: (tester, f) async {
      await _tapKey(tester, 'entry-action-day-2');
      await _tapKey(tester, 'entry-action-submit');
    },
    proof: () => find.text('移動失敗，請稍後再試'),
  ),
  HigScene(
    'entry-pois',
    '#536 flutter#756',
    location: '/trips/okinawa/entries/11/pois',
    over: true,
    stub: _entryWithPois,
    proof: () => find.text('時間軸與地圖會顯示這個地點'),
  ),
  HigScene(
    'entry-pois-menu',
    'flutter#756',
    location: '/trips/okinawa/entries/11/pois',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) => _tapKey(tester, 'alt-more-1002'),
    proof: () => find.text('移除備選'),
  ),
  HigScene(
    'entry-swap',
    'flutter#756',
    location: '/trips/okinawa',
    stub: _entryWithPois,
    act: _swapSearched,
    proof: () => find.text('10:00–11:00 · 時間不變'),
  ),
  HigScene(
    'entry-swap-failed',
    'flutter#756',
    location: '/trips/okinawa',
    stub: (f) {
      _entryWithPois(f);
      when(
        () => f.trips.changeEntryPoi(
          tripId: any(named: 'tripId'),
          entryId: any(named: 'entryId'),
          poi: any(named: 'poi'),
          entryPoisVersion: any(named: 'entryPoisVersion'),
        ),
      ).thenThrow(_failure);
    },
    act: (tester, f) async {
      await _swapSearched(tester, f);
      await _tapKey(tester, 'place-picker-submit');
    },
    proof: () => find.text('換景點失敗，請稍後再試。你的選擇還在。'),
  ),
  HigScene(
    'entry-swap-custom',
    'flutter#756',
    location: '/trips/okinawa',
    stub: (f) {
      _entryWithPois(f);
      _addressFound(f);
    },
    act: _swapCustom,
    proof: () => find.textContaining('已選定：首里城公園'),
  ),

  // ── #535：全域地圖、加入行程、確認對話框 ──
  HigScene(
    'global-map',
    '#535',
    location: '/map?tripId=okinawa',
    proof: () => find.byKey(const ValueKey('global-trip-map-okinawa')),
  ),
  HigScene(
    'global-map-empty',
    '#535',
    location: '/map',
    stub: (f) => when(
      f.trips.watchMyTrips,
    ).thenAnswer((_) => Stream.value(const <TripSummary>[])),
    proof: () => find.text('尚無行程'),
  ),
  HigScene(
    'global-map-load-failed',
    '#535',
    location: '/map',
    stub: (f) =>
        when(f.trips.watchMyTrips).thenAnswer((_) => Stream.error(_failure)),
    proof: () => find.text('載入失敗'),
  ),
  // ── #1853：分帳 tab 外殼 ──
  HigScene(
    'expense',
    '#1853',
    location: '/expense?tripId=okinawa',
    proof: () => find.byKey(const ValueKey('expense-empty')),
  ),
  HigScene(
    'expense-empty',
    '#1853',
    location: '/expense',
    stub: (f) => when(
      f.trips.watchMyTrips,
    ).thenAnswer((_) => Stream.value(const <TripSummary>[])),
    proof: () => find.text('尚無行程'),
  ),
  HigScene(
    'expense-load-failed',
    '#1853',
    location: '/expense',
    stub: (f) =>
        when(f.trips.watchMyTrips).thenAnswer((_) => Stream.error(_failure)),
    proof: () => find.text('載入失敗'),
  ),
  HigScene(
    'expense-viewer',
    '#1853',
    location: '/expense?tripId=okinawa',
    stub: (f) {
      when(f.trips.watchMyTrips).thenAnswer(
        (_) => Stream.value(const [
          TripSummary(
            tripId: 'okinawa',
            name: 'okinawa',
            title: '沖繩家族之旅',
            role: 'viewer',
          ),
        ]),
      );
      when(() => f.expense.watchLedger('okinawa')).thenAnswer(
        (_) => Stream.value(
          fixtureLedger('okinawa', canWrite: false, expenses: [_ramenJson]),
        ),
      );
    },
    proof: () => find.byKey(const ValueKey('expense-hero')),
  ),
  // ── #1855：本機帳本、記支出、支出明細、分帳成員 ──
  HigScene(
    'expense-ledger',
    '#1855',
    location: '/expense?tripId=okinawa',
    stub: _stubLedgerWithExpenses,
    proof: () => find.text('一蘭拉麵'),
  ),
  HigScene(
    'expense-menu',
    'flutter#765',
    location: '/expense?tripId=okinawa',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) async {
      await _tapKey(tester, 'expense-more');
    },
    proof: () => find.byKey(const ValueKey('expense-menu-members')),
  ),
  HigScene(
    'expense-row-menu',
    'flutter#765',
    location: '/expense?tripId=okinawa',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) => _tapKeyPrefix(tester, 'expense-row-more-'),
    proof: () => find.text('複製一筆'),
  ),
  HigScene(
    'expense-needs-online',
    '#1855',
    location: '/expense?tripId=okinawa',
    stub: (f) => when(() => f.expense.watchLedger('okinawa')).thenAnswer(
      (_) => Stream.error(
        DioException(
          requestOptions: RequestOptions(path: '/trips/okinawa/ledger'),
          type: DioExceptionType.connectionError,
        ),
      ),
    ),
    proof: () => find.text('需要先連線一次'),
  ),
  HigScene(
    'expense-add',
    '#1855',
    location: '/expense?tripId=okinawa',
    act: (tester, f) async => _tapKey(tester, 'expense-add'),
    proof: () => find.byKey(const ValueKey('expense-amount-field')),
  ),
  HigScene(
    'expense-detail',
    '#1855',
    location: '/expense/okinawa/expenses/e-ramen',
    stub: _stubLedgerWithExpenses,
    proof: () => find.text('刪除支出'),
  ),
  HigScene(
    'expense-members',
    '#1855',
    location: '/expense/okinawa/members',
    proof: () => find.text('小美'),
  ),
  HigScene(
    'expense-member-edit',
    '#1827',
    location: '/expense/okinawa/members',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) async => _tapText(tester, '小美'),
    proof: () => find.byKey(const ValueKey('expense-member-account-button')),
  ),
  HigScene(
    'expense-add-currency-load-failed',
    '#1827',
    location: '/expense?tripId=okinawa',
    stub: (f) =>
        when(f.expense.fetchCurrencies).thenAnswer((_) async => throw _failure),
    act: (tester, f) async => _tapKey(tester, 'expense-add'),
    proof: () => find.byKey(const ValueKey('currency-options-error')),
  ),
  // ── #1856：我的收支、結算、新增還款、分帳的衝突待處理 ──
  HigScene(
    'expense-summary',
    '#1856',
    location: '/expense?tripId=okinawa',
    stub: (f) => _stubSettlementLedger(
      f,
      settlementCurrency: 'TWD',
      rates: const {'JPY': '0.21'},
    ),
    proof: () => find.text('跟你有關的轉帳'),
  ),
  HigScene(
    'expense-settlement',
    '#1856',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(f),
    proof: () => find.byKey(const ValueKey('settle-card-JPY')),
  ),
  HigScene(
    'expense-settlement-combined',
    '#1856',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(
      f,
      settlementCurrency: 'TWD',
      rates: const {'JPY': '0.21'},
    ),
    proof: () => find.byKey(const ValueKey('settle-card-combined')),
  ),
  HigScene(
    'expense-settlement-missing-rates',
    '#1856',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(f, settlementCurrency: 'TWD'),
    proof: () => find.text('還缺日圓的匯率，補上後才能合併結算。'),
  ),
  HigScene(
    'expense-settlement-settled',
    '#1856',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(f, settled: true),
    proof: () => find.text('已結清'),
  ),
  HigScene(
    'expense-repayment-add',
    '#1856',
    location: '/expense?tripId=okinawa',
    stub: (f) => _stubSettlementLedger(f),
    act: (tester, f) async =>
        _tapKey(tester, 'expense-transfer-repay-JPY-m-ray-m-mei'),
    proof: () => find.byKey(const ValueKey('repayment-amount-field')),
  ),
  // ── #763：記支出、記還款、幣別與匯率 ──
  HigScene(
    'expense-add-discard-menu',
    '#763',
    location: '/expense?tripId=okinawa',
    act: (tester, f) async {
      await _tapKey(tester, 'expense-add');
      await _fillExpense(tester);
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('捨棄變更'),
  ),
  for (final (name, method) in [
    ('equal', '均分'),
    ('exact', '金額'),
    ('percent', '比例'),
    ('shares', '份數'),
  ])
    HigScene(
      'expense-add-split-$name',
      '#763',
      location: '/expense?tripId=okinawa',
      act: (tester, f) async {
        await _tapKey(tester, 'expense-add');
        await _fillExpense(tester);
        await _tapText(tester, method);
        await tester.ensureVisible(
          find.byKey(const ValueKey('expense-note-field')),
        );
        await higSettle(tester);
      },
      proof: () => find.byKey(const ValueKey('expense-split-m-mei')),
    ),
  HigScene(
    'expense-add-date',
    '#763',
    location: '/expense?tripId=okinawa',
    act: (tester, f) async {
      await _tapKey(tester, 'expense-add');
      await _tapKey(tester, 'expense-date-button');
    },
    proof: () => find.byType(CalendarDatePicker),
  ),
  HigScene(
    'expense-delete-confirm',
    '#763',
    location: '/expense/okinawa/expenses/e-ramen',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) async => _tapKey(tester, 'expense-detail-delete'),
    proof: () => find.text('刪除「一蘭拉麵」？'),
  ),
  HigScene(
    'expense-repayment-edit',
    '#763',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(f, settled: true),
    act: (tester, f) async => _tapKey(tester, 'settle-repayment-r-1'),
    proof: () => find.text('修正還款'),
  ),
  HigScene(
    'expense-rates',
    '#763',
    location: '/expense/okinawa/settlement',
    stub: (f) => _stubSettlementLedger(
      f,
      settlementCurrency: 'TWD',
      rates: const {'JPY': '0.21'},
    ),
    act: (tester, f) async => _tapKey(tester, 'settle-open-currencies'),
    proof: () => find.byKey(const ValueKey('settle-rate-JPY')),
  ),
  HigScene(
    'sync-conflict-expense',
    '#1856',
    location: '/trips',
    stub: _stubLedgerWithExpenses,
    act: (tester, f) async {
      await _seedLedgerConflicts(tester);
      await _tapText(tester, '檢視');
    },
    proof: () => find.byKey(const ValueKey('conflict-keep-ours-x-stale')),
  ),
  HigScene(
    'add-to-trip-direct',
    '#535',
    location:
        '/favorites/add-to-trip?place_id=p1&name=%E7%BE%8E%E9%BA%97%E6%B5%B7%E6%B0%B4%E6%97%8F%E9%A4%A8&lat=26.69&lng=127.88',
    proof: () => find.byKey(const ValueKey('add-to-trip-submit')),
  ),
  // 預設行程、第 1 天、10:00–11:00 已選好；送出時後端以 409 帶 conflictWith 失敗。
  // resolvePlace 失敗會退回只用 POI 地址組備註，不影響送出。
  HigScene(
    'add-to-trip-time-conflict-alert',
    '#560',
    location:
        '/favorites/add-to-trip?place_id=p1&name=%E7%BE%8E%E9%BA%97%E6%B5%B7%E6%B0%B4%E6%97%8F%E9%A4%A8&lat=26.69&lng=127.88',
    stub: (f) {
      when(
        () => f.poi.resolvePlace(any()),
      ).thenAnswer((_) async => throw _failure);
      when(
        () => f.trips.addEntryToDay(
          tripId: any(named: 'tripId'),
          dayNum: any(named: 'dayNum'),
          title: any(named: 'title'),
          note: any(named: 'note'),
          poiType: any(named: 'poiType'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          source: any(named: 'source'),
        ),
      ).thenAnswer(
        (_) async => throw const ApiError(
          status: 409,
          code: 'CONFLICT',
          message: 'conflict',
          payload: {
            'conflictWith': {
              'entryId': 7,
              'time': '10:30-11:30',
              'title': '首里城',
              'dayNum': 1,
            },
          },
        ),
      );
    },
    act: (tester, f) async {
      await _tapKey(tester, 'add-to-trip-submit');
    },
    // 標題「時段衝突」只出現在 alert；頁面本體沒有這段文字。
    proof: () => find.text('時段衝突'),
  ),
  HigScene(
    'add-to-trip-missing-data',
    '#535',
    location: '/favorites/add-to-trip',
    proof: () => find.text('景點資料缺漏，請從探索頁重新進入'),
  ),
  HigScene(
    'add-to-trip-invalid-favorite',
    '#535',
    location: '/favorites/0/add-to-trip',
    proof: () => find.text('收藏 ID 無效'),
  ),
  HigScene(
    'trip-delete-confirm',
    '#535',
    location: '/trips',
    act: (tester, f) async {
      await _tapKey(tester, 'trip-card-more-okinawa');
      await _tapKey(tester, 'trip-menu-delete-okinawa');
    },
    proof: () => find.byType(TpActionSheet),
  ),
  // ── 彈出層補強（#531 驗證缺口：日期與時間選擇器、sheet、確認框、通知）──
  HigScene(
    'create-trip-date-picker',
    '#531',
    location: '/new-trip',
    over: true,
    act: (tester, f) async => _tapKey(tester, 'create-date-start'),
    proof: () => find.byType(CalendarDatePicker),
  ),
  HigScene(
    'note-edit-sheet',
    '#531 #763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async => _tapKey(tester, 'note-add-flights'),
    proof: () => find.text('和編號至少填一個'),
  ),
  HigScene(
    'note-edit-date-picker',
    '#531 #763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async {
      await _tapKey(tester, 'note-add-flights');
      await _tapKey(tester, 'note-date-depart_at');
    },
    proof: () => find.byType(CalendarDatePicker),
  ),
  HigScene(
    'note-edit-time-picker',
    '#531 #763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async {
      await _tapKey(tester, 'note-row-flights-1');
      await tester.tap(find.byKey(const ValueKey('note-time-depart_at')));
      await higSettle(tester);
    },
    proof: () => find.byWidgetPredicate(
      (w) => w is CupertinoDatePicker && w.mode == CupertinoDatePickerMode.time,
    ),
  ),
  for (final (section, title) in [
    (NoteSection.lodgings, '編輯住宿'),
    (NoteSection.reservations, '編輯預訂'),
    (NoteSection.pretrip, '編輯行前須知'),
    (NoteSection.emergency, '編輯緊急聯絡'),
  ])
    HigScene(
      'note-edit-${section.name}',
      '#763',
      location: '/trips/okinawa/notes/${section.name}',
      act: (tester, f) async =>
          _tapKeyPrefix(tester, 'note-row-${section.name}-'),
      proof: () => find.text(title),
    ),
  HigScene(
    'note-edit-discard-menu',
    '#763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async {
      await _tapKey(tester, 'note-add-flights');
      await tester.enterText(
        find.byKey(const ValueKey('note-field-flight_no')),
        'NH1863',
      );
      await higSettle(tester);
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('捨棄變更'),
  ),
  HigScene(
    'note-edit-failed',
    '#763',
    location: '/trips/okinawa/notes/flights',
    stub: (f) =>
        when(
          () => f.trips.updateNote(
            NoteSection.flights,
            seen: any(named: 'seen'),
            tripId: any(named: 'tripId'),
            rowId: any(named: 'rowId'),
            fields: any(named: 'fields'),
            expectedVersion: any(named: 'expectedVersion'),
          ),
        ).thenAnswer(
          (_) async => throw const ApiError(
            status: 500,
            code: 'HTTP_500',
            message: '伺服器暫時無法處理',
          ),
        ),
    act: (tester, f) async {
      await _tapKey(tester, 'note-row-flights-1');
      await tester.enterText(
        find.byKey(const ValueKey('note-field-cabin_class')),
        '商務艙',
      );
      await tester.pump();
      await _tapKey(tester, 'note-edit-submit');
    },
    proof: () => find.text('沒有存到，輸入的內容還在。請稍後再試。'),
  ),
  HigScene(
    'favorites-filter-sheet',
    '#531',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _tapKey(tester, 'favorites-filter-action');
    },
    proof: () => find.text('篩選收藏'),
  ),
  HigScene(
    'favorites-selecting',
    'flutter#764',
    location: '/favorites',
    act: _selectFirstFavorite,
    proof: () => find.byKey(const ValueKey('favorites-delete-selected')),
  ),
  HigScene(
    'favorites-remove-confirm',
    '#531',
    location: '/favorites',
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester);
      await _swipeDeleteFirst(tester, 'favorite-dismiss-');
    },
    proof: () => find.descendant(
      of: find.byType(TpAlertDialog),
      matching: find.textContaining('移除「'),
    ),
  ),

  HigScene(
    'favorites-removed-notice',
    '#531',
    location: '/favorites',
    // 通知橫幅約 2.5 秒後自動消失；不等 pumpAndSettle（會等到它消失），改用固定時間的 pump。
    settle: false,
    stub: (f) => when(
      () => f.fixture.favorites.deleteFavorite(any()),
    ).thenAnswer((_) async {}),
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
      await higSettle(tester, settle: false);
      await _tapKeyPrefix(tester, 'favorite-card-more-');
      await _tapKeyPrefixNoSettle(tester, 'favorite-menu-delete-');
      await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '移除'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
    proof: () => find.textContaining('已移除'),
  ),
  HigScene(
    'account-delete-preview-failed',
    '#531',
    location: '/trips?account=home',
    stub: (f) => when(
      f.fixture.auth.fetchAccountDeletionPreview,
    ).thenAnswer((_) async => throw _failure),
    act: (tester, f) async {
      await _scrollDown(tester, -1200);
      await _tapKey(tester, 'settings-delete-account');
    },
    proof: () => find.text('無法載入刪除資訊'),
  ),

  // ── 彈出層補強 2：不可復原動作的確認（選單觸發走 action sheet、直接按鈕走 alert）──
  HigScene(
    'share-revoke-confirm',
    '#531',
    location: '/share-trip/okinawa',
    stub: (f) => when(() => f.share.fetchShares(any())).thenAnswer(
      (_) async => const [
        TripShare(id: 7, label: '給家人', visibleSections: ['timeline']),
      ],
    ),
    act: (tester, f) async {
      await _tapKey(tester, 'share-actions-7');
      await _tapKey(tester, 'share-revoke-7');
    },
    proof: () => find.textContaining('撤銷「給家人」'),
  ),
  HigScene(
    'collab-remove-member-confirm',
    '#531',
    location: '/collab/okinawa',
    stub: (f) => when(() => f.fixture.collab.fetchMembers(any())).thenAnswer(
      (_) async => const [
        TripMember(id: 1, email: 'ray@example.com', role: 'owner'),
        TripMember(id: 2, email: 'mei@example.com', role: 'member'),
      ],
    ),
    act: (tester, f) async {
      await _tapKey(tester, 'member-actions-2');
      await _tapKey(tester, 'member-remove-2');
    },
    proof: () => find.textContaining('移除「mei@example.com」'),
  ),
  HigScene(
    'collab-revoke-invite-confirm',
    '#531',
    location: '/collab/okinawa',
    stub: (f) => when(() => f.fixture.collab.fetchInvites(any())).thenAnswer(
      (_) async => const [
        TripInvite(
          id: 'i-1',
          invitedEmail: 'kai@example.com',
          daysRemaining: 5,
        ),
      ],
    ),
    act: (tester, f) async => _tapText(tester, '撤銷'),
    proof: () => find.textContaining('撤銷「kai@example.com」的邀請'),
  ),
  HigScene(
    'timeline-delete-entry-confirm',
    '#531',
    location: '/trips/okinawa',
    act: (tester, f) async {
      await _tapKeyPrefix(tester, 'entry-more-');
      await _tapKeyPrefix(tester, 'entry-delete-');
    },
    proof: () => find.textContaining('相關交通時間將重新計算'),
  ),

  // ── 彈出層補強 3：帳號類的不可復原確認 ──
  HigScene(
    'account-session-revoke-confirm',
    '#531',
    location: '/trips?account=sessions',
    act: (tester, f) async {
      await _tapKey(tester, 'account-session-row-s2');
      await _tapKey(tester, 'account-session-revoke-s2');
    },
    proof: () => find.textContaining('這會立即移除此裝置的登入狀態'),
  ),
  HigScene(
    'developer-app-delete-confirm',
    '#531',
    location: '/trips?account=developer-apps',
    act: (tester, f) async {
      await _tapKeyPrefix(tester, 'developer-app-row-');
      await tester.drag(
        find
            .ancestor(
              of: find.byKey(const Key('developer-app-name')),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -2000),
      );
      await higSettle(tester);
      // 場景畫面裡「停用應用程式」捲到底仍有一半在螢幕外（中心點 y=894，螢幕高 874），點不到，
      // 所以直接觸發它的 onPressed。這個畫面現象本身記為待真機確認（修改清單 A19）。
      final row = tester.widget<TpFormRow>(
        find.byKey(const Key('developer-app-delete')),
      );
      row.onTap!();
      await higSettle(tester);
    },
    proof: () => find.textContaining('所有既有連線都將失效'),
  ),

  // ── 彈出層補強 4：左滑刪除確認與各表單 sheet ──
  HigScene(
    'note-delete-confirm',
    '#531 #763',
    location: '/trips/okinawa/notes/flights',
    act: (tester, f) async => _swipeDeleteFirst(tester, 'note-dismiss-'),
    proof: () => find.text('刪除航班？'),
  ),
  HigScene(
    'entry-alternate-remove-confirm',
    '#531',
    location: '/trips/okinawa/entries/11/pois',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) async => _swipeDeleteFirst(tester, 'alt-swipe-'),
    proof: () => find.text('移除備選景點？'),
  ),
  HigScene(
    'poi-info-edit-sheet',
    '#531',
    location: '/trips/okinawa/entries/11/pois',
    over: true,
    stub: _entryWithPois,
    act: (tester, f) async => _tapKey(tester, 'poi-edit-master'),
    proof: () => find.text('訂位資訊'),
  ),
  HigScene(
    'entry-edit-sheet',
    '#531',
    location: '/trips/okinawa',
    stub: _entryDetailOk,
    act: (tester, f) async {
      await _tapKeyPrefix(tester, 'entry-more-');
      await _tapKeyPrefix(tester, 'entry-edit-');
    },
    proof: () => find.text('編輯停留點'),
  ),
  // 「保留你的版本？」三處確認：停留點靠即時推送，筆記與交通靠 409 後重新載入（見各 stub 的註解）。
  // 確認框標題與按鈕在三處完全相同（共用 confirmKeepMyVersion），所以 act 內另外斷言背景 sheet 的專屬文字。
  HigScene(
    'entry-edit-sheet-remote-conflict',
    '#559',
    location: '/trips/okinawa',
    stub: _entryDetailLive,
    act: _entryEditWithRemoteConflict,
    // 9:30 只可能來自協作者的新版本，證明遠端更新已併進表單（與草稿同時存在）。
    proof: () => find.textContaining('9:30'),
  ),
  HigScene(
    'entry-edit-overwrite-confirm',
    '#559',
    location: '/trips/okinawa',
    stub: _entryDetailLive,
    act: (tester, f) async {
      await _entryEditWithRemoteConflict(tester, f);
      await _tapKey(tester, 'entry-edit-submit');
      expect(find.text('編輯停留點'), findsWidgets, reason: '背景要是停留點編輯 sheet');
      expect(find.textContaining('9:30'), findsWidgets, reason: '對方版本已進表單');
    },
    proof: () => find.text('保留我的版本'),
  ),
  HigScene(
    'note-edit-overwrite-confirm',
    '#561',
    location: '/trips/okinawa/notes/flights',
    stub: _noteConflictStub,
    act: (tester, f) async {
      await _tapKeyPrefix(tester, 'note-dismiss-flights-');
      await tester.enterText(
        find.byKey(const ValueKey('note-field-airline')),
        '我的草稿',
      );
      await tester.pump();
      await _tapKey(tester, 'note-edit-submit');
      await _tapKey(tester, 'note-edit-submit');
      expect(find.text('我的草稿'), findsWidgets, reason: '背景要是筆記編輯 sheet 且保留草稿');
    },
    proof: () => find.text('保留我的版本'),
  ),
  HigScene(
    'travel-edit-overwrite-confirm',
    '#561',
    location: '/trips/okinawa',
    stub: _travelConflictStub,
    act: (tester, f) async {
      await _tapKey(tester, 'travel-edit-50');
      final minutes = find.byKey(const ValueKey('travel-min'));
      await _scrollFormTo(tester, minutes);
      await tester.enterText(minutes, '25');
      await tester.pump();
      // 協作者在我們儲存前改了交通段：之後的重新載入才會拿到 v2。
      f.segmentsNow = const [
        TripSegment(
          id: 50,
          fromEntryId: 11,
          toEntryId: 12,
          mode: 'driving',
          min: 40,
          source: 'manual',
          version: 2,
        ),
      ];
      await _tapKey(tester, 'travel-submit');
      await _tapKey(tester, 'travel-submit');
      expect(find.text('交通方式'), findsWidgets, reason: '背景要是交通編輯 sheet');
    },
    proof: () => find.textContaining('協作者也修改了交通設定'),
  ),
  HigScene(
    'travel-edit-sheet',
    '#531 #759',
    location: '/trips/okinawa',
    stub: _travelDriving,
    act: (tester, f) async => _tapKey(tester, 'travel-edit-50'),
    proof: () => find.text('5.3 km · 自動計算'),
  ),
  HigScene(
    'travel-edit-manual',
    '#759',
    location: '/trips/okinawa',
    stub: _travelConflictStub,
    act: (tester, f) async {
      await _tapKey(tester, 'travel-edit-50');
      await _scrollFormTo(
        tester,
        find.byKey(const ValueKey('travel-mode-no-travel')),
      );
    },
    proof: () => find.text('恢復自動計算'),
  ),
  HigScene(
    'travel-edit-other',
    '#759',
    location: '/trips/okinawa',
    stub: _travelDriving,
    act: _travelOtherDraft,
    proof: () => find.text('請填 1 到 1440 的整數。'),
  ),
  HigScene(
    'travel-edit-discard-menu',
    '#759',
    location: '/trips/okinawa',
    stub: _travelDriving,
    act: (tester, f) async {
      await _tapKey(tester, 'travel-edit-50');
      await _tapKey(tester, 'travel-mode-monorail');
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('捨棄變更'),
  ),
  HigScene(
    'travel-edit-failed',
    '#759',
    location: '/trips/okinawa',
    stub: (f) {
      _travelDriving(f);
      when(
        () => f.trips.updateSegment(
          tripId: any(named: 'tripId'),
          segmentId: any(named: 'segmentId'),
          mode: any(named: 'mode'),
          submode: any(named: 'submode'),
          clearSubmode: any(named: 'clearSubmode'),
          min: any(named: 'min'),
          noTravel: any(named: 'noTravel'),
          expectedVersion: any(named: 'expectedVersion'),
        ),
      ).thenAnswer((_) async => throw _failure);
    },
    act: (tester, f) async {
      await _tapKey(tester, 'travel-edit-50');
      await _tapKey(tester, 'travel-mode-monorail');
      await _tapKey(tester, 'travel-submit');
    },
    proof: () => find.textContaining('交通方式沒有存到'),
  ),
  HigScene(
    'share-edit-sheet',
    '#531',
    location: '/share-trip/okinawa',
    stub: (f) => when(() => f.share.fetchShares(any())).thenAnswer(
      (_) async => const [
        TripShare(id: 7, label: '給家人', visibleSections: ['timeline']),
      ],
    ),
    act: (tester, f) async {
      await _tapKey(tester, 'share-actions-7');
      await _tapKey(tester, 'share-edit-btn-7');
    },
    proof: () => find.byKey(const ValueKey('share-edit-label')),
  ),
  HigScene(
    'explore-custom-region-sheet',
    '#531',
    location: '/favorites/explore',
    act: (tester, f) async {
      await _tapKey(tester, 'explore-region');
      await _tapText(tester, '自訂地區…');
    },
    proof: () => find.byKey(const ValueKey('explore-custom-region-field')),
  ),

  // ── 邀請 ──
  const HigScene(
    'invite-signed-in',
    '#415',
    location: '/invite?token=demo-invite-token',
  ),
  HigScene(
    'invite-wrong-account',
    '#415',
    location: '/invite?token=demo-invite-token',
    stub: (f) => when(() => f.fixture.collab.fetchInvitation(any())).thenAnswer(
      (_) async => const InvitationDetails(
        tripId: 'okinawa',
        tripTitle: '沖繩家族之旅',
        invitedEmail: 'someone-else@example.com',
        inviterDisplayName: 'Mia',
        inviterEmail: 'mia@example.com',
        expiresAt: '2026-11-01T00:00:00Z',
      ),
    ),
  ),
  HigScene(
    'invite-wrong-account-pending',
    '#415',
    location: '/invite?token=demo-invite-token',
    stub: (f) => when(() => f.fixture.collab.fetchInvitation(any())).thenAnswer(
      (_) async => const InvitationDetails(
        tripId: 'okinawa',
        tripTitle: '沖繩家族之旅',
        invitedEmail: 'someone-else@example.com',
        inviterDisplayName: 'Mia',
        inviterEmail: 'mia@example.com',
        expiresAt: '2026-11-01T00:00:00Z',
      ),
    ),
    act: (tester, f) async {
      // logout_confirm 讀的是 cacheStore 佇列，不是 pending 計數串流。
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TriplineApp)),
      );
      for (var i = 0; i < 3; i++) {
        await container
            .read(cacheStoreProvider)
            .appendMutation(
              QueuedMutation(
                id: 'q$i',
                method: 'PATCH',
                path: '/trips/okinawa',
                type: 'update-entry',
                cacheKey: 'trips/okinawa',
                args: const {},
                createdAt: '2026-10-10T00:00:00Z',
              ),
            );
      }
      await _tapText(tester, '切換帳號');
    },
  ),
  HigScene(
    'invite-load-failed',
    '#415',
    location: '/invite?token=demo-invite-token',
    stub: (f) => when(
      () => f.fixture.collab.fetchInvitation(any()),
    ).thenAnswer((_) async => throw _failure),
  ),
  const HigScene(
    'invite-logged-out',
    '#415',
    location: '/invite?token=demo-invite-token',
    loggedIn: false,
  ),

  // ── 分享 ──
  const HigScene('share-manage', '#416 #430', location: '/share-trip/okinawa'),
  HigScene(
    'share-custom-expiry-missing',
    '#416',
    location: '/share-trip/okinawa',
    act: (tester, f) async {
      await _tapKey(tester, 'share-new');
      await _tapText(tester, '自訂');
    },
  ),
  HigScene(
    'share-link-menu',
    'flutter#765',
    location: '/share-trip/okinawa',
    stub: (f) => when(() => f.share.fetchShares(any())).thenAnswer(
      (_) async => const [
        TripShare(id: 7, label: '給家人', visibleSections: ['timeline']),
      ],
    ),
    act: (tester, f) => _tapKey(tester, 'share-actions-7'),
    proof: () => find.byKey(const ValueKey('share-rotate-7')),
  ),
  HigScene(
    'share-created-card',
    '#416 #430',
    location: '/share-trip/okinawa',
    act: (tester, f) async {
      await _tapKey(tester, 'share-new');
      await _tapKey(tester, 'share-create');
    },
  ),
  HigScene(
    'share-create-failed',
    '#416',
    location: '/share-trip/okinawa',
    stub: (f) => when(
      () => f.share.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async => throw _failure),
    act: (tester, f) async {
      await _tapKey(tester, 'share-new');
      await _tapKey(tester, 'share-create');
    },
  ),
  HigScene(
    'share-list-load-failed',
    '#416',
    location: '/share-trip/okinawa',
    stub: (f) => when(
      () => f.share.fetchShares(any()),
    ).thenAnswer((_) async => throw _failure),
  ),
  const HigScene(
    'public-share',
    '#428',
    location: '/s/demo-token-0123456789',
    loggedIn: false,
  ),
  const HigScene(
    'public-share-signed-in',
    '#428',
    location: '/s/demo-token-0123456789',
  ),

  // ── 離線與 AX 字級 ──
  HigScene(
    'offline-banner-network',
    '#419',
    location: '/trips',
    stub: (f) => f.network = Stream<bool>.value(false),
  ),
  HigScene(
    'offline-banner-pending',
    '#415 #419',
    location: '/trips',
    act: (tester, f) async {
      f.fixture.pendingCountStream.add(2);
    },
  ),
  // 離線橫幅在持久化衝突紀錄非空時出現「N 筆同步衝突」；紀錄直接寫進場景的
  // cacheStore（與 logout_confirm 場景同做法，不碰生產程式碼），再從橫幅點進 sheet。
  HigScene(
    'sync-conflict-sheet',
    '#558',
    location: '/trips',
    act: (tester, f) async {
      await _seedConflicts(tester, 1);
      await _tapText(tester, '檢視');
    },
    // 「完成」（conflict-apply）只出現在 sheet 標題列，橫幅與頁面上沒有。
    proof: () => find.byKey(const ValueKey('conflict-apply')),
  ),
  HigScene(
    'sync-conflict-sheet-many',
    '#558',
    location: '/trips',
    act: (tester, f) async {
      await _seedConflicts(tester, 5);
      await _tapText(tester, '檢視');
      // 先選一筆，讓卡片出現已選標示。
      await _tapKey(tester, 'conflict-keep-ours-c0');
    },
    // 第二筆衝突的按鈕只在多筆時才存在（單筆版只有 c0）。
    proof: () => find.byKey(const ValueKey('conflict-keep-ours-c1')),
  ),
  const HigScene(
    'ax-welcome-2x',
    '#422',
    location: '/welcome',
    loggedIn: false,
    textScale: 2.0,
  ),
  const HigScene(
    'ax-login-2x',
    '#422',
    location: '/welcome',
    loggedIn: false,
    textScale: 2.0,
  ),
  const HigScene(
    'ax-trips-list-2x',
    '#422',
    location: '/trips',
    textScale: 2.0,
  ),
  const HigScene(
    'ax-trip-timeline-2x',
    '#422 #423',
    location: '/trips/okinawa',
    textScale: 2.0,
  ),
  HigScene(
    'ax-travel-edit-2x',
    '#759',
    location: '/trips/okinawa',
    textScale: 2.0,
    stub: _travelDriving,
    act: (tester, f) async => _tapKey(tester, 'travel-edit-50'),
    proof: () => find.text('5.3 km · 自動計算'),
  ),
  HigScene(
    'ax-trip-card-menu-2x',
    'flutter#761',
    location: '/trips',
    textScale: 2.0,
    act: _openTripCardMenu,
    proof: () => find.byKey(const ValueKey('trip-menu-share-okinawa')),
  ),
  HigScene(
    'ax-trip-stop-menu-2x',
    'flutter#761',
    location: '/trips/okinawa',
    textScale: 2.0,
    stub: _stopWithDetails,
    act: _openStopMenu,
    proof: () => find.byKey(const ValueKey('entry-open-map-11')),
  ),
  HigScene(
    'ax-trip-stop-expanded-2x',
    'flutter#760',
    location: '/trips/okinawa',
    textScale: 2.0,
    stub: _stopWithDetails,
    act: _expandStop,
    proof: () => find.byKey(const ValueKey('entry-note-11')),
  ),
  const HigScene(
    'ax-share-manage-2x',
    '#422 #416',
    location: '/share-trip/okinawa',
    textScale: 2.0,
  ),
  HigScene(
    'ax-expense-2x',
    '#763',
    location: '/expense?tripId=okinawa',
    textScale: 2,
    stub: (f) => _stubSettlementLedger(f),
    proof: () => find.byKey(const ValueKey('expense-hero')),
  ),
  HigScene(
    'ax-expense-add-2x',
    '#763',
    location: '/expense?tripId=okinawa',
    textScale: 2,
    act: (tester, f) async => _tapKey(tester, 'expense-add'),
    proof: () => find.byKey(const ValueKey('expense-amount-field')),
  ),
  HigScene(
    'ax-settlement-2x',
    '#763',
    location: '/expense/okinawa/settlement',
    textScale: 2,
    stub: (f) => _stubSettlementLedger(f),
    proof: () => find.byKey(const ValueKey('settle-hero')),
  ),
  HigScene(
    'ax-account-home-2x',
    '#422 #425 flutter#770',
    location: '/trips?account=home',
    textScale: 2.0,
    proof: () => find.text('10 天'),
  ),
  const HigScene(
    'ax-invite-2x',
    '#422 #415',
    location: '/invite?token=demo-invite-token',
    textScale: 2.0,
  ),
  const HigScene(
    'ax-trips-list-3x',
    '#422',
    location: '/trips',
    textScale: 3.0,
  ),

  // ── App 鎖 ──
  HigScene(
    'app-lock-locked',
    '#462',
    location: '/trips',
    stub: (f) {
      f.appLockEnabled = true;
      f.biometric = _PendingBiometric();
    },
    settle: false,
  ),
  HigScene(
    'app-lock-locked-ax-2x',
    '#462 #422',
    location: '/trips',
    stub: (f) {
      f.appLockEnabled = true;
      f.biometric = _PendingBiometric();
    },
    textScale: 2.0,
    settle: false,
  ),
  HigScene(
    'account-home-security',
    '#462 #425',
    location: '/trips?account=home',
    act: (tester, f) async => _scrollDown(tester, -400),
  ),
  HigScene(
    'ax-account-home-2x-bottom',
    '#422 #462',
    location: '/trips?account=home',
    textScale: 2.0,
    act: (tester, f) async => _scrollDown(tester, -1200),
  ),

  // ── 更多大字級畫面 ──
  const HigScene(
    'ax-trip-map-2x',
    '#422',
    location: '/trips/okinawa/map',
    textScale: 2.0,
  ),
  const HigScene(
    'ax-trip-notes-2x',
    '#422',
    location: '/trips/okinawa/notes',
    textScale: 2.0,
  ),
  HigScene(
    'ax-note-edit-2x',
    '#763',
    location: '/trips/okinawa/notes/flights',
    textScale: 2.0,
    act: (tester, f) async => _tapKey(tester, 'note-row-flights-1'),
    proof: () => find.text('編輯航班'),
  ),
  const HigScene(
    'ax-trip-print-2x',
    '#422',
    location: '/trips/okinawa/print',
    textScale: 2.0,
  ),
  HigScene(
    'ax-favorites-2x',
    '#422',
    location: '/favorites',
    textScale: 2.0,
    act: (tester, f) async {
      f.favoritesStream.add(releaseSmokeFavorites);
    },
    // 沒有資料流就只會拍到載入骨架；要確認真的渲染出收藏清單。
    proof: () => find.text('暖暮拉麵'),
  ),
  const HigScene(
    'ax-explore-2x',
    '#422',
    location: '/favorites/explore',
    textScale: 2.0,
  ),
  const HigScene(
    'ax-public-share-2x',
    '#422',
    location: '/s/demo-token-0123456789',
    loggedIn: false,
    textScale: 2.0,
  ),
  const HigScene(
    'ax-trip-create-2x',
    '#422',
    location: '/new-trip',
    over: true,
    textScale: 2.0,
  ),
  HigScene(
    'ax-entry-add-custom-2x',
    'flutter#758',
    location: '/trips/okinawa/entries/new?day=1',
    over: true,
    stub: _addressFound,
    act: _pickAddress,
    textScale: 2.0,
    proof: () => find.textContaining('已選定：首里城公園'),
  ),
  HigScene(
    'ax-entry-edit-2x',
    'flutter#756',
    location: '/trips/okinawa/entries/11/edit',
    over: true,
    stub: _entryWithPois,
    textScale: 2.0,
    proof: () => find.text('編輯停留點'),
  ),
  HigScene(
    'ax-entry-move-2x',
    'flutter#757',
    location: '/trips/okinawa/entries/11/move',
    over: true,
    stub: _daysToMove,
    textScale: 2.0,
    proof: () => find.text('首里城要移動到'),
  ),
  HigScene(
    'ax-entry-pois-2x',
    'flutter#756',
    location: '/trips/okinawa/entries/11/pois',
    over: true,
    stub: _entryWithPois,
    textScale: 2.0,
    proof: () => find.text('管理地點'),
  ),
  const HigScene(
    'ax-account-appearance-2x',
    '#422',
    location: '/trips?account=appearance',
    textScale: 2.0,
  ),

  // ── 接上新的 Bot（flutter#665）──
  HigScene(
    'bot-connect-method',
    'flutter#665',
    location: '/bot/connect',
    proof: () => find.text('接上新的 Bot'),
  ),
  HigScene(
    'bot-connect-oauth',
    'flutter#665',
    location: '/bot/connect',
    act: (tester, f) async => _tapKey(tester, 'bot-connect-method-oauth'),
    proof: () => find.text('把這個網址交給 Bot'),
  ),
  HigScene(
    'bot-connect-scopes',
    'flutter#665',
    location: '/bot/connect',
    act: (tester, f) async {
      await _tapKey(tester, 'bot-connect-method-token');
    },
    proof: () => find.text('第 1 步，共 4 步'),
  ),
  HigScene(
    'bot-connect-trip-range',
    'flutter#665',
    location: '/bot/connect',
    act: (tester, f) async {
      await _tapKey(tester, 'bot-connect-method-token');
      await _tapKey(tester, 'bot-connect-next');
      await _tapKey(tester, 'bot-connect-range-selected');
      await _tapKey(tester, 'bot-connect-trip-okinawa');
    },
    proof: () => find.text('已選 1 個行程'),
  ),
  HigScene(
    'bot-connect-name-expiry',
    'flutter#665',
    location: '/bot/connect?from=$_botOldTokenId',
    act: (tester, f) async {
      for (var i = 0; i < 2; i++) {
        await _tapKey(tester, 'bot-connect-next');
      }
    },
    proof: () => find.text('第 3 步，共 4 步'),
  ),
  HigScene(
    'bot-connect-limit-reached',
    'flutter#665',
    location: '/bot/connect?from=$_botOldTokenId',
    stub: (f) =>
        when(
          () => f.account.createAccessToken(
            name: any(named: 'name'),
            scopes: any(named: 'scopes'),
            tripRange: any(named: 'tripRange'),
            expiresInDays: any(named: 'expiresInDays'),
          ),
        ).thenThrow(
          const ApiError(
            status: 409,
            code: 'ACCESS_TOKEN_LIMIT_REACHED',
            message: 'limit',
          ),
        ),
    act: (tester, f) async {
      for (var i = 0; i < 2; i++) {
        await _tapKey(tester, 'bot-connect-next');
      }
      await _tapKey(tester, 'bot-connect-create');
    },
    proof: () => find.textContaining('最多只能有 10 組存取權杖'),
  ),
  HigScene(
    'bot-connect-done',
    'flutter#665',
    location: '/bot/connect?from=$_botOldTokenId',
    act: _botConnectCreateFromOld,
    proof: () => find.text('把網址和存取權杖交給 Bot'),
  ),
  HigScene(
    'bot-connect-rebuild-revoke-confirm',
    'flutter#665',
    location: '/bot/connect?from=$_botOldTokenId',
    act: (tester, f) async {
      await _botConnectCreateFromOld(tester, f);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final copy = find.byKey(const ValueKey('bot-connect-copy-token'));
      await tester.ensureVisible(copy);
      await higSettle(tester);
      await tester.tap(copy);
      await higSettle(tester);
      await _tapKey(tester, 'bot-connect-done');
    },
    proof: () => find.text('撤銷舊的「MuseBot 旅遊群組」？'),
  ),
  HigScene(
    'bot-connect-discard-confirm',
    'flutter#665',
    location: '/bot/connect?from=$_botOldTokenId',
    act: (tester, f) async {
      await _tapKey(tester, 'bot-connect-scope-trips:delete');
      await tester.tap(find.byTooltip('取消'));
      await higSettle(tester);
    },
    proof: () => find.text('放棄這次設定？'),
  ),
];

const _botOldTokenId = 'at_musebot';

Future<void> _botConnectCreateFromOld(WidgetTester tester, HigFakes f) async {
  for (var i = 0; i < 2; i++) {
    await _tapKey(tester, 'bot-connect-next');
  }
  await _tapKey(tester, 'bot-connect-create');
}

/// TpChip／TpSegmentedControl／TpPickerField 的元件展示頁（跟隨 [mode]）。
Future<void> runHigComponentsScene(
  WidgetTester tester,
  ThemeMode mode,
  HigCapture capture, {
  String name = 'components',
  double textScale = 1.0,
}) async {
  final theme = mode == ThemeMode.dark ? AppTheme.dark() : AppTheme.light();
  await _resetErrorBanner(tester);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('TpChip'),
              Wrap(
                spacing: 8,
                children: [
                  TpChip(label: '全部', selected: true, onPressed: () {}),
                  TpChip(label: '景點', onPressed: () {}),
                  TpChip(label: '餐廳', onPressed: () {}),
                  const TpChip(label: '停用'),
                ],
              ),
              const SizedBox(height: 24),
              const Text('TpSegmentedControl'),
              TpSegmentedControl<String>(
                value: 'b',
                options: const {'a': '永久', 'b': '24 小時', 'c': '7 天', 'd': '自訂'},
                onChanged: (_) {},
              ),
              const SizedBox(height: 12),
              TpSegmentedControl<String>(
                value: 'a',
                options: const {'a': '永久', 'b': '24 小時'},
                onChanged: null,
              ),
              const SizedBox(height: 24),
              const Text('TpPickerField'),
              TpPickerField<String>(
                label: '語言',
                value: 'zh',
                options: const {'zh': '繁體中文', 'en': 'English'},
                onChanged: (_) {},
              ),
              const SizedBox(height: 12),
              TpPickerField<String>(
                label: '交通方式',
                value: null,
                options: const {'car': '開車', 'walk': '步行'},
                onChanged: (_) {},
              ),
              const SizedBox(height: 12),
              TpPickerField<String>(
                label: '停用欄位',
                value: 'zh',
                options: const {'zh': '繁體中文'},
                onChanged: null,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await higSettle(tester);
  await capture(name);
}

/// 我的 Bot 場景的預設存取權杖：60 天後到期，不會標即將到期。
AccessToken higAccessToken({
  String id = 'at_musebot',
  String name = 'MuseBot 旅遊群組',
  Duration expiresIn = const Duration(days: 60),
}) {
  final now = DateTime.now().toUtc();
  return AccessToken(
    id: id,
    name: name,
    tokenHint: '3f9a',
    scopes: const ['trips:read'],
    tripRange: const TripRange.selected(['okinawa']),
    expiresAt: now.add(expiresIn).toIso8601String(),
    lastUsedAt: now.subtract(const Duration(hours: 2)).toIso8601String(),
    createdAt: now.subtract(const Duration(days: 30)).toIso8601String(),
  );
}

void _stubExpiringToken(HigFakes f) {
  when(() => f.account.fetchAccessTokens()).thenAnswer(
    (_) async => [
      higAccessToken(
        id: 'at_notes',
        name: '個人筆記同步',
        expiresIn: const Duration(days: 3),
      ),
    ],
  );
}

const _ramenJson = {
  'id': 'e-ramen',
  'currency': 'JPY',
  'amount': 4800,
  'payerId': 'm-mei',
  'splitMethod': 'equal',
  'splits': [
    {'memberId': 'm-ray'},
    {'memberId': 'm-mei'},
  ],
  'title': '一蘭拉麵',
  'date': '2027-03-12',
  'category': 'food',
  'version': 1,
};

void _stubTableLedger(HigFakes f) =>
    when(() => f.expense.watchLedger('okinawa')).thenAnswer(
      (_) => Stream.value(
        fixtureLedger(
          'okinawa',
          expenses: const [
            {
              'id': 'e-hotel',
              'currency': 'TWD',
              'amount': 6000,
              'payerId': 'm-ray',
              'splitMethod': 'equal',
              'splits': [
                {'memberId': 'm-ray'},
                {'memberId': 'm-mei'},
              ],
              'title': '民宿訂金',
              'date': '2027-03-11',
              'category': 'lodging',
              'version': 1,
            },
            _ramenJson,
            {
              'id': 'e-taxi',
              'currency': 'JPY',
              'amount': 1800,
              'payerId': 'm-ray',
              'splitMethod': 'shares',
              'splits': [
                {'memberId': 'm-ray', 'value': 1},
                {'memberId': 'm-mei', 'value': 2},
              ],
              'title': '機場到旅館的計程車',
              'date': '2027-03-12',
              'category': 'transport',
              'version': 1,
            },
            {
              'id': 'e-aquarium',
              'currency': 'JPY',
              'amount': 4360,
              'payerId': 'm-mei',
              'splitMethod': 'equal',
              'splits': [
                {'memberId': 'm-mei'},
              ],
              'title': '美麗海水族館',
              'date': '2027-03-13',
              'category': 'ticket',
              'version': 1,
            },
          ],
        ),
      ),
    );

void _stubSettlementLedger(
  HigFakes f, {
  String? settlementCurrency,
  Map<String, String> rates = const {},
  bool settled = false,
}) => when(() => f.expense.watchLedger('okinawa')).thenAnswer(
  (_) => Stream.value(
    fixtureLedger(
      'okinawa',
      settlementCurrency: settlementCurrency,
      rates: rates,
      expenses: [
        _ramenJson,
        if (!settled)
          const {
            'id': 'e-hotel',
            'currency': 'TWD',
            'amount': 6000,
            'payerId': 'm-ray',
            'splitMethod': 'equal',
            'splits': [
              {'memberId': 'm-ray'},
              {'memberId': 'm-mei'},
            ],
            'title': '民宿訂金',
            'date': '2027-03-11',
            'category': 'lodging',
            'version': 1,
          },
      ],
      repayments: [
        if (settled)
          const {
            'id': 'r-1',
            'currency': 'JPY',
            'amount': 2400,
            'fromId': 'm-ray',
            'toId': 'm-mei',
            'date': '2027-03-13',
            'note': '拉麵錢',
            'version': 1,
          },
      ],
    ),
  ),
);

Future<void> _fillExpense(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('expense-amount-field')),
    '1000',
  );
  await tester.enterText(
    find.byKey(const ValueKey('expense-title-field')),
    '一蘭拉麵',
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await higSettle(tester);
}

Future<void> _seedLedgerConflicts(WidgetTester tester) async {
  final store = ProviderScope.containerOf(
    tester.element(find.byType(TriplineApp)),
  ).read(cacheStoreProvider);
  const ledgerKey = 'GET /trips/okinawa/ledger';
  const ramenBase = {
    'currency': 'JPY',
    'amount': 4800,
    'payerId': 'm-mei',
    'splitMethod': 'equal',
    'splits': [
      {'memberId': 'm-ray'},
      {'memberId': 'm-mei'},
    ],
    'title': '一蘭拉麵',
  };
  await store.appendConflict(
    const ConflictRecord(
      id: 'x-stale',
      type: 'expense.patch',
      path: '/trips/okinawa/expenses/e-ramen',
      body: {'amount': 5200, 'title': '一蘭拉麵（加點）', 'expectedVersion': 1},
      args: {'id': 'e-ramen'},
      cacheKey: ledgerKey,
      ours: {'amount': 5200, 'title': '一蘭拉麵（加點）'},
      theirs: {
        'currency': 'JPY',
        'amount': 4800,
        'payerId': 'm-mei',
        'title': '一蘭拉麵',
        'splitMethod': 'exact',
        'splits': [
          {'memberId': 'm-ray', 'value': 3000},
          {'memberId': 'm-mei', 'value': 1800},
        ],
      },
      base: ramenBase,
      newVersion: 2,
      conflictFields: ['amount', 'currency', 'splitMethod', 'splits'],
      createdAt: '2027-03-12T12:00:00Z',
    ),
  );
  await store.appendConflict(
    const ConflictRecord(
      id: 'x-rejected',
      kind: ConflictKind.rejected,
      errorCode: 'DATA_VALIDATION',
      reason: 'CURRENCY_NOT_ALLOWED',
      method: 'PUT',
      type: 'expense.put',
      path: '/trips/okinawa/expenses/e-drug',
      body: {
        'currency': 'KRW',
        'amount': 38000,
        'payerId': 'm-mei',
        'splitMethod': 'equal',
        'splits': [
          {'memberId': 'm-ray'},
          {'memberId': 'm-mei'},
        ],
        'title': '藥妝店',
        'date': '2027-03-13',
      },
      args: {'id': 'e-drug'},
      cacheKey: ledgerKey,
      ours: {},
      theirs: {},
      newVersion: null,
      conflictFields: [],
      createdAt: '2027-03-13T12:00:00Z',
    ),
  );
  await store.appendConflict(
    const ConflictRecord(
      id: 'x-delete',
      kind: ConflictKind.deleteStale,
      errorCode: 'STALE_ENTRY',
      method: 'DELETE',
      type: 'expense.delete',
      path: '/trips/okinawa/expenses/e-taxi',
      body: null,
      args: {'id': 'e-taxi', 'expectedVersion': 1},
      cacheKey: ledgerKey,
      ours: {},
      theirs: {
        'id': 'e-taxi',
        'currency': 'JPY',
        'amount': 3600,
        'payerId': 'm-ray',
        'splitMethod': 'shares',
        'splits': [
          {'memberId': 'm-ray', 'value': 1},
          {'memberId': 'm-mei', 'value': 3},
        ],
        'title': '計程車',
        'version': 3,
      },
      newVersion: 3,
      conflictFields: [],
      createdAt: '2027-03-13T13:00:00Z',
    ),
  );
  await higSettle(tester);
}

void _stubLedgerWithExpenses(HigFakes f) =>
    when(() => f.expense.watchLedger('okinawa')).thenAnswer(
      (_) => Stream.value(
        fixtureLedger(
          'okinawa',
          expenses: const [
            {
              'id': 'e-ramen',
              'currency': 'JPY',
              'amount': 4800,
              'payerId': 'm-mei',
              'splitMethod': 'equal',
              'splits': [
                {'memberId': 'm-ray'},
                {'memberId': 'm-mei'},
              ],
              'title': '一蘭拉麵',
              'date': '2027-03-12',
              'category': 'food',
              'createdBy': 'u-2',
              'updatedBy': 'u-1',
              'createdAt': '2027-03-12 11:05:00',
              'updatedAt': '2027-03-12 13:40:00',
              'version': 1,
            },
            {
              'id': 'e-taxi',
              'currency': 'JPY',
              'amount': 3200,
              'payerId': 'm-ray',
              'splitMethod': 'shares',
              'splits': [
                {'memberId': 'm-ray', 'value': 1},
                {'memberId': 'm-mei', 'value': 3},
              ],
              'title': '計程車',
              'date': '2027-03-13',
              'category': 'transport',
              'version': 2,
            },
          ],
        ),
      ),
    );
