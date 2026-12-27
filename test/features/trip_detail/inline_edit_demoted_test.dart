import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/app/app_feedback.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/features/trip_detail/unsaved_inline_edits.dart';
import 'package:tripline/models/user.dart';

import 'inline_edit_harness.dart';

const _message = '你沒有編輯這趟行程的權限，你的修改無法儲存。';
final _discard = find.byKey(const ValueKey('inline-edit-discard'));
final _copy = find.byKey(const ValueKey('inline-edit-copy'));

class _Auth extends AuthNotifier {
  @override
  Future<UserInfo?> build() async => const UserInfo(id: 'u1', email: 'a@b.c');

  void become(UserInfo? user) => state = AsyncData(user);
}

/// 編輯途中被改成只能檢視。
class _Demotion {
  _Demotion(this.tester);

  final WidgetTester tester;
  final repo = inlineEditRepo();
  var role = 'owner';
  var sent = 0;
  Object? error;

  /// 剪貼簿收到的文字。
  String? copied;

  Future<void> start({
    Size size = const Size(390, 1400),
    bool inShell = false,
    AuthNotifier Function()? auth,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    Future<int?> answer(Invocation _) async {
      sent++;
      if (error case final error?) throw error;
      return 9;
    }

    stubNote(repo, answer);
    stubTime(repo, answer);
    await pumpTimeline(
      tester,
      repo,
      server: inlineEditDays,
      currentRole: () => role,
      size: size,
      inShell: inShell,
      auth: auth,
    );
  }

  Future<void> writeNote([String? text = '我寫的']) async {
    await tapAndSettle(tester, find.text('首里城'));
    await tester.tapAt(tester.getRect(noteText).topLeft + const Offset(20, 34));
    await tester.pumpAndSettle();
    if (text == null) return;
    await tester.enterText(noteField, text);
    await tester.pump();
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Future<void> demote() async {
    role = 'viewer';
    container.invalidate(myTripsProvider);
    await tester.pumpAndSettle();
  }

  Future<void> go(String path) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
    await tester.pumpAndSettle();
  }

  int get kept => container.read(unsavedInlineEditsProvider).length;
}

void main() {
  testWidgets('備註寫到一半被改成只能檢視：說明原因，原文留著可以複製，不能再改', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await s.writeNote();
    await s.demote();

    expect(find.text(_message), findsOneWidget);
    final field = tester.widget<TextField>(noteField);
    expect(field.controller!.text, '我寫的');
    expect(field.readOnly, isTrue);
    expect(doneButton, findsNothing);
    await tapAndSettle(tester, _copy);
    expect(s.copied, '我寫的');

    await tapAndSettle(tester, _discard);
    expect(noteField, findsNothing);
    expect(s.sent, 0);
  });

  testWidgets('沒改就被改成只能檢視：直接收掉編輯器', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await s.writeNote(null);
    await s.demote();
    expect(noteField, findsNothing);
    expect(find.text(_message), findsNothing);
  });

  testWidgets('沒辦法先問就離開：不送出，說明原因並可以複製', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await s.writeNote();
    await s.demote();
    await s.go('/trips');
    expect(find.text('「首里城」的備註沒有存到。你沒有編輯這趟行程的權限。'), findsOneWidget);
    expect(find.text('回去處理'), findsNothing);
    expect(s.sent, 0);
    expect(s.kept, 0);
    await tapAndSettle(tester, find.text('複製'));
    expect(s.copied, '我寫的');
    expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
    await s.go('/trips/t1');
    expect(find.text(_message), findsNothing);
  });

  testWidgets('可以複製的提示被別的錯誤取代：關閉那則錯誤後還能複製', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await s.writeNote();
    await s.demote();
    await s.go('/trips');
    showAppError(tester.element(find.byType(Scaffold).first), '別的錯誤');
    await tester.pumpAndSettle();
    expect(find.text('複製'), findsNothing);
    await tapAndSettle(tester, find.text('關閉'));
    await tapAndSettle(tester, find.text('複製'));
    expect(s.copied, '我寫的');
    expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
  });

  for (final (what, next) in [
    ('登出', null),
    ('換帳號', const UserInfo(id: 'u2', email: 'c@d.e')),
  ]) {
    for (final replaced in [false, true]) {
      testWidgets('可以複製的提示${replaced ? '被別的錯誤取代' : '還在畫面上'}時$what：前一人的備註不再出現', (
        tester,
      ) async {
        final s = _Demotion(tester);
        await s.start(auth: _Auth.new);
        await s.container.read(authStateProvider.future);
        await s.writeNote();
        await s.demote();
        await s.go('/trips');
        expect(find.text('複製'), findsOneWidget);
        if (replaced) {
          showAppError(tester.element(find.byType(Scaffold).first), '別的錯誤');
          await tester.pumpAndSettle();
        }
        (s.container.read(authStateProvider.notifier) as _Auth).become(next);
        await tester.pump();
        if (!replaced) {
          await tester.pump(const Duration(milliseconds: 20));
          final copy = find.text('複製').hitTestable();
          if (copy.evaluate().isNotEmpty) await tester.tap(copy);
        }
        await tester.pumpAndSettle();
        if (replaced) await tapAndSettle(tester, find.text('關閉'));
        expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
        expect(s.copied, isNull);
      });
    }
  }

  final back = find.byKey(const ValueKey('trip-timeline-back'));
  final leaves = <String, ({Size size, bool inShell, Finder Function() by})>{
    '返回': (size: const Size(390, 1400), inShell: false, by: () => back),
    '再按一次行程分頁': (
      size: const Size(390, 1400),
      inShell: true,
      by: () => find.bySemanticsLabel('行程'),
    ),
    '側欄的另一趟行程': (
      size: const Size(1194, 1400),
      inShell: true,
      by: () => find.byKey(const ValueKey('trip-sidebar-item-t2')),
    ),
  };
  for (final MapEntry(key: name, value: leave) in leaves.entries) {
    testWidgets('只能檢視後離開（$name）：先問，可以留下、複製或捨棄', (tester) async {
      final s = _Demotion(tester);
      await s.start(size: leave.size, inShell: leave.inShell);
      await s.writeNote();
      await s.demote();

      await tapAndSettle(tester, leave.by());
      expect(find.text('捨棄未儲存的變更？'), findsOneWidget);
      expect(find.textContaining('你沒有編輯這趟行程的權限，無法儲存'), findsOneWidget);
      await tapAndSettle(tester, find.text('取消'));
      expect(tester.widget<TextField>(noteField).controller!.text, '我寫的');

      await tapAndSettle(tester, leave.by());
      await tapAndSettle(tester, find.text('複製並離開'));
      expect(s.copied, '我寫的');
      expect(noteField, findsNothing);
      expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
      expect(s.sent, 0);
    });
  }

  testWidgets('時間改到一半只能檢視後離開：先問，沒有文字可以複製', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await tapAndSettle(tester, timeButton);
    await pickTime(tester, 'start', 10, 15);
    await s.demote();
    await tapAndSettle(tester, back);
    expect(find.textContaining('你沒有編輯這趟行程的權限，無法儲存'), findsOneWidget);
    expect(find.text('複製並離開'), findsNothing);
    await tapAndSettle(tester, find.text('捨棄'));
    expect(find.text('trips-page'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
  });

  testWidgets('時間改到一半被改成只能檢視：看得到改過的時間，可以放棄', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await tapAndSettle(tester, timeButton);
    await pickTime(tester, 'start', 10, 15);
    await s.demote();
    expect(find.text(_message), findsOneWidget);
    expect(find.text('10:15'), findsWidgets);
    expect(_copy, findsNothing);
    await tapAndSettle(tester, _discard);
    expect(timeEditor, findsNothing);
    expect(s.sent, 0);
  });

  testWidgets('之前沒存成的備註，回來時已經只能檢視：看得到原文，放棄後不再提示', (tester) async {
    final s = _Demotion(tester);
    s.error = const ApiError(status: 500, code: 'X', message: 'x');
    await s.start();
    await s.writeNote();
    await s.go('/trips');
    expect(find.text('回去處理'), findsOneWidget);
    expect(s.kept, 1);
    s.sent = 0;
    await s.demote();

    await tapAndSettle(tester, find.text('回去處理'));
    expect(find.text(_message), findsOneWidget);
    expect(tester.widget<TextField>(noteField).controller!.text, '我寫的');
    expect(s.kept, 0);
    await tapAndSettle(tester, _discard);
    await s.go('/trips');
    await s.go('/trips/t1');
    expect(noteField, findsNothing);
    expect(find.byKey(const ValueKey('app-error-banner')), findsNothing);
    expect(s.sent, 0);
  });
}
