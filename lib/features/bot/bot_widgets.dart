import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../app/adaptive.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_tag.dart';
import '../account/third_party_access_widgets.dart';

typedef BotCopyCallback = Future<void> Function(String text, String notice);

String mcpJsonExample(String token) =>
    const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'tripline': {
          'url': kPublicMcpUrl,
          'headers': {'Authorization': 'Bearer $token'},
        },
      },
    });

class BotExpiringTag extends StatelessWidget {
  const BotExpiringTag({super.key});

  @override
  Widget build(BuildContext context) =>
      const TpTag(label: '即將到期', emphasized: true);
}

class BotListItems extends StatelessWidget {
  const BotListItems.numbered(this.items, {super.key}) : numbered = true;
  const BotListItems.bulleted(this.items, {super.key}) : numbered = false;

  final List<String> items;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: TpSpacing.s2,
      children: [
        for (var index = 0; index < items.length; index++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                child: Text(numbered ? '${index + 1}.' : '•', style: style),
              ),
              Expanded(child: Text(items[index], style: style)),
            ],
          ),
      ],
    );
  }
}

class BotCopyButton extends StatelessWidget {
  const BotCopyButton({
    super.key,
    required this.text,
    this.tooltip = '複製',
    this.notice = '已複製',
    this.onCopy,
    this.iconSize,
  });

  final String text;
  final String tooltip;
  final String notice;
  final BotCopyCallback? onCopy;
  final double? iconSize;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    constraints: const BoxConstraints(
      minWidth: TpSpacing.tapMin,
      minHeight: TpSpacing.tapMin,
    ),
    icon: Icon(CupertinoIcons.doc_on_doc, size: iconSize),
    onPressed: () => unawaited(
      onCopy?.call(text, notice) ??
          copyWithNotice(context, text, notice: notice),
    ),
  );
}

class BotCopyableText extends StatelessWidget {
  const BotCopyableText({
    super.key,
    required this.text,
    required this.textKey,
    this.tooltip = '複製',
    this.notice = '已複製',
    this.onCopy,
    this.monospace = false,
    this.boxed = false,
  });

  final String text;
  final Key textKey;
  final String tooltip;
  final String notice;
  final BotCopyCallback? onCopy;
  final bool monospace;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = boxed
        ? theme.textTheme.bodySmall
        : monospace
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyLarge;
    final style = monospace
        ? base?.copyWith(
            fontFamily: 'Menlo',
            fontFamilyFallback: const ['Courier', 'monospace'],
          )
        : base;
    final row = Row(
      children: [
        Expanded(
          child: SelectableText(text, key: textKey, style: style),
        ),
        BotCopyButton(
          text: text,
          tooltip: tooltip,
          notice: notice,
          onCopy: onCopy,
          iconSize: boxed ? 18 : null,
        ),
      ],
    );
    if (!boxed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s2,
          TpSpacing.s1,
          TpSpacing.s2,
        ),
        child: row,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          TpSpacing.s3,
          TpSpacing.s1,
          0,
          TpSpacing.s1,
        ),
        child: row,
      ),
    );
  }
}
