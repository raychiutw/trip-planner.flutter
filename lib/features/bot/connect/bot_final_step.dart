import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_tag.dart';

const _pasteReminder = '存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。';
const _forBotHint = '複製一段連線說明貼給 Bot，它就知道怎麼接上 Tripline。';
const _heroIconSize = 44.0;
const _reminderIconSize = 18.0;
const _balancedWidthSlack = 6.0;

/// 用存取權杖連線時給 Bot 讀的連線說明，不含存取權杖。
String botInstructionsForAccessToken(String url) =>
    '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線（Streamable HTTP）。\n'
    '\n'
    '網址：$url\n'
    '驗證方式：每個請求帶 HTTP header「Authorization: Bearer <在設定畫面填入你的存取權杖>」\n'
    '\n'
    '$_pasteReminder我不會在對話裡給你存取權杖。\n'
    '請告訴我在你的設定裡，網址和存取權杖分別要填在哪個欄位；如果你不支援帶 header 的連線，也請直接告訴我。';

/// 用 Tripline 帳號登入連線時給 Bot 讀的連線說明。
String botInstructionsForLogin(String url) =>
    '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線。\n'
    '\n'
    '網址：$url\n'
    '連線時會要求登入 Tripline，由我在跳出的頁面登入並同意權限。\n'
    '請告訴我在你的設定裡，這個網址要加在哪裡。';

Future<bool> _copy(BuildContext context, String text, String notice) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } on Object {
    if (context.mounted) showAppNotice(context, '複製失敗，請選取文字手動複製。');
    return false;
  }
  if (context.mounted) showAppNotice(context, notice);
  return true;
}

/// 接上新的 Bot 的最後一步：置中單一焦點，先給網址，有 [token] 時再給存取權杖。
class BotFinalStepView extends StatelessWidget {
  const BotFinalStepView({
    super.key,
    required this.url,
    this.token,
    this.onTokenCopied,
    this.top,
  });

  final String url;
  final String? token;
  final VoidCallback? onTokenCopied;
  final Widget? top;

  @override
  Widget build(BuildContext context) {
    final token = this.token;
    final top = this.top;
    return AppAdaptiveContent(
      maxWidth: AppContentWidth.form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s5,
          TpSpacing.s8,
          TpSpacing.s5,
          TpSpacing.s8,
        ),
        children: [
          if (top != null) ...[top, const SizedBox(height: TpSpacing.s6)],
          ...token == null ? _loginParts(context) : _tokenParts(context, token),
        ],
      ),
    );
  }

  List<Widget> _loginParts(BuildContext context) => [
    ..._hero(
      context,
      icon: CupertinoIcons.link,
      title: '把這個網址交給 Bot',
      subtitle: '連線時會要求登入 Tripline。',
    ),
    ..._urlParts(context),
    ..._forBotParts(context, botInstructionsForLogin(url), _forBotHint),
  ];

  List<Widget> _tokenParts(BuildContext context, String token) => [
    ..._hero(
      context,
      icon: CupertinoIcons.checkmark_seal_fill,
      title: '把網址和存取權杖交給 Bot',
      subtitle: '兩個都填進 Bot 的連線設定。',
    ),
    const _FieldLabel('網址'),
    ..._urlParts(context),
    const SizedBox(height: TpSpacing.s6),
    const _FieldLabel('存取權杖', tag: '只會顯示這一次'),
    _Capsule(text: token, textKey: const ValueKey('bot-connect-secret')),
    const SizedBox(height: TpSpacing.s4),
    TpFilledButton(
      key: const ValueKey('bot-connect-copy-token'),
      label: '複製存取權杖',
      onPressed: () => unawaited(_copyToken(context, token)),
    ),
    const SizedBox(height: TpSpacing.s3),
    const _Reminder(),
    ..._forBotParts(
      context,
      botInstructionsForAccessToken(url),
      '$_forBotHint說明裡不含存取權杖。',
    ),
  ];

  List<Widget> _hero(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    return [
      Icon(icon, size: _heroIconSize, color: theme.colorScheme.primary),
      const SizedBox(height: TpSpacing.s2),
      Text(
        title,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: TpSpacing.s2),
      _Footnote(subtitle),
      const SizedBox(height: TpSpacing.s6),
    ];
  }

  List<Widget> _urlParts(BuildContext context) => [
    _Capsule(text: url, textKey: const ValueKey('bot-connect-url')),
    const SizedBox(height: TpSpacing.s4),
    TpFilledButton(
      key: const ValueKey('bot-connect-copy-url'),
      label: '複製網址',
      onPressed: () => unawaited(_copy(context, url, '已複製網址')),
    ),
  ];

  List<Widget> _forBotParts(
    BuildContext context,
    String instructions,
    String hint,
  ) => [
    const SizedBox(height: TpSpacing.s8),
    TpFilledButton(
      key: const ValueKey('bot-connect-copy-for-bot'),
      label: '複製給你的 Bot 看',
      tonal: true,
      onPressed: () =>
          unawaited(_copy(context, instructions, '已複製給 Bot 的連線說明')),
    ),
    const SizedBox(height: TpSpacing.s2),
    _Footnote(hint),
  ];

  Future<void> _copyToken(BuildContext context, String token) async {
    if (await _copy(context, token, '已複製存取權杖')) onTokenCopied?.call();
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text, {this.align = TextAlign.center});

  final String text;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: align,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, {this.tag});

  final String label;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tag = this.tag;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        0,
        TpSpacing.s4,
        TpSpacing.s2,
      ),
      child: Wrap(
        spacing: TpSpacing.s2,
        runSpacing: TpSpacing.s1,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (tag != null) TpTag(label: tag, emphasized: true),
        ],
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.text, required this.textKey});

  final String text;
  final Key textKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontFamily: 'Menlo',
      fontFamilyFallback: const ['Courier', 'monospace'],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.xl * 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s5,
          vertical: TpSpacing.s4,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Center(
            child: SizedBox(
              width: _balancedWidth(
                text,
                style,
                MediaQuery.textScalerOf(context),
                constraints.maxWidth,
              ),
              child: SelectableText(
                text,
                key: textKey,
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _caretMargin = 3.0;

double _balancedWidth(
  String text,
  TextStyle? style,
  TextScaler scaler,
  double maxWidth,
) {
  int lines(double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: math.max(0, width - _caretMargin));
    final count = painter.computeLineMetrics().length;
    painter.dispose();
    return count;
  }

  final target = lines(maxWidth);
  if (target <= 1) return maxWidth;
  var low = maxWidth / (target + 1);
  var high = maxWidth;
  while (high - low > 1) {
    final mid = (low + high) / 2;
    if (lines(mid) > target) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (high + _balancedWidthSlack).clamp(0, maxWidth);
}

class _Reminder extends StatelessWidget {
  const _Reminder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TpSpacing.s2,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_bubble,
            size: _reminderIconSize,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const Expanded(
            child: _Footnote(_pasteReminder, align: TextAlign.start),
          ),
        ],
      ),
    );
  }
}
