import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/bot/connect/bot_final_step.dart';
import 'package:tripline/theme/app_theme.dart';

void main() {
  final light = AppTheme.light();

  Future<void> pumpView(
    WidgetTester tester, {
    required String token,
    required double width,
    ThemeData? theme,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? light,
        home: Scaffold(
          body: BotFinalStepView(
            url: 'https://tripline.example/mcp',
            token: token,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Set<double> lineTops(WidgetTester tester, int start, int end) {
    final editable = tester
        .state<EditableTextState>(
          find.descendant(
            of: find.byKey(const ValueKey('bot-connect-secret')),
            matching: find.byType(EditableText),
          ),
        )
        .renderEditable;
    return {
      for (final box in editable.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      ))
        box.top,
    };
  }

  testWidgets('存取權杖換行時最後一行不會只剩單一字元', (tester) async {
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    for (final width in [320.0, 360.0, 390.0, 430.0]) {
      for (var length = 16; length <= 64; length++) {
        final token =
            'tripline_pat_${List.generate(length, (i) => alphabet[i % alphabet.length]).join()}';
        await pumpView(tester, token: token, width: width);
        expect(
          lineTops(tester, token.length - 2, token.length),
          hasLength(1),
          reason: '寬 $width、長度 ${token.length} 的權杖最後兩個字元不在同一行',
        );
      }
    }
  });

  testWidgets('深色模式也能正常顯示', (tester) async {
    await pumpView(
      tester,
      token: 'tripline_pat_SECRET1234',
      width: 390,
      theme: AppTheme.dark(),
    );
    expect(find.text('tripline_pat_SECRET1234'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
