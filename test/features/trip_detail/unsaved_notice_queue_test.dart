import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/app/app_feedback.dart';
import 'package:tripline/features/trips/current_trip_provider.dart';

import 'inline_edit_harness.dart';

const _failure = ApiError(status: 500, code: 'X', message: 'x');
final _banner = find.byKey(const ValueKey('app-error-banner'));
final _noteNotice = find.textContaining('「首里城」的備註沒有存到');
final _timeNotice = find.textContaining('「首里城」的時間沒有存到');
final _return = find.text('回去處理');
final _close = find.text('關閉');

void main() {
  /// 行程 t1 的備註與 t2 的時間都沒存到，停在行程列表。
  Future<void> leaveTwoUnsaved(WidgetTester tester) async {
    Object? error = _failure;
    Future<int?> answer(Invocation _) async {
      if (error case final error?) throw error;
      return 9;
    }

    final repo = inlineEditRepo();
    stubNote(repo, answer);
    stubTime(repo, answer);
    await pumpTimeline(tester, repo, server: inlineEditDays);
    Future<void> go(String path) async {
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
      await tester.pumpAndSettle();
    }

    await tapAndSettle(tester, find.text('首里城'));
    await tester.tapAt(tester.getRect(noteText).topLeft + const Offset(20, 34));
    await tester.pumpAndSettle();
    await tester.enterText(noteField, '我寫的');
    await go('/trips');
    expect(_noteNotice, findsOneWidget);
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).read(currentTripIdProvider.notifier).select('t2').ignore();
    await go('/trips/t2');
    await tapAndSettle(tester, timeButton);
    await pickTime(tester, 'start', 10, 15);
    await go('/trips');
    expect(_timeNotice, findsOneWidget);
    expect(_noteNotice, findsNothing);
    error = null;
  }

  testWidgets('兩趟行程各有沒存到的內容：處理完一筆後，提醒另一筆', (tester) async {
    await leaveTwoUnsaved(tester);
    await tapAndSettle(tester, _return);
    expect(timeEditor, findsOneWidget);
    expect(_banner, findsNothing);

    await tapAndSettle(tester, doneButton);
    expect(timeEditor, findsNothing);
    expect(_noteNotice, findsOneWidget);

    await tapAndSettle(tester, _return);
    expect(tester.widget<TextField>(noteField).controller!.text, '我寫的');
    await tapAndSettle(tester, doneButton);
    expect(_banner, findsNothing);
  });

  testWidgets('回去處理後直接離開並自動存好：接著提醒另一筆', (tester) async {
    await leaveTwoUnsaved(tester);
    await tapAndSettle(tester, _return);
    expect(timeEditor, findsOneWidget);
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/trips');
    await tester.pumpAndSettle();
    expect(_timeNotice, findsNothing);
    expect(_noteNotice, findsOneWidget);
  });

  testWidgets('提示被別的錯誤取代：關閉那則錯誤後再提醒', (tester) async {
    await leaveTwoUnsaved(tester);
    showAppError(tester.element(find.byType(Scaffold).first), '別的錯誤');
    await tester.pumpAndSettle();
    expect(_timeNotice, findsNothing);
    await tapAndSettle(tester, _close);
    expect(_timeNotice, findsOneWidget);
    await tapAndSettle(tester, _close);
    expect(_noteNotice, findsOneWidget);
    await tapAndSettle(tester, _close);
    expect(_banner, findsNothing);
  });

  testWidgets('關閉其中一筆的提示：接著提醒另一筆，再關閉就不再提醒', (tester) async {
    await leaveTwoUnsaved(tester);
    await tapAndSettle(tester, _close);
    expect(_noteNotice, findsOneWidget);
    await tapAndSettle(tester, _close);
    expect(_banner, findsNothing);
  });
}
