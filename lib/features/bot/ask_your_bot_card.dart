import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_button.dart';

/// 「請你的 Bot 處理」說明卡：顯示一句可複製的指令，並提供前往 Bot 分頁接入的入口。
class AskYourBotCard extends StatelessWidget {
  const AskYourBotCard({
    super.key,
    required this.command,
    required this.description,
  });

  final String command;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      key: const ValueKey('ask-bot-card'),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TpRadius.grouped),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(CupertinoIcons.sparkles, color: colorScheme.primary),
                const SizedBox(width: TpSpacing.s2),
                Expanded(
                  child: Text('請你的 Bot 處理', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: TpSpacing.s2),
            Text(description, style: theme.textTheme.bodyMedium),
            const SizedBox(height: TpSpacing.s3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(TpSpacing.s3),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(TpRadius.md),
              ),
              child: SelectableText(
                command,
                key: const ValueKey('ask-bot-command'),
                style: theme.textTheme.bodyLarge,
              ),
            ),
            const SizedBox(height: TpSpacing.s3),
            Wrap(
              spacing: TpSpacing.s2,
              runSpacing: TpSpacing.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TpButton(
                  key: const ValueKey('ask-bot-copy'),
                  label: '複製指令',
                  onPressed: () =>
                      copyWithNotice(context, command, notice: '已複製指令'),
                  icon: CupertinoIcons.doc_on_doc,
                  size: TpButtonSize.inline,
                  role: TpButtonRole.secondary,
                ),
                TextButton(
                  key: const ValueKey('ask-bot-connect'),
                  onPressed: () => context.go('/bot'),
                  child: const Text('還沒接 Bot？'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
