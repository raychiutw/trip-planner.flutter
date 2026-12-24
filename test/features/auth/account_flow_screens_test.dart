import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/auth/account_flow_screens.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_button.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository mockAuthRepository;

  setUp(() {
    mockAuthRepository = MockAuthRepository();
  });

  Future<GoRouter> pumpAuthRoutes(
    WidgetTester tester, {
    required String initialLocation,
  }) async {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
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
            token: state.uri.queryParameters['token'] ?? '',
          ),
        ),
        GoRoute(
          path: '/auth/verify-email',
          builder: (context, state) => VerifyEmailScreen(
            token: state.uri.queryParameters['token'] ?? '',
          ),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) =>
              const Scaffold(body: Text('login-destination')),
        ),
        GoRoute(
          path: '/invite',
          builder: (context, state) => Scaffold(
            body: Text(
              'invite-destination:${state.uri.queryParameters['token']}',
            ),
          ),
        ),
        GoRoute(
          path: '/home',
          builder: (context, state) =>
              const Scaffold(body: Text('home-destination')),
        ),
        GoRoute(
          path: '/trips',
          builder: (context, state) => Scaffold(
            body: Text('trips:${state.uri.queryParameters['selected'] ?? ''}'),
          ),
        ),
      ],
    );

    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockAuthRepository),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('Auth 卡片品牌標題是 VoiceOver header', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    expect(
      tester
          .getSemantics(find.text('Tripline'))
          .getSemanticsData()
          .flagsCollection
          .isHeader,
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('未勾同意的提示字左緣與欄位內文對齊（同共編頁的驗證方式）', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    final fieldText = tester.getTopLeft(
      find.descendant(
        of: find.byKey(const ValueKey('signup-email-field')),
        matching: find.byType(EditableText),
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('signup-consent-hint'))).dx,
      closeTo(fieldText.dx, 2),
    );
  });

  testWidgets('註冊欄位提供同組姓名、Email 與新密碼 AutoFill 語意', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    final groups = <AutofillGroupState?>[];
    for (final (key, hint) in [
      ('signup-email-field', AutofillHints.email),
      ('signup-display-name-field', AutofillHints.name),
      ('signup-password-field', AutofillHints.newPassword),
    ]) {
      final field = find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).autofillHints, contains(hint));
      groups.add(AutofillGroup.maybeOf(tester.element(field)));
    }
    expect(groups.first, isNotNull);
    expect(groups.every((group) => identical(group, groups.first)), isTrue);

    final password = find.descendant(
      of: find.byKey(const ValueKey('signup-password-field')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(password).autocorrect, isFalse);
    await tester.tap(
      find.byKey(const ValueKey('signup-password-visibility-toggle')),
    );
    await tester.pump();
    expect(tester.widget<TextField>(password).autocorrect, isFalse);
    expect(
      tester.widget<TextField>(password).autofillHints,
      contains(AutofillHints.newPassword),
    );
  });

  testWidgets('離開未完成的註冊時不儲存 AutoFill 憑證', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'unfinished-password',
    );
    tester.testTextInput.log.clear();

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();

    expect(find.text('login-destination'), findsOneWidget);
    final finishes = tester.testTextInput.log.where(
      (call) => call.method == 'TextInput.finishAutofillContext',
    );
    expect(finishes, isNotEmpty);
    expect(finishes.every((call) => call.arguments == false), isTrue);
  });

  testWidgets('註冊會帶 invitation token 並導向驗證信等待頁', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenAnswer(
      (_) async => const SignupResult(
        userId: 'user-1',
        email: 'ray@example.com',
        requiresVerification: true,
      ),
    );
    when(
      () => mockAuthRepository.sendVerificationEmail(any()),
    ).thenAnswer((_) async => 'sent');
    await pumpAuthRoutes(tester, initialLocation: '/signup?invitation=inv-1');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      ' ray@example.com ',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-display-name-field')),
      'Ray',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    tester.testTextInput.log.clear();
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    verify(
      () => mockAuthRepository.signup(
        email: 'ray@example.com',
        password: 'password123',
        privacyConsent: true,
        displayName: 'Ray',
        invitationToken: 'inv-1',
      ),
    ).called(1);
    verify(
      () => mockAuthRepository.sendVerificationEmail('ray@example.com'),
    ).called(1);
    expect(find.byKey(const ValueKey('verify-pending-page')), findsOneWidget);
    expect(find.text('ray@example.com'), findsOneWidget);
    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      hasLength(1),
    );
  });

  for (final waitForEmail in [false, true]) {
    testWidgets('註冊送出後離頁，晚到成功不保存新表單或改變目的地：寄信等待=$waitForEmail', (tester) async {
      final pending = Completer<SignupResult>();
      final sending = Completer<String?>();
      const result = SignupResult(
        userId: 'user-1',
        email: 'ray@example.com',
        requiresVerification: true,
      );
      when(
        () => mockAuthRepository.signup(
          email: any(named: 'email'),
          password: any(named: 'password'),
          privacyConsent: any(named: 'privacyConsent'),
          displayName: any(named: 'displayName'),
          invitationToken: any(named: 'invitationToken'),
        ),
      ).thenAnswer((_) => waitForEmail ? Future.value(result) : pending.future);
      when(
        () => mockAuthRepository.sendVerificationEmail(any()),
      ).thenAnswer((_) => sending.future);
      final router = await pumpAuthRoutes(tester, initialLocation: '/signup');
      await tester.enterText(
        find.byKey(const ValueKey('signup-email-field')),
        'ray@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')),
        'password123',
      );
      await tester.tap(
        find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
      );
      await tester.pump(); // 勾選後建立鈕才啟用
      await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
      await tester.pump();
      router.go('/auth/password/reset?token=new-token');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final newField = find.byKey(const ValueKey('reset-password-field'));
      expect(newField, findsOneWidget);
      await tester.enterText(newField, 'new-password');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: newField,
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      tester.testTextInput.log.clear();

      if (waitForEmail) {
        sending.complete('sent');
      } else {
        pending.complete(result);
      }
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/auth/password/reset',
      );
      expect(newField, findsOneWidget);
      expect(find.text('new-password'), findsOneWidget);
      expect(
        tester.testTextInput.log.where(
          (call) =>
              call.method == 'TextInput.finishAutofillContext' &&
              call.arguments == true,
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('帳號建立成功立即保存 AutoFill，不等待驗證信寄送', (tester) async {
    final sending = Completer<String?>();
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenAnswer(
      (_) async => const SignupResult(
        userId: 'user-1',
        email: 'ray@example.com',
        requiresVerification: true,
      ),
    );
    when(
      () => mockAuthRepository.sendVerificationEmail(any()),
    ).thenAnswer((_) => sending.future);
    await pumpAuthRoutes(tester, initialLocation: '/signup');
    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'ray@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    tester.testTextInput.log.clear();
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pump();

    verify(
      () => mockAuthRepository.sendVerificationEmail('ray@example.com'),
    ).called(1);
    expect(sending.isCompleted, isFalse);
    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      hasLength(1),
    );
    sending.complete('sent');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('verify-pending-page')), findsOneWidget);
    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      hasLength(1),
    );
  });

  testWidgets('Auth 流程上一頁用 ‹、信件連結開啟的頁面用 ✕，且不顯示 Account', (tester) async {
    for (final (location, title, leading) in [
      ('/signup', '建立帳號', 'tp-app-bar-back'),
      (
        '/signup/check-email?email=traveler%40example.com',
        '查看你的信箱',
        'tp-app-bar-back',
      ),
      ('/login/forgot', '重設密碼', 'tp-app-bar-back'),
      ('/auth/password/reset?token=reset-token', '設定新密碼', 'tp-app-bar-close'),
      ('/auth/verify-email?token=verify-token', '確認信箱驗證', 'tp-app-bar-close'),
    ]) {
      await pumpAuthRoutes(tester, initialLocation: location);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tp-app-bar-title')),
          matching: find.text(title),
        ),
        findsOneWidget,
        reason: location,
      );
      expect(find.byKey(ValueKey(leading)), findsOneWidget, reason: location);
      expect(
        find.byKey(const ValueKey('account-avatar-button')),
        findsNothing,
        reason: location,
      );
    }
  });

  testWidgets('Auth 主要動作是頁面內的整寬按鈕，不在標題列', (tester) async {
    for (final (location, actionKey) in [
      ('/signup', 'signup-submit-button'),
      (
        '/signup/check-email?email=traveler%40example.com',
        'verify-pending-resend-button',
      ),
      ('/login/forgot', 'forgot-password-submit-button'),
      (
        '/auth/password/reset?token=reset-token',
        'reset-password-submit-button',
      ),
      ('/auth/verify-email?token=verify-token', 'verify-email-confirm-button'),
    ]) {
      await pumpAuthRoutes(tester, initialLocation: location);

      expect(
        find.descendant(
          of: find.byType(TpAppBar),
          matching: find.byKey(ValueKey(actionKey)),
        ),
        findsNothing,
        reason: location,
      );
      expect(
        tester.widget<TpButton>(find.byKey(ValueKey(actionKey))).size,
        TpButtonSize.wide,
        reason: location,
      );
    }
  });

  testWidgets('Auth Header 返回會回到既有 Login 入口', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();

    expect(find.text('login-destination'), findsOneWidget);
  });

  testWidgets('帶邀請的 Signup 返回會回到邀請頁而非 Login', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup?invitation=tok-1');

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();

    expect(find.text('invite-destination:tok-1'), findsOneWidget);
    expect(find.text('login-destination'), findsNothing);
  });

  testWidgets('Signup 返回優先 pop 既有 route stack', (tester) async {
    final router = await pumpAuthRoutes(tester, initialLocation: '/home');
    unawaited(router.push('/signup'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
    await tester.pumpAndSettle();

    expect(find.text('home-destination'), findsOneWidget);
    expect(find.text('login-destination'), findsNothing);
  });

  testWidgets('Auth 表單在 320pt Accessibility Size 可捲動完成', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await pumpAuthRoutes(tester, initialLocation: '/signup');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('tp-app-bar-back'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('註冊 submitting 時防止重複送出', (tester) async {
    final pending = Completer<SignupResult>();
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenAnswer((_) => pending.future);
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    final submit = find.byKey(const ValueKey('signup-submit-button'));
    await tester.tap(submit);
    await tester.tap(submit);

    verify(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).called(1);

    pending.complete(
      const SignupResult(
        userId: 'user-1',
        email: 'traveler@example.com',
        requiresVerification: true,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('註冊密碼有持續規則說明與顯示切換', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    expect(find.text('至少 8 個字元'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('signup-privacy-policy-link')),
      findsOneWidget,
    );
    final fieldFinder = find.byKey(const ValueKey('signup-password-field'));
    TextField textField() => tester.widget<TextField>(
      find.descendant(of: fieldFinder, matching: find.byType(TextField)),
    );
    expect(textField().obscureText, isTrue);

    await tester.tap(
      find.byKey(const ValueKey('signup-password-visibility-toggle')),
    );
    await tester.pump();

    expect(textField().obscureText, isFalse);
  });

  testWidgets('未勾同意時建立鈕停用並顯示說明，勾選後啟用（HIG F5，與 web 對齊）', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');
    final submit = find.byKey(const ValueKey('signup-submit-button'));
    VoidCallback? onPressed() => tester.widget<TpButton>(submit).onPressed;

    // 空表單、未勾同意：不可按，並說明為什麼
    expect(onPressed(), isNull);
    expect(find.byKey(const ValueKey('signup-consent-hint')), findsOneWidget);

    // 只填欄位、仍未勾同意：還是不可按
    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.pump();
    expect(onPressed(), isNull);

    // 勾選後啟用、說明消失
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump();
    expect(onPressed(), isNotNull);
    expect(find.byKey(const ValueKey('signup-consent-hint')), findsNothing);
  });

  testWidgets('未同意個資條款不呼叫建立帳號', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    // 建立鈕停用，點了也不會送出；說明文字取代原本送出後才出現的錯誤。
    await tester.tap(
      find.byKey(const ValueKey('signup-submit-button')),
      warnIfMissed: false,
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('signup-consent-hint')), findsOneWidget);
    verifyNever(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    );
  });

  testWidgets('建立帳號失敗後保留個資條款同意狀態', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenThrow(Exception('network'));
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-display-name-field')),
      '旅人',
    );
    final consent = find.byKey(
      const ValueKey('signup-privacy-consent-checkbox'),
    );
    await tester.tap(consent);
    await tester.pump(); // 勾選後建立鈕才啟用
    tester.testTextInput.log.clear();
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    expect(tester.widget<CheckboxListTile>(consent).value, isTrue);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('signup-email-field')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      'traveler@example.com',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('signup-password-field')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      'password123',
    );
    expect(find.text('旅人'), findsOneWidget);
    expect(
      tester.testTextInput.log.where(
        (call) => call.method == 'TextInput.finishAutofillContext',
      ),
      isEmpty,
    );
    final error = find.byKey(const ValueKey('signup-error-banner'));
    expect(error, findsOneWidget);
    expect(
      tester
          .getSemantics(error)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  });

  testWidgets('後端拒絕個資同意時在勾選框旁顯示錯誤', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenThrow(
      const ApiError(
        status: 400,
        code: 'SIGNUP_CONSENT_REQUIRED',
        message: 'consent required',
      ),
    );
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('請先閱讀並同意個資條款'), findsOneWidget);
    expect(find.byKey(const ValueKey('signup-error-banner')), findsNothing);
  });

  testWidgets('後端拒絕 email 時在 email 欄位顯示 inline 錯誤', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenThrow(
      const ApiError(
        status: 400,
        code: 'SIGNUP_INVALID_EMAIL',
        message: 'invalid email',
      ),
    );
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'invalid@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('電子郵件格式無效'), findsOneWidget);
    expect(find.byKey(const ValueKey('signup-error-banner')), findsNothing);
  });

  testWidgets('註冊限流提示 Retry-After 秒數', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenThrow(
      const ApiError(
        status: 429,
        code: 'SIGNUP_RATE_LIMITED',
        message: 'too many requests',
        retryAfterSeconds: 42,
      ),
    );
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('註冊請求過多，請在 42 秒後再試'), findsOneWidget);
    expect(find.byKey(const ValueKey('signup-error-banner')), findsOneWidget);
  });

  testWidgets('註冊若已加入行程會導向行程清單 selected trip', (tester) async {
    when(
      () => mockAuthRepository.signup(
        email: any(named: 'email'),
        password: any(named: 'password'),
        privacyConsent: any(named: 'privacyConsent'),
        displayName: any(named: 'displayName'),
        invitationToken: any(named: 'invitationToken'),
      ),
    ).thenAnswer(
      (_) async => const SignupResult(
        userId: 'user-1',
        email: 'traveler@example.com',
        requiresVerification: false,
        joinedTrip: SignupJoinedTrip(id: 'trip-1', title: '沖繩'),
      ),
    );
    when(
      () => mockAuthRepository.sendVerificationEmail(any()),
    ).thenAnswer((_) async => null);
    await pumpAuthRoutes(tester, initialLocation: '/signup');

    await tester.enterText(
      find.byKey(const ValueKey('signup-email-field')),
      'traveler@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('signup-password-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('signup-privacy-consent-checkbox')),
    );
    await tester.pump(); // 勾選後建立鈕才啟用
    await tester.tap(find.byKey(const ValueKey('signup-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('trips:trip-1'), findsOneWidget);
  });

  testWidgets('驗證信等待頁可重寄驗證信', (tester) async {
    when(
      () => mockAuthRepository.sendVerificationEmail(any()),
    ).thenAnswer((_) async => '驗證信已重新寄出');
    await pumpAuthRoutes(
      tester,
      initialLocation: '/signup/check-email?email=traveler@example.com',
    );

    await tester.tap(
      find.byKey(const ValueKey('verify-pending-resend-button')),
    );
    await tester.pumpAndSettle();

    verify(
      () => mockAuthRepository.sendVerificationEmail('traveler@example.com'),
    ).called(1);
    expect(
      find.byKey(const ValueKey('verify-pending-message')),
      findsOneWidget,
    );
    expect(find.text('驗證信已重新寄出'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('verify-pending-message')))
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  });

  testWidgets('驗證信等待頁缺少或留白 Email 時仍可返回登入', (tester) async {
    final router = await pumpAuthRoutes(
      tester,
      initialLocation: '/signup/check-email',
    );

    for (final location in [
      '/signup/check-email',
      '/signup/check-email?email=%20%20',
    ]) {
      router.go(location);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('verify-pending-page')), findsOneWidget);
      expect(
        tester
            .widget<TpButton>(
              find.byKey(const ValueKey('verify-pending-resend-button')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.byKey(const ValueKey('verify-pending-resend-button')),
      );
      await tester.pump();
      verifyNever(() => mockAuthRepository.sendVerificationEmail(any()));

      await tester.tap(find.text('回登入'));
      await tester.pumpAndSettle();
      expect(find.text('login-destination'), findsOneWidget);
    }
  });

  testWidgets('驗證信重寄限流後保留易懂訊息，仍可重試並返回登入', (tester) async {
    var attempts = 0;
    when(() => mockAuthRepository.sendVerificationEmail(any())).thenAnswer((
      _,
    ) async {
      attempts++;
      if (attempts == 1) {
        throw const ApiError(
          status: 429,
          code: 'VERIFY_EMAIL_RATE_LIMITED',
          message: 'too many requests',
        );
      }
      return '驗證信已重新寄出';
    });
    await pumpAuthRoutes(
      tester,
      initialLocation: '/signup/check-email?email=traveler@example.com',
    );

    final resend = find.byKey(const ValueKey('verify-pending-resend-button'));
    await tester.tap(resend);
    await tester.pumpAndSettle();

    expect(find.text('驗證信請求過多，請稍後再試'), findsOneWidget);
    expect(find.text('too many requests'), findsNothing);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('verify-pending-message')))
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('驗證信請求過多，請稍後再試'), findsOneWidget);

    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(find.text('驗證信已重新寄出'), findsOneWidget);
    verify(
      () => mockAuthRepository.sendVerificationEmail('traveler@example.com'),
    ).called(2);

    await tester.tap(find.text('回登入'));
    await tester.pumpAndSettle();
    expect(find.text('login-destination'), findsOneWidget);
  });

  testWidgets('重寄驗證信時防止重複送出', (tester) async {
    final pending = Completer<String?>();
    when(
      () => mockAuthRepository.sendVerificationEmail(any()),
    ).thenAnswer((_) => pending.future);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/signup/check-email?email=traveler@example.com',
    );

    final submit = find.byKey(const ValueKey('verify-pending-resend-button'));
    await tester.tap(submit);
    await tester.tap(submit);

    verify(
      () => mockAuthRepository.sendVerificationEmail('traveler@example.com'),
    ).called(1);

    pending.complete('驗證信已重新寄出');
    await tester.pumpAndSettle();
  });

  testWidgets('忘記密碼提供系統 email AutoFill 並停用文字修正', (tester) async {
    await pumpAuthRoutes(tester, initialLocation: '/login/forgot');
    await tester.showKeyboard(
      find.byKey(const ValueKey('forgot-password-email-field')),
    );

    final configuration = tester.testTextInput.setClientArgs!;
    expect(configuration['inputType'], TextInputType.emailAddress.toJson());
    expect(configuration['autocorrect'], isFalse);
    expect(configuration['enableSuggestions'], isFalse);
    expect(configuration['textCapitalization'], 'TextCapitalization.none');
    expect(
      (configuration['autofill'] as Map<String, dynamic>)['hints'],
      contains('email'),
    );
  });

  testWidgets('忘記密碼會送出 reset request 並顯示成功狀態', (tester) async {
    when(
      () => mockAuthRepository.requestPasswordReset(any()),
    ).thenAnswer((_) async => null);
    await pumpAuthRoutes(tester, initialLocation: '/login/forgot');

    await tester.enterText(
      find.byKey(const ValueKey('forgot-password-email-field')),
      'traveler@example.com',
    );
    await tester.tap(
      find.byKey(const ValueKey('forgot-password-submit-button')),
    );
    await tester.pumpAndSettle();

    verify(
      () => mockAuthRepository.requestPasswordReset('traveler@example.com'),
    ).called(1);
    expect(
      find.byKey(const ValueKey('forgot-password-success')),
      findsOneWidget,
    );
  });

  testWidgets('忘記密碼成功後在 320pt 最大字級可回讀 email 並回登入', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    when(
      () => mockAuthRepository.requestPasswordReset(any()),
    ).thenAnswer((_) async => null);
    await pumpAuthRoutes(tester, initialLocation: '/login/forgot');

    final email = find.byKey(const ValueKey('forgot-password-email-field'));
    await tester.ensureVisible(email);
    await tester.enterText(email, ' traveler@example.com ');
    await tester.tap(
      find.byKey(const ValueKey('forgot-password-submit-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('若 traveler@example.com 已註冊，重設連結已寄出'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final login = find.widgetWithText(FilledButton, '回登入');
    await tester.scrollUntilVisible(
      login,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(login);
    await tester.pumpAndSettle();

    expect(find.text('login-destination'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('忘記密碼 submitting 時防止重複送出', (tester) async {
    final pending = Completer<String?>();
    when(
      () => mockAuthRepository.requestPasswordReset(any()),
    ).thenAnswer((_) => pending.future);
    await pumpAuthRoutes(tester, initialLocation: '/login/forgot');

    await tester.enterText(
      find.byKey(const ValueKey('forgot-password-email-field')),
      'traveler@example.com',
    );
    final submit = find.byKey(const ValueKey('forgot-password-submit-button'));
    await tester.tap(submit);
    await tester.tap(submit);

    verify(
      () => mockAuthRepository.requestPasswordReset('traveler@example.com'),
    ).called(1);

    // 送出中改 readOnly 而非 disabled：欄位不失焦，鍵盤才不會收起又彈出
    await tester.pump();
    final inner = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('forgot-password-email-field')),
        matching: find.byType(TextField),
      ),
    );
    expect(inner.readOnly, isTrue);
    expect(inner.enabled, isTrue);

    pending.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('忘記密碼失敗時保留 Email 並顯示持續錯誤', (tester) async {
    when(
      () => mockAuthRepository.requestPasswordReset(any()),
    ).thenThrow(Exception('offline'));
    await pumpAuthRoutes(tester, initialLocation: '/login/forgot');

    await tester.enterText(
      find.byKey(const ValueKey('forgot-password-email-field')),
      'traveler@example.com',
    );
    await tester.tap(
      find.byKey(const ValueKey('forgot-password-submit-button')),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('forgot-password-email-field')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      'traveler@example.com',
    );
    final error = find.byKey(const ValueKey('forgot-password-error'));
    expect(error, findsOneWidget);
    expect(
      tester
          .getSemantics(error)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  });

  testWidgets('重設密碼與確認欄位共用新密碼 AutoFill 且取消不保存', (tester) async {
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/password/reset?token=reset-token',
    );
    final groups = <AutofillGroupState?>[];
    for (final key in [
      'reset-password-field',
      'reset-password-confirm-field',
    ]) {
      final field = find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(field).autofillHints,
        contains(AutofillHints.newPassword),
      );
      expect(tester.widget<TextField>(field).autocorrect, isFalse);
      groups.add(AutofillGroup.maybeOf(tester.element(field)));
      await tester.enterText(find.byKey(ValueKey(key)), 'password123');
    }
    expect(groups.first, isNotNull);
    expect(identical(groups.first, groups.last), isTrue);
    tester.testTextInput.log.clear();
    await tester.tap(find.byKey(const ValueKey('tp-app-bar-close')));
    await tester.pumpAndSettle();
    expect(find.text('login-destination'), findsOneWidget);
    final finishes = tester.testTextInput.log.where(
      (call) => call.method == 'TextInput.finishAutofillContext',
    );
    expect(finishes, isNotEmpty);
    expect(finishes.every((call) => call.arguments == false), isTrue);
  });

  for (final (code, message) in [
    ('RESET_TOKEN_INVALID', '重設連結無效或已過期'),
    ('RESET_TOKEN_MISSING', '重設連結不完整，請重新申請'),
  ]) {
    testWidgets('$code 保留輸入並可重新申請，不重送也不返回失效頁', (tester) async {
      when(
        () => mockAuthRepository.resetPassword(
          token: any(named: 'token'),
          password: any(named: 'password'),
        ),
      ).thenThrow(ApiError(status: 400, code: code, message: 'invalid token'));
      await pumpAuthRoutes(
        tester,
        initialLocation: '/auth/password/reset?token=expired-token',
      );
      for (final key in [
        'reset-password-field',
        'reset-password-confirm-field',
      ]) {
        await tester.enterText(find.byKey(ValueKey(key)), 'password123');
      }
      tester.testTextInput.log.clear();
      await tester.tap(
        find.byKey(const ValueKey('reset-password-submit-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      for (final key in [
        'reset-password-field',
        'reset-password-confirm-field',
      ]) {
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(ValueKey(key)),
                  matching: find.byType(TextField),
                ),
              )
              .controller
              ?.text,
          'password123',
        );
      }
      final retry = find.text('重新申請');
      expect(retry, findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('forgot-password-email-field')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('tp-app-bar-back')));
      await tester.pumpAndSettle();
      expect(find.text('login-destination'), findsOneWidget);
      expect(find.byKey(const ValueKey('reset-password-field')), findsNothing);
      verify(
        () => mockAuthRepository.resetPassword(
          token: 'expired-token',
          password: 'password123',
        ),
      ).called(1);
      verifyNever(() => mockAuthRepository.requestPasswordReset(any()));
      expect(
        tester.testTextInput.log.where(
          (call) =>
              call.method == 'TextInput.finishAutofillContext' &&
              call.arguments == true,
        ),
        isEmpty,
      );
    });
  }

  for (final error in <Exception>[
    Exception('RESET_TOKEN_INVALID'),
    const ApiError(status: 500, code: 'INTERNAL_ERROR', message: '重設連結無效或已過期'),
  ]) {
    testWidgets('一般錯誤不誤判 token 失效並保留輸入供手動重試：$error', (tester) async {
      when(
        () => mockAuthRepository.resetPassword(
          token: any(named: 'token'),
          password: any(named: 'password'),
        ),
      ).thenThrow(error);
      await pumpAuthRoutes(
        tester,
        initialLocation: '/auth/password/reset?token=reset-token',
      );
      for (final key in [
        'reset-password-field',
        'reset-password-confirm-field',
      ]) {
        await tester.enterText(find.byKey(ValueKey(key)), 'password123');
      }
      tester.testTextInput.log.clear();
      await tester.tap(
        find.byKey(const ValueKey('reset-password-submit-button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reset-password-error')),
        findsOneWidget,
      );
      expect(find.text('重新申請'), findsNothing);
      for (final key in [
        'reset-password-field',
        'reset-password-confirm-field',
      ]) {
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(ValueKey(key)),
                  matching: find.byType(TextField),
                ),
              )
              .controller
              ?.text,
          'password123',
        );
      }
      verify(
        () => mockAuthRepository.resetPassword(
          token: 'reset-token',
          password: 'password123',
        ),
      ).called(1);
      expect(
        tester.testTextInput.log.where(
          (call) =>
              call.method == 'TextInput.finishAutofillContext' &&
              call.arguments == true,
        ),
        isEmpty,
      );
      when(
        () => mockAuthRepository.resetPassword(
          token: 'reset-token',
          password: 'password123',
        ),
      ).thenAnswer((_) async => null);
      await tester.tap(
        find.byKey(const ValueKey('reset-password-submit-button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reset-password-success')),
        findsOneWidget,
      );
      verify(
        () => mockAuthRepository.resetPassword(
          token: 'reset-token',
          password: 'password123',
        ),
      ).called(1);
    });
  }

  testWidgets('重設密碼會驗證兩次輸入並呼叫 resetPassword', (tester) async {
    when(
      () => mockAuthRepository.resetPassword(
        token: any(named: 'token'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => null);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/password/reset?token=reset-token',
    );

    await tester.enterText(
      find.byKey(const ValueKey('reset-password-field')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-password-confirm-field')),
      'password123',
    );
    tester.testTextInput.log.clear();
    await tester.tap(
      find.byKey(const ValueKey('reset-password-submit-button')),
    );
    await tester.pumpAndSettle();

    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      hasLength(1),
    );

    verify(
      () => mockAuthRepository.resetPassword(
        token: 'reset-token',
        password: 'password123',
      ),
    ).called(1);
    expect(
      find.byKey(const ValueKey('reset-password-success')),
      findsOneWidget,
    );
  });

  testWidgets('重設送出後離頁，晚到成功不保存新表單或改變目的地', (tester) async {
    final pending = Completer<String?>();
    when(
      () => mockAuthRepository.resetPassword(
        token: 'old-token',
        password: 'password123',
      ),
    ).thenAnswer((_) => pending.future);
    final router = await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/password/reset?token=old-token',
    );
    for (final key in [
      'reset-password-field',
      'reset-password-confirm-field',
    ]) {
      await tester.enterText(find.byKey(ValueKey(key)), 'password123');
    }
    await tester.tap(
      find.byKey(const ValueKey('reset-password-submit-button')),
    );
    await tester.pump();
    router.go('/signup');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final newField = find.byKey(const ValueKey('signup-password-field'));
    expect(newField, findsOneWidget);
    await tester.enterText(newField, 'new-password');
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: newField, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    tester.testTextInput.log.clear();

    pending.complete(null);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/signup');
    expect(newField, findsOneWidget);
    expect(find.text('new-password'), findsOneWidget);
    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('重設密碼 submitting 時防止重複送出', (tester) async {
    final pending = Completer<String?>();
    when(
      () => mockAuthRepository.resetPassword(
        token: any(named: 'token'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) => pending.future);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/password/reset?token=reset-token',
    );

    await tester.enterText(
      find.byKey(const ValueKey('reset-password-field')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-password-confirm-field')),
      'password123',
    );
    final submit = find.byKey(const ValueKey('reset-password-submit-button'));
    await tester.tap(submit);
    await tester.tap(submit);

    verify(
      () => mockAuthRepository.resetPassword(
        token: 'reset-token',
        password: 'password123',
      ),
    ).called(1);

    pending.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('重設密碼被後端拒絕時保留輸入並在密碼欄位顯示錯誤', (tester) async {
    when(
      () => mockAuthRepository.resetPassword(
        token: any(named: 'token'),
        password: any(named: 'password'),
      ),
    ).thenThrow(
      const ApiError(
        status: 400,
        code: 'RESET_INVALID_PASSWORD',
        message: 'invalid password',
      ),
    );
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/password/reset?token=reset-token',
    );

    await tester.enterText(
      find.byKey(const ValueKey('reset-password-field')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-password-confirm-field')),
      'password123',
    );
    await tester.tap(
      find.byKey(const ValueKey('reset-password-submit-button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('reset-password-field')),
        matching: find.text('密碼至少 8 字元'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('reset-password-error')), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('reset-password-field')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      'password123',
    );
  });

  testWidgets('驗證連結過期後可重新開始且不猜測收件者', (tester) async {
    when(() => mockAuthRepository.verifyEmail(any())).thenThrow(
      const ApiError(status: 400, code: 'expired', message: 'expired'),
    );
    await pumpAuthRoutes(
      tester,
      initialLocation:
          '/auth/verify-email?token=expired-token&email=other%40example.com',
    );
    await tester.tap(find.byKey(const ValueKey('verify-email-confirm-button')));
    await tester.pumpAndSettle();

    expect(find.text('驗證連結無效或已過期'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('verify-email-confirm-button')),
      findsNothing,
    );
    await tester.tap(find.text('重新開始'));
    await tester.pumpAndSettle();
    expect(find.text('login-destination'), findsOneWidget);
    verify(() => mockAuthRepository.verifyEmail('expired-token')).called(1);
    verifyNever(() => mockAuthRepository.sendVerificationEmail(any()));
  });

  for (final (code, message) in [
    ('missing_token', '驗證連結不完整'),
    ('used', '驗證連結已使用，請開啟最新的驗證信'),
  ]) {
    testWidgets('驗證連結 $code 提供重新開始而非重送失效連結', (tester) async {
      when(
        () => mockAuthRepository.verifyEmail(any()),
      ).thenThrow(ApiError(status: 400, code: code, message: code));
      await pumpAuthRoutes(
        tester,
        initialLocation: '/auth/verify-email?token=unusable-token',
      );
      await tester.tap(
        find.byKey(const ValueKey('verify-email-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(
        find.byKey(const ValueKey('verify-email-confirm-button')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('verify-email-success')), findsNothing);
      await tester.tap(find.text('重新開始'));
      await tester.pumpAndSettle();
      expect(find.text('login-destination'), findsOneWidget);
    });
  }

  testWidgets('空白驗證 token 在小螢幕大字級直接提供重新開始', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/verify-email?token=%20%20',
    );
    expect(find.text('驗證連結不完整'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('verify-email-confirm-button')),
      findsNothing,
    );
    await tester.ensureVisible(find.text('重新開始'));
    await tester.tap(find.text('重新開始'));
    await tester.pumpAndSettle();
    expect(find.text('login-destination'), findsOneWidget);
    expect(tester.takeException(), isNull);
    verifyNever(() => mockAuthRepository.verifyEmail(any()));
    verifyNever(() => mockAuthRepository.sendVerificationEmail(any()));
  });

  for (final (reason, failure) in <(String, Exception?)>[
    ('連線失敗', Exception('offline')),
    (
      '伺服器失敗',
      const ApiError(
        status: 500,
        code: 'server_error',
        message: 'server_error',
      ),
    ),
    ('未知錯誤', const ApiError(status: 400, code: 'unknown', message: 'unknown')),
    ('未確認成功', null),
  ]) {
    testWidgets('驗證 $reason 可用原 token 重試', (tester) async {
      var attempts = 0;
      when(() => mockAuthRepository.verifyEmail(any())).thenAnswer((_) async {
        if (attempts++ == 0) {
          if (failure != null) throw failure;
          return false;
        }
        return true;
      });
      await pumpAuthRoutes(
        tester,
        initialLocation: '/auth/verify-email?token=retry-token',
      );
      await tester.tap(
        find.byKey(const ValueKey('verify-email-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('verify-email-error')), findsOneWidget);
      expect(find.text('重新開始'), findsNothing);
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('verify-email-success')),
        findsOneWidget,
      );
      verify(() => mockAuthRepository.verifyEmail('retry-token')).called(2);
      verifyNever(() => mockAuthRepository.sendVerificationEmail(any()));
    });
  }

  testWidgets('email 驗證需使用者按鈕觸發並顯示成功狀態', (tester) async {
    when(
      () => mockAuthRepository.verifyEmail(any()),
    ).thenAnswer((_) async => true);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/verify-email?token=verify-token',
    );

    verifyNever(() => mockAuthRepository.verifyEmail(any()));

    await tester.tap(find.byKey(const ValueKey('verify-email-confirm-button')));
    await tester.pumpAndSettle();

    verify(() => mockAuthRepository.verifyEmail('verify-token')).called(1);
    expect(find.byKey(const ValueKey('verify-email-success')), findsOneWidget);
  });

  testWidgets('email 驗證 submitting 時防止重複送出', (tester) async {
    final pending = Completer<bool>();
    when(
      () => mockAuthRepository.verifyEmail(any()),
    ).thenAnswer((_) => pending.future);
    await pumpAuthRoutes(
      tester,
      initialLocation: '/auth/verify-email?token=verify-token',
    );

    final submit = find.byKey(const ValueKey('verify-email-confirm-button'));
    await tester.tap(submit);
    await tester.tap(submit);

    verify(() => mockAuthRepository.verifyEmail('verify-token')).called(1);

    pending.complete(true);
    await tester.pumpAndSettle();
  });
}
