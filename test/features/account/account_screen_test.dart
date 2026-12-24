import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/oauth/oauth_providers.dart';
import 'package:tripline/api/oauth/oauth_token_store.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/settings_store.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/app/app_lock.dart';
import 'package:tripline/app/app_version.dart';
import 'package:tripline/features/account/account_sheet.dart';
import 'package:tripline/features/account/account_screen.dart';
import 'package:tripline/features/account/settings/appearance_screen.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';

import '../../helpers/fake_biometric.dart';
import '../../helpers/fake_oauth.dart';
import '../../helpers/solid_accent.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_settings_group.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockAccountRepository extends Mock implements AccountRepository {}

class MockTripRepository extends Mock implements TripRepository {}

/// 攔截 url_launcher 的 launch，回傳實際開出去的網址清單。
List<String> _captureLaunches(WidgetTester tester) {
  final launched = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      launched.add((call.arguments as Map)['url'] as String);
    }
    return true;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
  return launched;
}

void main() {
  late MockAuthRepository mockAuthRepository;
  late MockAccountRepository mockAccountRepository;
  late MockTripRepository mockTripRepository;
  late InMemoryOAuthTokenStore tokenStore;
  late RecordingOAuthRepository oauthRepo;

  const verifiedUser = UserInfo(
    id: 'user-1',
    email: 'ray@example.com',
    emailVerified: true,
    displayName: 'Ray',
  );

  setUp(() {
    mockAuthRepository = MockAuthRepository();
    mockAccountRepository = MockAccountRepository();
    when(() => mockAccountRepository.fetchAccountStats()).thenAnswer(
      (_) async =>
          const AccountStats(tripCount: 3, totalDays: 10, collaboratorCount: 4),
    );
    mockTripRepository = MockTripRepository();
    tokenStore = signedInTokenStore();
    oauthRepo = RecordingOAuthRepository();
  });

  /// 注入登入中的假 user 後渲染 Account sheet root。
  Future<void> pumpAccountScreen(
    WidgetTester tester, {
    UserInfo user = verifiedUser,
    AppVersion version = const AppVersion(version: '0.9.1', buildNumber: '12'),
    String? webTheme,
    BiometricAuthenticator? biometric,
  }) async {
    when(() => mockAuthRepository.currentUser()).thenAnswer((_) async => user);
    // 內容較長，放大測試視窗確保全部 row 都在畫面內。
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepository),
          ...signedInOverrides(store: tokenStore, repo: oauthRepo),
          accountRepositoryProvider.overrideWithValue(mockAccountRepository),
          tripRepositoryProvider.overrideWithValue(mockTripRepository),
          settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
          appVersionProvider.overrideWith((ref) => Future.value(version)),
          if (biometric != null)
            biometricAuthenticatorProvider.overrideWithValue(biometric),
          if (webTheme != null)
            webThemeProvider.overrideWith(
              (ref) =>
                  () => webTheme,
            ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpAccountEntry(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    TextScaler textScaler = TextScaler.noScaling,
    UserInfo user = verifiedUser,
  }) async {
    when(() => mockAuthRepository.currentUser()).thenAnswer((_) async => user);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            appBar: AppBar(
              actions: [
                TpAccountAvatarButton(
                  onPressed: () => showAccountSheet(context),
                ),
              ],
            ),
          ),
        ),
        GoRoute(path: '/account', builder: (_, _) => const AccountScreen()),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepository),
          ...signedInOverrides(store: tokenStore, repo: oauthRepo),
          accountRepositoryProvider.overrideWithValue(mockAccountRepository),
          tripRepositoryProvider.overrideWithValue(mockTripRepository),
          settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
          appVersionProvider.overrideWith(
            (ref) => Future.value(
              const AppVersion(version: '0.9.1', buildNumber: '12'),
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.system,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 59, bottom: 34),
              viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
              textScaler: textScaler,
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('帳號入口使用 person.crop.circle 系統圖示與 44pt glass', (tester) async {
    await pumpAccountEntry(tester);

    final accountButton = find.byKey(const ValueKey('account-avatar-button'));
    expect(
      find.descendant(
        of: accountButton,
        matching: find.byIcon(CupertinoIcons.person_crop_circle),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('帳號'), findsOneWidget);
    final glass = find.descendant(
      of: accountButton,
      matching: find.byKey(const ValueKey('tp-toolbar-glass-button')),
    );
    expect(glass, findsOneWidget);
    expect(tester.getSize(glass), const Size(44, 44));
  });

  testWidgets('帳號 avatar 開啟共用近滿版 HIG sheet 並可由右上關閉', (tester) async {
    await pumpAccountEntry(tester);

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('app-large-sheet'));
    expect(sheet, findsOneWidget);
    expect(find.byType(GlassModalSheetScaffold), findsOneWidget);
    expect(find.byKey(const ValueKey('account-sheet-content')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-sheet-profile')), findsOneWidget);
    expect(find.text('ray@example.com'), findsOneWidget);
    expect(find.text('偏好'), findsOneWidget);
    expect(find.text('安全性'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-app-lock')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('版本 0.9.1（12）'), 200);
    expect(find.text('版本 0.9.1（12）'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-large-sheet-close')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('app-large-sheet-drag-indicator')),
      findsNothing,
    );
    expect(
      tester
          .widget<GlassModalSheetScaffold>(find.byType(GlassModalSheetScaffold))
          .showDragIndicator,
      isFalse,
    );
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getSize(sheet).height, lessThan(screenHeight));
    expect(tester.getSize(sheet).height, greaterThan(screenHeight / 2));

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('帳號 sheet 頂緣貼近狀態列、接近全高且觸底', (tester) async {
    await pumpAccountEntry(tester);

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();

    final sheet = tester.getRect(find.byKey(const ValueKey('app-large-sheet')));
    // 參考影片：面板停在狀態列正下方，只留一道小溝槽，不再是套件預設的 90pt。
    expect(sheet.top, greaterThanOrEqualTo(59));
    expect(sheet.top, lessThanOrEqualTo(59 + 12));
    expect(sheet.bottom, greaterThanOrEqualTo(844));
    expect(sheet.left, closeTo(0, 0.01));
    expect(sheet.right, closeTo(390, 0.01));
  });

  testWidgets('帳號 sheet 由下往上進場、向下退場，不從帳號 icon 放大', (tester) async {
    await pumpAccountEntry(tester);
    final avatar = tester.getRect(
      find.byKey(const ValueKey('account-avatar-button')),
    );

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final sheet = find.byKey(const ValueKey('app-large-sheet'));
    final entering = tester.getRect(sheet);
    await tester.pumpAndSettle();
    final settled = tester.getRect(sheet);
    expect(entering.top, greaterThan(settled.top + 20), reason: '進場時仍在停留位置下方');
    expect(entering.left, closeTo(settled.left, 0.5));
    expect(
      entering.width,
      closeTo(settled.width, 0.5),
      reason: '全寬滑入，不是由 icon 放大',
    );
    expect(entering.width, greaterThan(avatar.width * 4));

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-close')));
    // Close 先過關閉保護與 endOfFrame 才 pop，退場 route 動畫從第三幀開始。
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final leaving = tester.getRect(sheet);
    expect(leaving.top, greaterThan(settled.top + 20), reason: '退場向下移動');
    expect(leaving.width, closeTo(settled.width, 0.5));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('一般寬度使用置中的 form sheet 並保留同一 Navigation Stack', (tester) async {
    await pumpAccountEntry(tester, size: const Size(1024, 768));

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();

    final regularSheet = find.byKey(
      const ValueKey('app-regular-content-sheet'),
    );
    expect(regularSheet, findsOneWidget);
    expect(find.byType(GlassModalSheetScaffold), findsNothing);
    expect(tester.getSize(regularSheet).width, lessThanOrEqualTo(560));
    expect(tester.getSize(regularSheet).height, lessThan(768));

    await tester.tap(find.byKey(const ValueKey('account-sheet-profile')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tp-app-bar-title')),
        matching: find.text('個人資料'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('app-large-sheet-back')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-sheet-content')), findsOneWidget);
  });

  testWidgets('帳號頁版本 footer 在 AX 字級可換行,不被單行截斷', (tester) async {
    await pumpAccountEntry(tester, textScaler: const TextScaler.linear(3));
    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();

    final footer = find.byKey(const ValueKey('account-version-footer'));
    await tester.scrollUntilVisible(
      footer,
      500,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('account-sheet-content')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.widget<Text>(footer).maxLines, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Account grouped list 在 200% Dynamic Type 維持可捲動與可辨識語意', (
    tester,
  ) async {
    await pumpAccountEntry(tester, textScaler: const TextScaler.linear(2));

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('Ray')), findsOneWidget);
    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.scrollUntilVisible(
      deleteRow,
      500,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('account-sheet-content')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('刪除帳號')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // ADR-0019：設定頁「安全性」區是 App 鎖與生物辨識登入開關（開啟者的開關是開著的）。
  testWidgets('開啟生物辨識登入者：安全性區有 App 鎖與開著的生物辨識登入開關', (tester) async {
    await tokenStore.setProtection(TokenProtection.biometric);

    await pumpAccountScreen(tester, biometric: FakeBiometricAuthenticator());

    expect(find.text('安全性'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-app-lock')), findsOneWidget);
    final bioRow = find.byKey(const ValueKey('settings-biometric-login'));
    expect(bioRow, findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: bioRow, matching: find.byType(Switch)),
          )
          .value,
      isTrue,
    );
  });

  testWidgets('帳號頁底部顯示版本與 build number', (tester) async {
    await pumpAccountScreen(tester);

    expect(find.text('版本 0.9.1（12）'), findsOneWidget);
  });

  testWidgets('build number 為空時只顯示版本', (tester) async {
    await pumpAccountScreen(
      tester,
      version: const AppVersion(version: '0.9.1', buildNumber: ''),
    );

    expect(find.text('版本 0.9.1'), findsOneWidget);
  });

  testWidgets('帳號 sheet 表單子頁維持在圓角面板內並使用取消動作', (tester) async {
    await pumpAccountEntry(tester);

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-sheet-profile')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app-large-sheet')), findsOneWidget);
    final profileTitle = find.descendant(
      of: find.byKey(const ValueKey('tp-app-bar-title')),
      matching: find.text('個人資料'),
    );
    expect(profileTitle, findsOneWidget);
    expect(find.byKey(const ValueKey('app-large-sheet-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-large-sheet-close')), findsNothing);
    final cancelAction = find.descendant(
      of: find.byKey(const ValueKey('app-large-sheet-back')),
      matching: find.byKey(const ValueKey('tp-app-bar-cancel')),
    );
    expect(cancelAction, findsOneWidget);
    expect(tester.getSize(cancelAction).height, greaterThanOrEqualTo(44));
    final titleRect = tester.getRect(profileTitle);
    final screenCenter = tester.getCenter(find.byType(MaterialApp)).dx;
    expect(titleRect.center.dx, closeTo(screenCenter, 1));
    expect(
      find.byKey(const ValueKey('app-large-sheet-drag-indicator')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-sheet-content')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-large-sheet-close')), findsOneWidget);
  });

  testWidgets('帳號子頁鍵盤升起時面板高度不變，欄位與儲存仍在鍵盤上方', (tester) async {
    await pumpAccountEntry(tester);

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-sheet-profile')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('app-large-sheet'));
    final beforeKeyboard = tester.getRect(sheet);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
    await tester.pumpAndSettle();

    expect(tester.getRect(sheet), rectMoreOrLessEquals(beforeKeyboard));
    final field = find.byKey(const ValueKey('profile-display-name'));
    expect(tester.getRect(field).bottom, lessThanOrEqualTo(844 - 300));
    expect(field.hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('profile-save')).hitTestable(),
      findsOneWidget,
    );

    await tester.enterText(field, 'Ray Chiu');
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.text('Ray Chiu'), findsOneWidget);
    expect(tester.getRect(sheet), rectMoreOrLessEquals(beforeKeyboard));
  });

  testWidgets('Account 表單子頁以取消返回，且不重複顯示 Close', (tester) async {
    await pumpAccountEntry(tester);

    await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-sheet-profile')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app-large-sheet-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('tp-app-bar-cancel')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-sheet-close')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('帳號'), findsOneWidget);
  });

  group('個人 hero（#1889）', () {
    final hero = find.byKey(const ValueKey('account-hero'));

    testWidgets('頭像是畫面唯一的實心柔褐，名字在 hero 裡且點了進個人資料，登出維持紅色', (tester) async {
      await pumpAccountScreen(tester);

      expect(
        find.descendant(of: hero, matching: find.text('Ray')),
        findsOneWidget,
      );
      final solids = visibleSolidFills(
        tester,
        AppTheme.light().colorScheme.tintFill,
      );
      expect(solids, hasLength(1));
      expect(
        find.descendant(
          of: find.byElementPredicate((e) => e == solids.single),
          matching: find.text('R'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hero,
          matching: find.byKey(const ValueKey('account-sheet-profile')),
        ),
        findsOneWidget,
      );
      final logout = tester.widget<Text>(find.text('登出'));
      expect(
        logout.style?.color ??
            DefaultTextStyle.of(tester.element(find.text('登出'))).style.color,
        AppTheme.light().colorScheme.error,
      );
    });

    List<String> emailLines(WidgetTester tester) {
      final paragraph = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(of: hero, matching: find.byType(RichText)),
          )
          .singleWhere((p) => p.text.toPlainText().contains('@'));
      final text = paragraph.text.toPlainText();
      final lines = <double, String>{};
      for (var i = 0; i < text.length; i++) {
        if (text[i] == '\n') continue;
        final top = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            )
            .single
            .top;
        lines[top] = '${lines[top] ?? ''}${text[i]}';
      }
      return lines.values.toList();
    }

    for (final (size, scale, email) in [
      (const Size(402, 874), 1.0, 'ray@example.com'),
      (const Size(402, 874), 2.0, 'ray@example.com'),
      (const Size(402, 874), 2.0, 'ray@example.com.tw'),
      (const Size(320, 568), 3.2, 'ray@example.com'),
    ]) {
      testWidgets('$scale 倍字級的 $email 不會只剩一個字母獨自一行', (tester) async {
        await pumpAccountEntry(
          tester,
          size: size,
          textScaler: TextScaler.linear(scale),
          user: UserInfo(
            id: 'user-1',
            email: email,
            emailVerified: true,
            displayName: 'Ray',
          ),
        );
        await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
        await tester.pumpAndSettle();

        final lines = emailLines(tester);
        expect(lines.join(), email);
        if (scale == 1) {
          expect(lines, hasLength(1));
        } else {
          expect(lines, contains('ray'));
          expect(
            lines.map((line) => line.length),
            everyElement(greaterThan(1)),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }

    const joinedUser = UserInfo(
      id: 'user-1',
      email: 'ray@example.com',
      emailVerified: true,
      displayName: 'Ray',
      createdAt: '2024-03-01T08:00:00.000Z',
    );

    final stats = find.descendant(
      of: hero,
      matching: find.byKey(const ValueKey('tp-brand-hero-stats')),
    );

    testWidgets('對齊 Web：名字、email 與行程、旅程、旅伴三格，不顯示加入年份', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpAccountScreen(tester, user: joinedUser);

      expect(
        find.descendant(of: hero, matching: find.text('ray@example.com')),
        findsOneWidget,
      );
      for (final (label, value) in [
        ('行程', '3 個'),
        ('旅程', '10 天'),
        ('旅伴', '4 位'),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('tp-brand-hero-stat-$label')),
            matching: find.text(value),
          ),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('$label $value'), findsOneWidget);
      }
      expect(
        find.descendant(of: hero, matching: find.textContaining('加入')),
        findsNothing,
      );
      semantics.dispose();
    });

    testWidgets('統計載入中：念出載入中，不顯示 0，其他帳號功能照常', (tester) async {
      final semantics = tester.ensureSemantics();
      final pending = Completer<AccountStats>();
      when(
        () => mockAccountRepository.fetchAccountStats(),
      ).thenAnswer((_) => pending.future);
      await pumpAccountScreen(tester, user: joinedUser);

      expect(find.bySemanticsLabel('統計載入中'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^行程 ')), findsNothing);
      expect(
        find.descendant(of: stats, matching: find.text('…')),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: hero, matching: find.textContaining('0')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('settings-appearance')));
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceScreen), findsOneWidget);

      pending.complete(
        const AccountStats(tripCount: 0, totalDays: 0, collaboratorCount: 0),
      );
      Navigator.of(tester.element(find.byType(AppearanceScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('行程 0 個'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('統計讀取失敗：說明並可重試，不顯示 0，設定列還在', (tester) async {
      var attempts = 0;
      when(() => mockAccountRepository.fetchAccountStats()).thenAnswer((
        _,
      ) async {
        attempts++;
        if (attempts == 1) throw Exception('offline');
        return const AccountStats(
          tripCount: 3,
          totalDays: 10,
          collaboratorCount: 4,
        );
      });
      await pumpAccountScreen(tester, user: joinedUser);

      expect(find.text('無法載入統計'), findsOneWidget);
      expect(stats, findsNothing);
      expect(
        find.descendant(of: hero, matching: find.textContaining('0')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('settings-sessions')), findsOneWidget);
      expect(find.text('登出'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('account-stats-retry')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('無法載入統計'), findsNothing);
      expect(find.text('10 天'), findsOneWidget);
    });

    testWidgets('最大字級時三格上下排，文字都在格子內', (tester) async {
      when(() => mockAccountRepository.fetchAccountStats()).thenAnswer(
        (_) async => const AccountStats(
          tripCount: 128,
          totalDays: 1024,
          collaboratorCount: 256,
        ),
      );
      await pumpAccountEntry(
        tester,
        size: const Size(320, 568),
        textScaler: const TextScaler.linear(3.2),
      );
      await tester.tap(find.byKey(const ValueKey('account-avatar-button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final cells = [
        for (final label in ['行程', '旅程', '旅伴'])
          tester.getRect(find.byKey(ValueKey('tp-brand-hero-stat-$label'))),
      ];
      expect(cells[1].top, greaterThanOrEqualTo(cells[0].bottom));
      expect(cells[2].top, greaterThanOrEqualTo(cells[1].bottom));
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: stats, matching: find.byType(RichText)),
      )) {
        expect(paragraph.didExceedMaxLines, isFalse);
        final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
        expect(
          cells.any(
            (cell) => cell.contains(rect.topLeft) && rect.right <= cell.right,
          ),
          isTrue,
          reason: paragraph.text.toPlainText(),
        );
      }
    });
  });

  testWidgets('Account root 顯示 displayName 與 avatar 首字母', (tester) async {
    await pumpAccountScreen(tester);

    expect(find.text('Ray'), findsOneWidget);
    expect(find.text('R'), findsOneWidget); // avatar 首字母大寫
  });

  testWidgets('無 displayName 時顯示 email local part 與其首字母大寫', (tester) async {
    const userWithoutName = UserInfo(
      id: 'user-2',
      email: 'ray@example.com',
      emailVerified: true,
    );
    await pumpAccountScreen(tester, user: userWithoutName);

    expect(find.text('ray'), findsOneWidget);
    expect(find.text('R'), findsOneWidget);
  });

  testWidgets('帳號偏好顯示目前外觀並可進入外觀頁', (tester) async {
    await pumpAccountScreen(tester);

    final appearance = find.byKey(const ValueKey('settings-appearance'));
    expect(appearance, findsOneWidget);
    final appearanceRow = tester.widget<TpSettingsRow>(appearance);
    expect(appearanceRow.value, '跟隨系統');
    expect(appearanceRow.onTap, isNotNull);
    expect(find.byKey(const ValueKey('settings-sessions')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-connected-apps')), findsNothing);
    expect(find.byKey(const ValueKey('settings-access-tokens')), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-developer-apps')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-notifications')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-privacy-policy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-delete-account')),
      findsOneWidget,
    );
    expect(find.text('通知'), findsOneWidget);

    expect(find.byType(TpSettingsGroup), findsNWidgets(4));
    final notificationsTile = tester.widget<TpSettingsRow>(
      find.byKey(const ValueKey('settings-notifications')),
    );
    expect(notificationsTile.onTap, isNotNull);

    await tester.tap(appearance);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('appearance-page')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('theme-dark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TpSettingsRow>(
            find.byKey(const ValueKey('settings-appearance')),
          )
          .value,
      '深色',
    );
  });

  testWidgets('刪除帳號顯示影響數字並要求密碼，錯誤時保留對話框', (tester) async {
    when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenAnswer(
      (_) async => const AccountDeletionPreview(
        hasPassword: true,
        tripsOwned: 3,
        collaboratorsAffected: 5,
      ),
    );
    when(
      () => mockAuthRepository.deleteAccount(password: any(named: 'password')),
    ).thenThrow(
      const ApiError(
        status: 401,
        code: 'ACCOUNT_DELETE_PASSWORD_INVALID',
        message: 'invalid',
      ),
    );
    await pumpAccountScreen(tester);

    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.ensureVisible(deleteRow);
    await tester.tap(deleteRow);
    await tester.pumpAndSettle();

    expect(find.textContaining('3 個行程'), findsOneWidget);
    expect(find.textContaining('5 位共編者'), findsOneWidget);
    expect(find.text('此操作無法復原。'), findsNothing);
    expect(find.textContaining('此操作無法復原'), findsOneWidget);
    expect(find.text('目前密碼（重新驗證）'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('delete-account-dialog')),
        matching: find.byType(CupertinoTextField),
      ),
      findsOneWidget,
    );
    final confirmButton = find.byKey(
      const ValueKey('delete-account-confirm-button'),
    );
    final confirmAction = tester.widget<CupertinoDialogAction>(confirmButton);
    expect(confirmAction.isDestructiveAction, isTrue);
    expect(confirmAction.onPressed, isNull);
    expect(
      tester
          .widget<CupertinoTextField>(
            find.byKey(const ValueKey('delete-account-confirmation-field')),
          )
          .autofillHints,
      contains(AutofillHints.password),
    );

    await tester.enterText(
      find.byKey(const ValueKey('delete-account-confirmation-field')),
      'wrong-password',
    );
    await tester.pump();
    await tester.tap(confirmButton);
    await tester.pumpAndSettle();

    verify(
      () => mockAuthRepository.deleteAccount(password: 'wrong-password'),
    ).called(1);
    expect(find.text('密碼不正確，請重新輸入'), findsOneWidget);
    final errorText = tester.widget<Text>(find.text('密碼不正確，請重新輸入'));
    expect(
      errorText.style?.color,
      Theme.of(tester.element(find.text('密碼不正確，請重新輸入'))).colorScheme.onSurface,
      reason: '錯誤文字用 onSurface 才能達 4.5:1，不用紅字',
    );
    expect(find.byKey(const ValueKey('delete-account-dialog')), findsOneWidget);
  });

  testWidgets('刪除預覽遇到伺服器錯誤：不說網路問題，也不外洩 detail', (tester) async {
    when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenThrow(
      const ApiError(
        status: 500,
        code: 'INTERNAL',
        message: 'internal',
        detail: 'D1_ERROR: boom',
      ),
    );
    await pumpAccountScreen(tester);

    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.ensureVisible(deleteRow);
    await tester.tap(deleteRow);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('D1_ERROR'), findsNothing);
    expect(find.textContaining('網路'), findsNothing);
    expect(find.text('無法載入刪除資訊'), findsOneWidget);
  });

  testWidgets('刪除預覽斷線：提示檢查網路', (tester) async {
    when(
      () => mockAuthRepository.fetchAccountDeletionPreview(),
    ).thenThrow(Exception('offline'));
    await pumpAccountScreen(tester);

    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.ensureVisible(deleteRow);
    await tester.tap(deleteRow);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('網路'), findsOneWidget);
  });

  testWidgets('沒有密碼的帳號：拒絕刪除，不送任何刪除要求', (tester) async {
    when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenAnswer(
      (_) async => const AccountDeletionPreview(
        hasPassword: false,
        tripsOwned: 0,
        collaboratorsAffected: 0,
      ),
    );
    when(
      () => mockAuthRepository.deleteAccount(password: any(named: 'password')),
    ).thenAnswer((_) async {});
    await pumpAccountScreen(tester);

    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.ensureVisible(deleteRow);
    await tester.tap(deleteRow);
    await tester.pumpAndSettle();

    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.text('需要重新驗證才能刪除'), findsOneWidget);
    expect(find.textContaining('目前無法在 App 內安全地重新驗證'), findsOneWidget);
    expect(find.text('查看安全刪除方式'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('delete-account-confirmation-field')),
      findsNothing,
    );
    verifyNever(
      () => mockAuthRepository.deleteAccount(password: any(named: 'password')),
    );
  });

  testWidgets('點登出 row 出現確認對話框，確認後呼叫 logout', (tester) async {
    await pumpAccountScreen(tester);

    await tester.tap(find.text('登出'));
    await tester.pumpAndSettle();

    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.text('確定要登出嗎？'), findsOneWidget);

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();

    expect(oauthRepo.revoked, ['RT']);
    expect(await tokenStore.read(), isNull);
    expect(find.byType(TpAlertDialog), findsNothing);
  });

  testWidgets('登出是動作列不是導航，不畫向右 chevron（A25 同型）', (tester) async {
    await pumpAccountScreen(tester);

    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('登出'),
          matching: find.byType(TpSettingsRow),
        ),
        matching: find.byIcon(CupertinoIcons.chevron_forward),
      ),
      findsNothing,
    );
  });

  testWidgets('登出對話框按取消不呼叫 logout', (tester) async {
    await pumpAccountScreen(tester);

    await tester.tap(find.text('登出'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(oauthRepo.revoked, isEmpty);
    expect(await tokenStore.read(), isNotNull);
    expect(find.byType(TpAlertDialog), findsNothing);
    // 取消後仍停留在帳號頁。
    expect(find.text('Ray'), findsOneWidget);
  });
  group('變更密碼入口：只有有 local 密碼的帳號才顯示', () {
    const rowKey = ValueKey('settings-change-password');

    testWidgets('有密碼：顯示並可點擊', (tester) async {
      when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenAnswer(
        (_) async => const AccountDeletionPreview(
          hasPassword: true,
          tripsOwned: 0,
          collaboratorsAffected: 0,
        ),
      );
      await pumpAccountScreen(tester);

      expect(find.byKey(rowKey), findsOneWidget);
      expect(tester.widget<TpSettingsRow>(find.byKey(rowKey)).onTap, isNotNull);
    });

    testWidgets('沒有密碼：不顯示', (tester) async {
      when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenAnswer(
        (_) async => const AccountDeletionPreview(
          hasPassword: false,
          tripsOwned: 0,
          collaboratorsAffected: 0,
        ),
      );
      await pumpAccountScreen(tester);

      expect(find.byKey(rowKey), findsNothing);
      expect(find.byKey(const ValueKey('settings-sessions')), findsOneWidget);
    });

    testWidgets('取不到預覽：不顯示，其餘設定列不受影響', (tester) async {
      when(
        () => mockAuthRepository.fetchAccountDeletionPreview(),
      ).thenThrow(const ApiError(status: 500, code: 'X', message: 'x'));
      await pumpAccountScreen(tester);

      expect(find.byKey(rowKey), findsNothing);
      expect(find.byKey(const ValueKey('settings-sessions')), findsOneWidget);
    });
  });

  testWidgets('設定頁沒有 AI 與資料列', (tester) async {
    await pumpAccountScreen(tester);
    expect(find.byKey(const ValueKey('settings-ai-data')), findsNothing);
    expect(find.text('AI 與資料'), findsNothing);
  });

  testWidgets('點隱私權政策：外開網址帶 App 當下的 theme', (tester) async {
    final launched = _captureLaunches(tester);
    await pumpAccountScreen(tester, webTheme: 'dark');

    final row = find.text('隱私權政策');
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(launched, hasLength(1));
    final uri = Uri.parse(launched.single);
    expect(uri.path, '/privacy');
    expect(uri.queryParameters['theme'], 'dark');
  });

  testWidgets('查看安全刪除方式：外開網址帶 App 當下的 theme 與錨點', (tester) async {
    final launched = _captureLaunches(tester);
    when(() => mockAuthRepository.fetchAccountDeletionPreview()).thenAnswer(
      (_) async => const AccountDeletionPreview(
        hasPassword: false,
        tripsOwned: 0,
        collaboratorsAffected: 0,
      ),
    );
    await pumpAccountScreen(tester, webTheme: 'light');

    final deleteRow = find.byKey(const ValueKey('settings-delete-account'));
    await tester.ensureVisible(deleteRow);
    await tester.tap(deleteRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看安全刪除方式'));
    await tester.pumpAndSettle();

    expect(launched, hasLength(1));
    final uri = Uri.parse(launched.single);
    expect(uri.queryParameters['theme'], 'light');
    expect(uri.fragment, 'delete-account');
  });

  test('webThemeProvider 沒被 main 注入時要大聲失敗，不能悄悄回 light', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(() => container.read(webThemeProvider)(), throwsStateError);
  });
}
