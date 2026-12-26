import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/features/trip_detail/unsaved_inline_edits.dart';

import 'inline_edit_harness.dart';

const _message = '你沒有編輯這趟行程的權限，你的修改無法儲存。';
final _discard = find.byKey(const ValueKey('inline-edit-discard'));
final _copy = find.byKey(const ValueKey('inline-edit-copy'));

/// 編輯途中被改成只能檢視。
class _Demotion {
  _Demotion(this.tester);

  final WidgetTester tester;
  final repo = inlineEditRepo();
  var role = 'owner';
  var sent = 0;
  Object? error;

  Future<void> start() async {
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
    String? copied;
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
    expect(copied, '我寫的');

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

  testWidgets('被改成只能檢視後離開：不送出，也不再提示回去處理', (tester) async {
    final s = _Demotion(tester);
    await s.start();
    await s.writeNote();
    await s.demote();
    await s.go('/trips');
    expect(find.text('「首里城」的備註沒有存到。你沒有編輯這趟行程的權限。'), findsOneWidget);
    expect(find.text('回去處理'), findsNothing);
    expect(s.sent, 0);
    expect(s.kept, 0);
    await s.go('/trips/t1');
    expect(find.text(_message), findsNothing);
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
