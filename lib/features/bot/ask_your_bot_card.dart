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
    final tone = colorScheme.tone(TpTone.caramel);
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
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tone.fill,
                    borderRadius: BorderRadius.circular(TpRadius.lg),
                  ),
                  child: Icon(
                    Icons.smart_toy_outlined,
                    size: 22,
                    color: tone.onFill,
                  ),
                ),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('請你的 Bot 處理', style: theme.textTheme.titleMedium),
                      Text(
                        description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: TpSpacing.s3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(TpSpacing.s3),
              decoration: BoxDecoration(
                color: tone.container,
                borderRadius: BorderRadius.circular(TpRadius.cell),
              ),
              child: SelectableText(
                command,
                key: const ValueKey('ask-bot-command'),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: tone.foreground,
                ),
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
