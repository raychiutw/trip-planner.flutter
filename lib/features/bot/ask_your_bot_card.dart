import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/adaptive.dart';
import '../../theme/tokens.dart';

class AskYourBotCard extends StatelessWidget {
  const AskYourBotCard({
    super.key,
    required this.command,
    required this.description,
  });

  final String command;
  final String description;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: command));
    if (context.mounted) showAppNotice(context, '已複製指令');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      key: const ValueKey('ask-bot-card'),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TpRadius.md),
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
                FilledButton.icon(
                  key: const ValueKey('ask-bot-copy'),
                  onPressed: () => _copy(context),
                  icon: const Icon(CupertinoIcons.doc_on_doc),
                  label: const Text('複製指令'),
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
