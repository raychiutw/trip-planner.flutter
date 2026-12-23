import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/bot/ask_your_bot_card.dart';
import 'package:tripline/theme/app_theme.dart';

void main() {
  testWidgets('請你的 Bot 處理：兩個按鈕至少 44pt 高', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: AskYourBotCard(command: '指令', description: '說明'),
        ),
      ),
    );
    for (final label in ['複製指令', '還沒接 Bot？']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    }
  });
}
