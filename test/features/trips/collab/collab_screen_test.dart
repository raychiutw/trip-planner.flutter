import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/collab_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/trips/collab/collab_screen.dart';
import 'package:tripline/models/trip_member.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_form.dart';
import 'package:tripline/ui/tp_picker_field.dart';

class _MockCollabRepo extends Mock implements CollabRepository {}

const _members = [
  TripMember(id: 1, email: 'owner@x.com', role: 'owner', userId: 'u1'),
  TripMember(id: 2, email: 'v@x.com', role: 'viewer', userId: 'u2'),
];

class _FakeAuth extends AuthNotifier {
  @override
  Future<UserInfo?> build() async =>
      const UserInfo(id: 'u1', email: 'owner@x.com', displayName: 'Ray');
}

void main() {
  late _MockCollabRepo repo;

  setUp(() {
    repo = _MockCollabRepo();
    when(() => repo.fetchMembers(any())).thenAnswer((_) async => _members);
    when(() => repo.fetchInvites(any())).thenAnswer((_) async => const []);
  });

  List<Override> overrides({String? role = 'owner'}) => [
    collabRepositoryProvider.overrideWithValue(repo),
    authStateProvider.overrideWith(_FakeAuth.new),
    myTripsProvider.overrideWith(
      (ref) => Stream.value([
        TripSummary(
          tripId: 'okinawa',
          name: 'okinawa',
          title: '沖繩五日行',
          role: role,
        ),
      ]),
    ),
  ];

  Future<void> reach(WidgetTester tester, Finder target) async {
    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('collab-content')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (var i = 0; i < 20 && target.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(scroll, const Offset(0, -120));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Widget buildApp({String? role = 'owner'}) {
    return ProviderScope(
      retry: (retryCount, error) => null,
      overrides: overrides(role: role),
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const CollabScreen(tripId: 'okinawa'),
      ),
    );
  }

  testWidgets('owner → 顯示成員清單', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('owner@x.com（你）'), findsOneWidget);
    expect(find.text('v@x.com'), findsOneWidget);
  });

  testWidgets('regular width 置中限制共編內容寬度', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final content = tester.getRect(
      find.byKey(const ValueKey('collab-content')),
    );
    expect(content.width, 720);
    expect(content.center.dx, 600);
  });

  testWidgets('長 email 在窄螢幕與 200% 字級仍可操作角色與撤銷邀請', (tester) async {
    const longEmail =
        'traveler.with.a.very.long.address@example-travel-domain.com';
    when(() => repo.fetchMembers(any())).thenAnswer(
      (_) async => const [
        TripMember(id: 1, email: 'owner@x.com', role: 'owner'),
        TripMember(id: 2, email: longEmail, role: 'viewer'),
      ],
    );
    when(() => repo.fetchInvites(any())).thenAnswer(
      (_) async => const [
        TripInvite(id: 'long-invite', invitedEmail: longEmail),
      ],
    );
    when(() => repo.changeRole(2, 'member')).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: overrides(),
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const CollabScreen(tripId: 'okinawa'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final memberAction = find.byKey(const ValueKey('member-actions-2'));
    // 200% 字級下成員列很高（長 email 折很多行），垂直置中的選單鈕可能落在視窗之外；
    // 與真人一樣往上捲，直到點得到為止（hitTestable 就是 tap 需要的條件）。
    for (
      var i = 0;
      i < 12 && memberAction.hitTestable().evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await tester.pump();
    }
    expect(
      memberAction.hitTestable(),
      findsOneWidget,
      reason: '捲動後仍點不到，不是測試機制的問題而是真的到不了',
    );
    await tester.tap(memberAction);
    await tester.pumpAndSettle();
    expect(find.text('共編成員'), findsWidgets);
    expect(find.text('移除成員'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('member-role-member-2')));
    await tester.pumpAndSettle();
    verify(() => repo.changeRole(2, 'member')).called(1);
    final revoke = find.widgetWithText(TextButton, '撤銷');
    final contentScroll = find.descendant(
      of: find.byKey(const ValueKey('collab-content')),
      matching: find.byType(Scrollable),
    );
    // 不寫死拖多遠：字級變大列會更高，捲到「撤銷」點得到為止。
    for (var i = 0; i < 20 && revoke.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(contentScroll, const Offset(0, -120));
      await tester.pump();
    }
    expect(revoke.hitTestable(), findsOneWidget, reason: '捲動後仍點不到「撤銷」');
    await tester.pumpAndSettle();
    await tester.tap(revoke);
    await tester.pumpAndSettle();
    expect(find.text('撤銷「$longEmail」的邀請？'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('撤銷一封邀請失敗後重試只重做該封邀請', (tester) async {
    var attempts = 0;
    when(() => repo.fetchInvites(any())).thenAnswer(
      (_) async => [
        if (attempts < 2)
          const TripInvite(id: 'invite-a', invitedEmail: 'a@x.com'),
        const TripInvite(id: 'invite-b', invitedEmail: 'b@x.com'),
      ],
    );
    when(
      () => repo.revokeInvite(tripId: 'okinawa', email: 'a@x.com'),
    ).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) throw Exception('offline');
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '撤銷').first);
    await tester.pumpAndSettle();
    expect(find.text('撤銷「a@x.com」的邀請？'), findsOneWidget);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
    await tester.pumpAndSettle();
    expect(find.text('撤銷失敗，原邀請已保留'), findsOneWidget);
    expect(find.text('a@x.com'), findsOneWidget);
    expect(find.text('b@x.com'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '重試'));
    await tester.pumpAndSettle();
    expect(find.text('a@x.com'), findsNothing);
    expect(find.text('b@x.com'), findsOneWidget);
    expect(attempts, 2);
    verifyNever(() => repo.revokeInvite(tripId: 'okinawa', email: 'b@x.com'));
  });

  testWidgets('電子郵件欄位有名稱並關閉自動修正', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('collab-email')),
    );
    expect(field.decoration?.hintText, '電子郵件');
    expect(field.autocorrect, isFalse);
    expect(field.autofillHints, contains(AutofillHints.email));
  });

  testWidgets('Email 未填（或只有空白）時「新增」停用並顯示說明，填了才啟用', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    TpFormRow addButton() =>
        tester.widget<TpFormRow>(find.byKey(const ValueKey('collab-add')));
    expect(addButton().enabled, isFalse);
    expect(find.byKey(const ValueKey('collab-email-hint')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('collab-email')), '  ');
    await tester.pump();
    expect(addButton().enabled, isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('collab-email')),
      'b@x.com',
    );
    await tester.pump();
    expect(addButton().enabled, isTrue);
    expect(find.byKey(const ValueKey('collab-email-hint')), findsNothing);
  });

  testWidgets('新增成員 → 輸入 email + 點新增 → invite', (tester) async {
    when(
      () => repo.invite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
        role: any(named: 'role'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('collab-email')),
      'b@x.com',
    );
    await tester.pump();
    await reach(tester, find.byKey(const ValueKey('collab-add')));
    await tester.tap(find.byKey(const ValueKey('collab-add')));
    await tester.pumpAndSettle();

    verify(
      () => repo.invite(tripId: 'okinawa', email: 'b@x.com', role: 'member'),
    ).called(1);
  });

  testWidgets('email 欄位鍵盤 Done 可送出邀請', (tester) async {
    when(
      () => repo.invite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
        role: any(named: 'role'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('collab-email')));
    await tester.enterText(
      find.byKey(const ValueKey('collab-email')),
      'keyboard@x.com',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    verify(
      () => repo.invite(
        tripId: 'okinawa',
        email: 'keyboard@x.com',
        role: 'member',
      ),
    ).called(1);
  });

  testWidgets('邀請中鎖定邀請表單且以 live region 宣告進度', (tester) async {
    final completed = Completer<void>();
    when(
      () => repo.invite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
        role: any(named: 'role'),
      ),
    ).thenAnswer((_) => completed.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('collab-email')),
      'pending@x.com',
    );
    await tester.tap(find.byKey(const ValueKey('collab-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('檢視成員').last);
    await tester.pumpAndSettle();
    await reach(tester, find.byKey(const ValueKey('collab-add')));
    await reach(tester, find.byKey(const ValueKey('collab-add')));
    await tester.tap(find.byKey(const ValueKey('collab-add')));
    await tester.pump();

    expect(
      tester
          .widget<AbsorbPointer>(
            find.byKey(const ValueKey('collab-invite-form')),
          )
          .absorbing,
      isTrue,
    );
    final progress = tester.widget<Semantics>(
      find.byKey(const ValueKey('collab-add')),
    );
    expect(progress.properties.liveRegion, isTrue);
    expect(progress.properties.label, '正在新增共編成員');

    await tester.tap(
      find.byKey(const ValueKey('collab-role')),
      warnIfMissed: false,
    );
    await tester.tap(
      find.byKey(const ValueKey('collab-add')),
      warnIfMissed: false,
    );
    await tester.pump();

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('collab-email')))
          .controller!
          .text,
      'pending@x.com',
    );
    expect(
      tester
          .widget<TpPickerField<String>>(
            find.byKey(const ValueKey('collab-role')),
          )
          .value,
      'viewer',
    );
    verify(
      () => repo.invite(
        tripId: 'okinawa',
        email: 'pending@x.com',
        role: 'viewer',
      ),
    ).called(1);

    completed.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('新增失敗保留 email 並允許再次送出', (tester) async {
    when(
      () => repo.invite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
        role: any(named: 'role'),
      ),
    ).thenThrow(Exception('offline'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('collab-email')),
      'retry@x.com',
    );
    await tester.pump();
    await reach(tester, find.byKey(const ValueKey('collab-add')));
    await tester.tap(find.byKey(const ValueKey('collab-add')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('collab-email')))
          .controller!
          .text,
      'retry@x.com',
    );
    expect(find.byKey(const ValueKey('collab-action-error')), findsOneWidget);
    expect(
      tester
          .widget<TpFormRow>(find.byKey(const ValueKey('collab-add')))
          .enabled,
      isTrue,
    );
  });

  testWidgets('移除成員使用具名不可復原流程並等待伺服器成功', (tester) async {
    final completed = Completer<void>();
    when(() => repo.removeMember(2)).thenAnswer((_) => completed.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member-actions-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member-remove-2')));
    await tester.pumpAndSettle();

    expect(find.text('移除「v@x.com」？'), findsOneWidget);
    expect(find.textContaining('無法復原'), findsOneWidget);
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '移除'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('irreversible-action-progress')),
      findsOneWidget,
    );

    completed.complete();
    await tester.pumpAndSettle();
    verify(() => repo.removeMember(2)).called(1);
  });

  testWidgets('從選單移除成員以 action sheet 確認，非選單的撤銷邀請仍是 alert', (tester) async {
    when(() => repo.fetchInvites(any())).thenAnswer(
      (_) async => const [
        TripInvite(id: 'invite-1', invitedEmail: 'guest@x.com'),
      ],
    );
    when(() => repo.removeMember(2)).thenAnswer((_) async {});
    when(
      () => repo.revokeInvite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // 選單來源：破壞性動作要出 action sheet。
    await tester.tap(find.byKey(const ValueKey('member-actions-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member-remove-2')));
    await tester.pumpAndSettle();
    expect(find.byType(TpActionSheet), findsOneWidget);
    expect(find.byType(TpAlertDialog), findsNothing);
    await tester.tap(
      find.widgetWithText(CupertinoActionSheetAction, '取消').last,
    );
    await tester.pumpAndSettle();
    verifyNever(() => repo.removeMember(2));

    // 非選單來源(列上的撤銷按鈕)：alert 仍合規，不順手改。
    await tester.tap(find.widgetWithText(TextButton, '撤銷'));
    await tester.pumpAndSettle();
    expect(find.byType(TpAlertDialog), findsOneWidget);
    expect(find.byType(TpActionSheet), findsNothing);
  });

  testWidgets('撤銷邀請沿用不可復原流程且保留原 API 參數', (tester) async {
    when(() => repo.fetchInvites(any())).thenAnswer(
      (_) async => const [
        TripInvite(id: 'invite-1', invitedEmail: 'guest@x.com'),
      ],
    );
    when(
      () => repo.revokeInvite(
        tripId: any(named: 'tripId'),
        email: any(named: 'email'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '撤銷'));
    await tester.pumpAndSettle();

    expect(find.text('撤銷「guest@x.com」的邀請？'), findsOneWidget);
    await tester.tap(find.widgetWithText(CupertinoDialogAction, '撤銷'));
    await tester.pumpAndSettle();

    verify(
      () => repo.revokeInvite(tripId: 'okinawa', email: 'guest@x.com'),
    ).called(1);
  });

  testWidgets('載入失敗持續顯示並可重試', (tester) async {
    var attempts = 0;
    when(() => repo.fetchMembers(any())).thenAnswer((_) async {
      attempts += 1;
      if (attempts == 1) throw Exception('offline');
      return _members;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('collab-page-error')), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
    await tester.tap(find.text('重試'));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('owner@x.com（你）'), findsOneWidget);
  });

  testWidgets('非 owner（403）→ 提示', (tester) async {
    when(() => repo.fetchMembers(any())).thenAnswer(
      (_) async => throw const ApiError(
        status: 403,
        code: 'PERM_ADMIN_ONLY',
        message: 'no',
      ),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('只有行程擁有者'), findsOneWidget);
    expect(find.byKey(const ValueKey('collab-add')), findsNothing);
  });

  testWidgets('最大 Dynamic Type 下成員動作維持 44pt 且不溢位', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ProviderScope(
          overrides: overrides(),
          child: const CollabScreen(tripId: 'okinawa'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const ValueKey('member-actions-2'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(find.byKey(const ValueKey('member-remove-2')), findsNothing);
  });

  testWidgets('成員列直接顯示角色，點了可改角色或移除，按鈕念出是誰的角色', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('member-actions-2'));
    expect(
      find.descendant(of: more, matching: find.text('檢視成員')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: more, matching: find.byType(GlassButton)),
      findsNothing,
      reason: '內容列上的入口不疊玻璃',
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('v@x.com的角色').first)
          .getSemanticsData()
          .flagsCollection
          .isButton,
      isTrue,
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('member-role-member-2')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('member-role-viewer-2')),
        matching: find.byIcon(CupertinoIcons.check_mark),
      ),
      findsOneWidget,
      reason: '目前角色（檢視成員）以勾選標示',
    );
    // 角色是值選項：目前角色只有勾選，其他角色不配字符；移除成員是動作才有字符。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('member-role-viewer-2')),
        matching: find.byType(Icon),
      ),
      findsOneWidget,
      reason: '選取值只有勾選，沒有另配字符',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('member-role-member-2')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('member-remove-2')),
        matching: find.byIcon(CupertinoIcons.person_badge_minus),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('擁有者看到行程、能力說明與「（你）」，自己只顯示角色不能改', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('沖繩五日行'), findsOneWidget);
    expect(find.text('你是擁有者，可以邀請、變更角色與移除成員。'), findsOneWidget);
    expect(find.text('owner@x.com（你）'), findsOneWidget);
    expect(find.text('擁有者'), findsOneWidget);
    expect(find.byKey(const ValueKey('member-actions-1')), findsNothing);
    expect(find.byKey(const ValueKey('member-actions-2')), findsOneWidget);
  });

  for (final (role, ability, canShare) in [
    ('member', '你是共編成員，可以檢視與編輯此行程。', true),
    ('viewer', '你是檢視成員，只能檢視此行程。', false),
  ]) {
    testWidgets('$role 只看得到自己能做什麼，不能邀請、改角色或移除', (tester) async {
      when(() => repo.fetchMembers(any())).thenAnswer(
        (_) async => throw const ApiError(
          status: 403,
          code: 'PERM_ADMIN_ONLY',
          message: 'no',
        ),
      );
      await tester.pumpWidget(buildApp(role: role));
      await tester.pumpAndSettle();
      expect(find.textContaining(ability), findsOneWidget);
      expect(find.byKey(const ValueKey('collab-invite-form')), findsNothing);
      expect(find.byKey(const ValueKey('collab-email')), findsNothing);
      expect(
        find.byKey(const ValueKey('collab-share')),
        canShare ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('變更角色失敗顯示在成員那一組，不顯示在邀請表單', (tester) async {
    when(() => repo.changeRole(2, 'member')).thenThrow(Exception('offline'));
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member-actions-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member-role-member-2')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('變更失敗，請稍後再試')).dy,
      lessThan(tester.getTopLeft(find.text('邀請')).dy),
    );
    expect(find.byKey(const ValueKey('collab-action-error')), findsNothing);
  });
}
