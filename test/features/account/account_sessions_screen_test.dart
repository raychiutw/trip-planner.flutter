import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/app_lock.dart';
import 'package:tripline/app/biometric_login.dart'
    show foregroundWaiterProvider;
import 'package:tripline/api/api_error.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/api/auth_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/features/account/account_sessions_screen.dart';
import 'package:tripline/features/offline/offline_sync.dart';
import 'package:tripline/models/oauth.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_form.dart';

import '../../helpers/fake_biometric.dart';

class MockAccountRepository extends Mock implements AccountRepository {}

class MockAuthRepository extends Mock implements AuthRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this._user, this.logoutCalls);

  final UserInfo? _user;
  final List<void> logoutCalls;

  @override
  Future<UserInfo?> build() async => _user;

  @override
  Future<void> logout({bool clear = false}) async {
    logoutCalls.add(null);
    state = const AsyncData(null);
  }
}

void main() {
  late MockAccountRepository mockAccountRepository;
  late MockAuthRepository mockAuthRepository;
  late List<void> logoutCalls;
  late FakeBiometricAuthenticator bio;

  const currentSession = AccountSession(
    sid: 'sid-current',
    uaSummary: 'Chrome on Windows',
    ipHashPrefix: 'a1b2c3',
    createdAt: '2026-07-01T10:00:00Z',
    lastSeenAt: '2026-07-08T09:30:00Z',
    isCurrent: true,
  );
  const phoneSession = AccountSession(
    sid: 'sid-phone',
    uaSummary: 'Safari on iPhone',
    createdAt: '2026-07-02T10:00:00Z',
    lastSeenAt: '2026-07-08T08:00:00Z',
    isCurrent: false,
  );
  const loggedInUser = UserInfo(
    id: 'user-1',
    email: 'traveler@example.com',
    emailVerified: true,
    displayName: 'Ray',
  );

  Future<ProviderContainer> pumpScreen(WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        accountRepositoryProvider.overrideWithValue(mockAccountRepository),
        authRepositoryProvider.overrideWithValue(mockAuthRepository),
        authStateProvider.overrideWith(
          () => _FakeAuthNotifier(loggedInUser, logoutCalls),
        ),
        biometricAuthenticatorProvider.overrideWithValue(bio),
        foregroundWaiterProvider.overrideWithValue(() async {}),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountSessionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  setUp(() {
    mockAccountRepository = MockAccountRepository();
    mockAuthRepository = MockAuthRepository();
    logoutCalls = <void>[];
    bio = FakeBiometricAuthenticator();
    when(() => mockAccountRepository.fetchAccountSessions()).thenAnswer(
      (_) async => const AccountSessionsPage(
        currentSid: 'sid-current',
        sessions: [currentSession, phoneSession],
      ),
    );
    when(
      () => mockAccountRepository.revokeAccountSession(
        any(),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockAccountRepository.revokeOtherAccountSessions(),
    ).thenAnswer((_) async => 1);
    when(
      () => mockAccountRepository.fetchConnectedApps(),
    ).thenAnswer((_) async => const <ConnectedApp>[]);
  });

  testWidgets('下拉更新會等資料回來才收起轉圈', (tester) async {
    await pumpScreen(tester);
    final pending = Completer<AccountSessionsPage>();
    when(
      () => mockAccountRepository.fetchAccountSessions(),
    ).thenAnswer((_) => pending.future);

    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);

    pending.complete(
      const AccountSessionsPage(
        currentSid: 'sid-current',
        sessions: [currentSession],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets('裝置列表不直接鋪 destructive action，詳情才顯示登出', (tester) async {
    await pumpScreen(tester);

    expect(find.text('登入裝置'), findsOneWidget);
    expect(find.text('Chrome on Windows'), findsOneWidget);
    expect(find.text('Safari on iPhone'), findsOneWidget);
    expect(find.text('目前裝置'), findsOneWidget);
    expect(find.textContaining('IP 指紋'), findsNothing);
    expect(find.textContaining('T10:00:00Z'), findsNothing);
    expect(
      find.byKey(const Key('account-session-revoke-sid-current')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('account-session-revoke-sid-phone')),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('account-session-details')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('app-sheet-close')), findsNothing);
    expect(find.text('取消'), findsNothing);
    expect(
      find.byKey(const Key('account-session-revoke-sid-phone')),
      findsOneWidget,
    );
    expect(find.textContaining('IP 指紋'), findsNothing);
  });

  testWidgets('裝置詳情沿用同一個 Account Navigation Stack，第三方工具改到 Bot 分頁管理', (
    tester,
  ) async {
    var closeCalls = 0;
    final container = ProviderContainer(
      overrides: [
        accountRepositoryProvider.overrideWithValue(mockAccountRepository),
        authRepositoryProvider.overrideWithValue(mockAuthRepository),
        authStateProvider.overrideWith(
          () => _FakeAuthNotifier(loggedInUser, logoutCalls),
        ),
        biometricAuthenticatorProvider.overrideWithValue(bio),
        foregroundWaiterProvider.overrideWithValue(() async {}),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: TpLargeSheetNavigationScope(
            onClose: () => closeCalls++,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const AccountSessionsScreen(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('account-session-details')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('app-large-sheet-back')), findsOneWidget);
    expect(closeCalls, 0);

    await tester.tap(find.byKey(const ValueKey('app-large-sheet-back')));
    await tester.pumpAndSettle();
    expect(find.byType(AccountSessionsScreen), findsOneWidget);
    expect(closeCalls, 0);

    expect(find.text('登出裝置不會影響已接上的 Bot。'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-sessions-my-bots')));
    await tester.pumpAndSettle();
    expect(closeCalls, 1);
  });

  testWidgets('登出單一非目前裝置會呼叫 repository 並顯示成功提示', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-session-revoke-sid-phone')));
    await tester.pumpAndSettle();

    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.textContaining('無法復原'), findsOneWidget);
    verifyNever(
      () => mockAccountRepository.revokeAccountSession(
        any(),
        password: any(named: 'password'),
      ),
    );

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();

    verify(
      () => mockAccountRepository.revokeAccountSession('sid-phone'),
    ).called(1);
    expect(find.text('已登出該裝置'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-session-details')), findsNothing);
  });

  testWidgets('登出裝置失敗會保留詳情、錯誤與可重試的 44pt 操作', (tester) async {
    when(
      () => mockAccountRepository.revokeAccountSession('sid-phone'),
    ).thenThrow(Exception('offline'));
    await pumpScreen(tester);

    await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
    await tester.pumpAndSettle();
    final revokeFinder = find.byKey(
      const Key('account-session-revoke-sid-phone'),
    );
    expect(tester.getSize(revokeFinder).height, greaterThanOrEqualTo(44));

    await tester.tap(revokeFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('account-session-details')),
      findsOneWidget,
    );
    expect(find.text('登出裝置失敗，請稍後再試'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '重試'), findsOneWidget);
    expect(tester.widget<TpFormRow>(revokeFinder).enabled, isTrue);
  });

  testWidgets('逐一登出失敗仍可重試，不會動到其他裝置', (tester) async {
    var attempts = 0;
    when(
      () => mockAccountRepository.revokeAccountSession('sid-phone'),
    ).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) throw Exception('offline');
    });
    when(() => mockAccountRepository.fetchAccountSessions()).thenAnswer(
      (_) async => AccountSessionsPage(
        currentSid: 'sid-current',
        sessions: [currentSession, if (attempts < 2) phoneSession],
      ),
    );
    await pumpScreen(tester);

    verifyNever(
      () => mockAccountRepository.revokeOtherAccountSessions(
        password: any(named: 'password'),
      ),
    );
    verifyNever(
      () => mockAccountRepository.revokeAccountSession(
        any(),
        password: any(named: 'password'),
      ),
    );

    expect(find.text('目前裝置'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登出此裝置'));
    await tester.pumpAndSettle();
    expect(find.text('登出 Safari on iPhone？'), findsOneWidget);
    verifyNever(
      () => mockAccountRepository.revokeAccountSession(
        any(),
        password: any(named: 'password'),
      ),
    );

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();
    expect(find.text('登出裝置失敗，請稍後再試'), findsOneWidget);
    expect(find.text('Safari on iPhone'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '重試'));
    await tester.pumpAndSettle();
    expect(find.text('登出 Safari on iPhone？'), findsOneWidget);
    expect(attempts, 1);

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();
    expect(find.text('已登出該裝置'), findsOneWidget);
    expect(find.text('Safari on iPhone'), findsNothing);
    expect(find.text('目前裝置'), findsOneWidget);
    expect(attempts, 2);
    verifyNever(
      () => mockAccountRepository.revokeOtherAccountSessions(
        password: any(named: 'password'),
      ),
    );
    verifyNever(
      () => mockAccountRepository.revokeAccountSession(
        'sid-current',
        password: any(named: 'password'),
      ),
    );
  });

  group('登出其他所有裝置（#769）', () {
    final revokeOthers = find.byKey(
      const Key('account-sessions-revoke-others'),
    );

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(revokeOthers);
      await tester.tap(revokeOthers);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出全部'));
      await tester.pumpAndSettle();
    }

    testWidgets('只有目前這台時不出現', (tester) async {
      when(() => mockAccountRepository.fetchAccountSessions()).thenAnswer(
        (_) async => const AccountSessionsPage(
          currentSid: 'sid-current',
          sessions: [currentSession],
        ),
      );
      await pumpScreen(tester);

      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(revokeOthers, findsNothing);
    });

    testWidgets('紅字，先確認；取消不送出，確認後只剩目前這台且維持登入', (tester) async {
      final container = await pumpScreen(tester);

      expect(
        tester.widget<Text>(find.text('登出其他所有裝置')).style?.color,
        AppTheme.light().colorScheme.error,
      );
      await tester.ensureVisible(revokeOthers);
      await tester.tap(revokeOthers);
      await tester.pumpAndSettle();
      expect(find.text('登出其他所有裝置？'), findsOneWidget);
      expect(find.text('目前裝置不受影響。其他登入過的瀏覽器 / 手機都會立即跳回登入畫面。'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
      await tester.pumpAndSettle();
      verifyNever(
        () => mockAccountRepository.revokeOtherAccountSessions(
          password: any(named: 'password'),
        ),
      );

      await confirm(tester);

      verify(
        () => mockAccountRepository.revokeOtherAccountSessions(),
      ).called(1);
      expect(find.text('Safari on iPhone'), findsNothing);
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(revokeOthers, findsNothing);
      expect(find.text('已登出其他所有裝置'), findsOneWidget);
      expect(logoutCalls, isEmpty);
      expect(
        container.read(accountSessionsProvider).value?.sessions,
        hasLength(1),
      );
    });

    testWidgets('登出中不能重複送出，也不能進其他裝置的詳情', (tester) async {
      final pending = Completer<int>();
      when(
        () => mockAccountRepository.revokeOtherAccountSessions(),
      ).thenAnswer((_) => pending.future);
      await pumpScreen(tester);
      await tester.ensureVisible(revokeOthers);
      await tester.tap(revokeOthers);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出全部'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('登出中…'), findsOneWidget);
      await tester.tap(revokeOthers, warnIfMissed: false);
      await tester.tap(
        find.byKey(const Key('account-session-row-sid-phone')),
        warnIfMissed: false,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(TpAlertDialog), findsNothing);
      expect(
        find.byKey(const ValueKey('account-session-details')),
        findsNothing,
      );

      pending.complete(1);
      await tester.pumpAndSettle();
      expect(find.text('Safari on iPhone'), findsNothing);
    });

    testWidgets('失敗時保留清單並說明，重試直接再送一次', (tester) async {
      var attempts = 0;
      when(() => mockAccountRepository.revokeOtherAccountSessions()).thenAnswer(
        (_) async {
          attempts++;
          if (attempts == 1) throw Exception('offline');
          return 1;
        },
      );
      await pumpScreen(tester);
      await confirm(tester);

      expect(find.text('登出其他裝置失敗，其他裝置可能仍保持登入。'), findsOneWidget);
      expect(find.text('Safari on iPhone'), findsOneWidget);
      expect(revokeOthers, findsOneWidget);

      final retry = find.widgetWithText(TextButton, '重試');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('登出其他裝置失敗，其他裝置可能仍保持登入。'), findsNothing);
      expect(find.text('Safari on iPhone'), findsNothing);
    });

    testWidgets('離線時變灰不能按並說明原因，連線後恢復', (tester) async {
      final semantics = tester.ensureSemantics();
      final container = await pumpScreen(tester);
      const reason = '目前離線，連線後才能登出其他裝置。';
      expect(find.text(reason), findsNothing);

      container.read(deviceOnlineProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(find.text(reason), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('登出其他所有裝置')).style?.color,
        AppTheme.light().colorScheme.onSurfaceVariant,
      );
      expect(
        tester.getSemantics(revokeOthers),
        isSemantics(
          label: '登出其他所有裝置',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          hasTapAction: false,
        ),
      );
      await tester.ensureVisible(revokeOthers);
      await tester.tap(revokeOthers, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(TpAlertDialog), findsNothing);

      container.read(deviceOnlineProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text(reason), findsNothing);
      await confirm(tester);
      expect(find.text('Safari on iPhone'), findsNothing);
      semantics.dispose();
    });
  });

  group('移除登入前驗證身分（#769）', () {
    const invalid = ApiError(
      status: 403,
      code: 'SESSION_REVOKE_PASSWORD_INVALID',
      message: 'invalid',
    );
    final field = find.byKey(const ValueKey('session-revoke-password'));
    final submit = find.byKey(const ValueKey('session-revoke-submit'));

    void stub(Future<void> Function(String? password) respond) {
      when(
        () => mockAccountRepository.revokeAccountSession(
          any(),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (call) => respond(call.namedArguments[#password] as String?),
      );
      when(
        () => mockAccountRepository.revokeOtherAccountSessions(
          password: any(named: 'password'),
        ),
      ).thenAnswer((call) async {
        await respond(call.namedArguments[#password] as String?);
        return 1;
      });
    }

    Future<void> enter(WidgetTester tester, String password) async {
      await tester.enterText(field, password);
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
    }

    for (final one in [true, false]) {
      final target = one ? '單一裝置' : '其他所有裝置';

      Future<void> confirm(WidgetTester tester) async {
        if (one) {
          await tester.tap(
            find.byKey(const Key('account-session-row-sid-phone')),
          );
          await tester.pumpAndSettle();
        }
        final button = find.byKey(
          Key(
            one
                ? 'account-session-revoke-sid-phone'
                : 'account-sessions-revoke-others',
          ),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(bio.authenticateCalls, 0);
        await tester.tap(
          find.widgetWithText(CupertinoDialogAction, one ? '登出' : '登出全部'),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('$target：裝置驗證通過就送出，不帶密碼', (tester) async {
        final sent = <String?>[];
        stub((password) async => sent.add(password));
        await pumpScreen(tester);
        await confirm(tester);

        expect(bio.biometricOnlyCalls, [true]);
        expect(field, findsNothing);
        expect(sent, [null]);
        expect(find.text(one ? '已登出該裝置' : '已登出其他所有裝置'), findsOneWidget);
      });

      testWidgets('$target：取消裝置驗證就停止，什麼都不送', (tester) async {
        final sent = <String?>[];
        stub((password) async => sent.add(password));
        bio.outcomes.add(BiometricOutcome.cancelled);
        await pumpScreen(tester);
        await confirm(tester);

        expect(bio.authenticateCalls, 1);
        expect(field, findsNothing);
        expect(sent, isEmpty);
        expect(find.byKey(const Key('account-sessions-retry')), findsNothing);
        expect(find.text('Safari on iPhone'), findsOneWidget);

        await tester.tap(
          find.byKey(
            Key(
              one
                  ? 'account-session-revoke-sid-phone'
                  : 'account-sessions-revoke-others',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TpAlertDialog), findsOneWidget);
      });

      testWidgets('$target：裝置驗證失敗改用密碼，密碼錯留在原地，改對才登出', (tester) async {
        final sent = <String?>[];
        stub((password) async {
          sent.add(password);
          if (password != 'fake-right') throw invalid;
        });
        bio.outcomes.add(BiometricOutcome.failed);
        await pumpScreen(tester);
        await confirm(tester);

        expect(find.textContaining('Face ID 沒有通過'), findsOneWidget);
        expect(tester.widget<CupertinoTextField>(field).obscureText, isTrue);
        expect(tester.widget<CupertinoDialogAction>(submit).onPressed, isNull);
        expect(sent, isEmpty);

        await enter(tester, 'fake-wrong');
        expect(find.text('密碼不正確，請重新輸入'), findsOneWidget);
        expect(
          tester.widget<CupertinoTextField>(field).controller!.text,
          isEmpty,
        );
        expect(find.text('Safari on iPhone'), findsWidgets);

        await enter(tester, 'fake-right');
        expect(sent, ['fake-wrong', 'fake-right']);
        expect(field, findsNothing);
        expect(
          find.text('Safari on iPhone'),
          one ? findsWidgets : findsNothing,
        );
        expect(find.text(one ? '已登出該裝置' : '已登出其他所有裝置'), findsOneWidget);
      });

      testWidgets('$target：裝置沒有生物辨識時直接問密碼，取消就停止', (tester) async {
        final sent = <String?>[];
        stub((password) async => sent.add(password));
        bio.kind = one ? null : BiometricKind.passcode;
        await pumpScreen(tester);
        await confirm(tester);

        expect(bio.authenticateCalls, 0);
        await tester.enterText(field, 'fake-typed');
        await tester.pump();
        await tester.tap(find.widgetWithText(CupertinoDialogAction, '取消'));
        await tester.pumpAndSettle();

        expect(field, findsNothing);
        expect(sent, isEmpty);
        expect(find.text('Safari on iPhone'), findsOneWidget);
      });
    }

    Future<void> openOthersPassword(WidgetTester tester) async {
      bio.kind = null;
      final button = find.byKey(const Key('account-sessions-revoke-others'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出全部'));
      await tester.pumpAndSettle();
    }

    testWidgets('嘗試太多次：說明要等多久，留在輸入畫面', (tester) async {
      var wait = 90 as int?;
      stub(
        (_) async => throw ApiError(
          status: 429,
          code: 'SESSION_REVOKE_RATE_LIMITED',
          message: 'limited',
          retryAfterSeconds: wait,
        ),
      );
      await pumpScreen(tester);
      await openOthersPassword(tester);

      await enter(tester, 'fake-wrong');
      expect(find.text('嘗試次數過多，請在 2 分鐘後再試'), findsOneWidget);
      wait = null;
      await enter(tester, 'fake-wrong');
      expect(find.text('嘗試次數過多，請稍後再試'), findsOneWidget);
      expect(find.text('Safari on iPhone'), findsOneWidget);
    });

    testWidgets('連線失敗：說明可能仍保持登入，沒有自動重送', (tester) async {
      final sent = <String?>[];
      stub((password) async {
        sent.add(password);
        throw Exception('offline');
      });
      await pumpScreen(tester);
      await openOthersPassword(tester);

      await enter(tester, 'fake-password');
      expect(find.text('登出其他裝置失敗，其他裝置可能仍保持登入。'), findsOneWidget);
      expect(field, findsOneWidget);
      expect(sent, ['fake-password']);
    });

    testWidgets('輸入到一半離線：不送出並說明', (tester) async {
      final sent = <String?>[];
      stub((password) async => sent.add(password));
      final container = await pumpScreen(tester);
      await openOthersPassword(tester);
      container.read(deviceOnlineProvider.notifier).set(false);

      await enter(tester, 'fake-password');
      expect(find.text('目前離線，連線後才能登出裝置。'), findsOneWidget);
      expect(sent, isEmpty);
    });

    testWidgets('被系統中斷：等回到前景再驗一次', (tester) async {
      final sent = <String?>[];
      stub((password) async => sent.add(password));
      bio.outcomes.add(BiometricOutcome.interrupted);
      await pumpScreen(tester);
      final button = find.byKey(const Key('account-sessions-revoke-others'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出全部'));
      await tester.pumpAndSettle();

      expect(bio.authenticateCalls, 2);
      expect(sent, [null]);
    });

    testWidgets('帳號沒有密碼：說明原因並前往設定密碼', (tester) async {
      stub(
        (_) async => throw const ApiError(
          status: 403,
          code: 'SESSION_REVOKE_NO_PASSWORD',
          message: 'none',
        ),
      );
      bio.kind = null;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const AccountSessionsScreen()),
          GoRoute(
            path: '/login/forgot',
            builder: (_, _) => const Scaffold(body: Text('forgot')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountRepositoryProvider.overrideWithValue(mockAccountRepository),
            authStateProvider.overrideWith(
              () => _FakeAuthNotifier(loggedInUser, logoutCalls),
            ),
            biometricAuthenticatorProvider.overrideWithValue(bio),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openOthersPassword(tester);
      await enter(tester, 'fake-password');

      expect(find.text('此帳號沒有設定密碼，要先設定密碼才能登出其他裝置。'), findsOneWidget);
      expect(field, findsNothing);
      expect(submit, findsNothing);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, '設定密碼'));
      await tester.pumpAndSettle();
      expect(find.text('forgot'), findsOneWidget);
    });

    testWidgets('單一裝置離線時不能按並說明原因', (tester) async {
      final container = await pumpScreen(tester);
      await tester.tap(find.byKey(const Key('account-session-row-sid-phone')));
      await tester.pumpAndSettle();
      container.read(deviceOnlineProvider.notifier).set(false);
      await tester.pumpAndSettle();

      final button = find.byKey(const Key('account-session-revoke-sid-phone'));
      expect(tester.widget<TpFormRow>(button).enabled, isFalse);
      expect(find.text('目前離線，連線後才能登出裝置。'), findsOneWidget);
      expect(bio.authenticateCalls, 0);
    });
  });

  testWidgets('顯示帳號 email、OAuth 提醒與頁尾登出', (tester) async {
    await pumpScreen(tester);

    final left = tester.getTopLeft(find.text('目前裝置')).dx;
    expect(tester.getTopLeft(find.text('帳號')).dx, left);
    expect(tester.getTopLeft(find.text('traveler@example.com')).dx, left);

    expect(
      find.byKey(const Key('account-sessions-user-email')),
      findsOneWidget,
    );
    expect(find.text('traveler@example.com'), findsOneWidget);
    expect(
      find.byKey(const Key('account-sessions-oauth-note')),
      findsOneWidget,
    );
    expect(find.text('登出裝置不會影響已接上的 Bot。'), findsOneWidget);
    expect(find.text('目前裝置'), findsOneWidget);
    expect(find.text('其他裝置'), findsOneWidget);
    expect(
      tester
          .getTopLeft(find.byKey(const Key('account-session-row-sid-phone')))
          .dy,
      greaterThan(tester.getTopLeft(find.text('其他裝置')).dy),
    );
    expect(
      find.byKey(const Key('account-sessions-theme-footer')),
      findsNothing,
    );
    expect(find.byKey(const Key('account-sessions-logout')), findsOneWidget);
  });

  testWidgets('頁尾可登出帳號', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byKey(const Key('account-sessions-logout')));
    await tester.pumpAndSettle();
    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.text('登出帳號'), findsOneWidget);

    await tester.tap(find.widgetWithText(CupertinoDialogAction, '登出'));
    await tester.pumpAndSettle();

    expect(logoutCalls, hasLength(1));
  });
}
