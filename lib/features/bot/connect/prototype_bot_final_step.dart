import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_tag.dart';
import '../bot_widgets.dart';

const protoBotFinalStepPath = '/prototype/bot-final-step';

const _url = 'https://tripline.example/mcp';
const _token = 'tl_pat_EXAMPLE_7f3k9QmZ2vB8xR4nW6pL1sD5';
const _tokenPlaceholder = '<在設定畫面填入你的存取權杖>';

const _tokenTitle = '存取權杖已建立';
const _tokenHeadline = '把網址和存取權杖交給 Bot';
const _tokenSubtitle = '兩個都填進 Bot 的連線設定。';
const _loginTitle = '用 Tripline 帳號登入';
const _loginHeadline = '把這個網址交給 Bot';
const _loginSubtitle = '連線時會要求登入 Tripline。';
const _urlLabel = '網址';
const _tokenLabel = '存取權杖';
const _onlyOnce = '只會顯示這一次';
const _tokenReminder = '存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。';
const _copyUrl = '複製網址';
const _copyToken = '複製存取權杖';
const _forBotLabel = '複製給你的 Bot 看';
const _forBotHintToken = '複製一段連線說明貼給 Bot，它就知道怎麼接上 Tripline。說明裡不含存取權杖。';
const _forBotHintLogin = '複製一段連線說明貼給 Bot，它就知道怎麼接上 Tripline。';
const _doneLabel = '完成';

const protoForBotTokenText =
    '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線（Streamable HTTP）。\n'
    '\n'
    '網址：$_url\n'
    '驗證方式：每個請求帶 HTTP header「Authorization: Bearer $_tokenPlaceholder」\n'
    '\n'
    '存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。我不會在對話裡給你存取權杖。\n'
    '請告訴我在你的設定裡，網址和存取權杖分別要填在哪個欄位；如果你不支援帶 header 的連線，也請直接告訴我。';

const protoForBotLoginText =
    '請幫我把 Tripline（旅遊行程規劃服務）加成 MCP 連線。\n'
    '\n'
    '網址：$_url\n'
    '連線時會要求登入 Tripline，由我在跳出的頁面登入並同意權限。\n'
    '請告訴我在你的設定裡，這個網址要加在哪裡。';

const protoBotFinalStepVariants = <String, String>{
  'token-c1': '存取權杖 C1：兩個膠囊',
  'token-c2': '存取權杖 C2：權杖主按鈕',
  'login-c': '帳號登入 C',
};

class ProtoBotFinalStepScreen extends StatelessWidget {
  const ProtoBotFinalStepScreen({
    super.key,
    required this.variant,
    this.showSwitcher = true,
  });

  final String variant;
  final bool showSwitcher;

  void _cycle(BuildContext context, int delta) {
    final keys = protoBotFinalStepVariants.keys.toList();
    final index = keys.indexOf(variant);
    final next = keys[(index + delta + keys.length) % keys.length];
    context.go('$protoBotFinalStepPath?variant=$next');
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (variant) {
      'token-c2' => const _TokenPrimaryVariant(),
      'login-c' => const _LoginVariant(),
      _ => const _TokenTwoCapsulesVariant(),
    };
    if (!showSwitcher) return body;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _cycle(context, -1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _cycle(context, 1),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          children: [
            body,
            Positioned(
              left: 0,
              right: 0,
              bottom: 40,
              child: Center(
                child: _Switcher(
                  label:
                      protoBotFinalStepVariants[variant] ??
                      protoBotFinalStepVariants.values.first,
                  onPrevious: () => _cycle(context, -1),
                  onNext: () => _cycle(context, 1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Switcher extends StatelessWidget {
  const _Switcher({
    required this.label,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black87,
      elevation: 6,
      shape: const StadiumBorder(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            color: Colors.white,
            icon: const Icon(CupertinoIcons.chevron_left),
            onPressed: onPrevious,
          ),
          Text(
            'PROTOTYPE · $label',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          IconButton(
            color: Colors.white,
            icon: const Icon(CupertinoIcons.chevron_right),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

void _copy(BuildContext context, String text, String notice) =>
    unawaited(copyWithNotice(context, text, notice: notice));

TextStyle? _mono(TextStyle? base) => base?.copyWith(
  fontFamily: 'Menlo',
  fontFamilyFallback: const ['Courier', 'monospace'],
);

class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.icon,
    required this.headline,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final IconData icon;
  final String headline;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalInstant,
        title: Text(title),
        primaryActionLabel: _doneLabel,
        onPrimaryAction: () => showAppNotice(context, '完成（prototype）'),
      ),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s5,
            TpSpacing.s8,
            TpSpacing.s5,
            TpSpacing.s8,
          ),
          children: [
            Icon(icon, size: 44, color: theme.colorScheme.primary),
            const SizedBox(height: TpSpacing.s2),
            Text(
              headline,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: TpSpacing.s2),
            _Footnote(subtitle),
            const SizedBox(height: TpSpacing.s6),
            ...children,
          ],
        ),
      ),
    );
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
      child: Row(
        spacing: TpSpacing.s2,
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
  const _Capsule({
    required this.text,
    required this.textKey,
    this.copyTooltip,
    this.copyNotice,
    this.large = false,
  });

  final String text;
  final Key textKey;
  final String? copyTooltip;
  final String? copyNotice;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final copyTooltip = this.copyTooltip;
    final style = _mono(
      large ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.xl * 2),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          TpSpacing.s5,
          copyTooltip == null ? TpSpacing.s4 : TpSpacing.s1,
          copyTooltip == null ? TpSpacing.s5 : TpSpacing.s1,
          copyTooltip == null ? TpSpacing.s4 : TpSpacing.s1,
        ),
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                text,
                key: textKey,
                textAlign: copyTooltip == null
                    ? TextAlign.center
                    : TextAlign.start,
                style: style,
              ),
            ),
            if (copyTooltip != null)
              BotCopyButton(
                text: text,
                tooltip: copyTooltip,
                notice: copyNotice ?? '已複製',
              ),
          ],
        ),
      ),
    );
  }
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
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const Expanded(
            child: _Footnote(_tokenReminder, align: TextAlign.start),
          ),
        ],
      ),
    );
  }
}

class _ForBot extends StatelessWidget {
  const _ForBot({required this.text, required this.hint});

  final String text;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TpSpacing.s2,
      children: [
        TpFilledButton(
          key: const ValueKey('proto-for-bot'),
          label: _forBotLabel,
          tonal: true,
          onPressed: () => _copy(context, text, '已複製給 Bot 的連線說明'),
        ),
        _Footnote(hint),
      ],
    );
  }
}

class _TokenTwoCapsulesVariant extends StatelessWidget {
  const _TokenTwoCapsulesVariant();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      title: _tokenTitle,
      icon: CupertinoIcons.checkmark_seal_fill,
      headline: _tokenHeadline,
      subtitle: _tokenSubtitle,
      children: [
        _FieldLabel(_urlLabel),
        _Capsule(
          text: _url,
          textKey: ValueKey('proto-url'),
          copyTooltip: _copyUrl,
          copyNotice: '已複製網址',
        ),
        SizedBox(height: TpSpacing.s5),
        _FieldLabel(_tokenLabel, tag: _onlyOnce),
        _Capsule(
          text: _token,
          textKey: ValueKey('proto-token'),
          copyTooltip: _copyToken,
          copyNotice: '已複製存取權杖',
        ),
        SizedBox(height: TpSpacing.s3),
        _Reminder(),
        SizedBox(height: TpSpacing.s8),
        _ForBot(text: protoForBotTokenText, hint: _forBotHintToken),
      ],
    );
  }
}

class _TokenPrimaryVariant extends StatelessWidget {
  const _TokenPrimaryVariant();

  @override
  Widget build(BuildContext context) {
    return _Page(
      title: _tokenTitle,
      icon: CupertinoIcons.checkmark_seal_fill,
      headline: _tokenHeadline,
      subtitle: _tokenSubtitle,
      children: [
        const Center(child: TpTag(label: _onlyOnce, emphasized: true)),
        const SizedBox(height: TpSpacing.s3),
        const _Capsule(
          text: _token,
          textKey: ValueKey('proto-token'),
          large: true,
        ),
        const SizedBox(height: TpSpacing.s3),
        TpFilledButton(
          label: _copyToken,
          onPressed: () => _copy(context, _token, '已複製存取權杖'),
        ),
        const SizedBox(height: TpSpacing.s3),
        const _Reminder(),
        const SizedBox(height: TpSpacing.s6),
        const _FieldLabel(_urlLabel),
        const _Capsule(
          text: _url,
          textKey: ValueKey('proto-url'),
          copyTooltip: _copyUrl,
          copyNotice: '已複製網址',
        ),
        const SizedBox(height: TpSpacing.s8),
        const _ForBot(text: protoForBotTokenText, hint: _forBotHintToken),
      ],
    );
  }
}

class _LoginVariant extends StatelessWidget {
  const _LoginVariant();

  @override
  Widget build(BuildContext context) {
    return _Page(
      title: _loginTitle,
      icon: CupertinoIcons.link,
      headline: _loginHeadline,
      subtitle: _loginSubtitle,
      children: [
        const _Capsule(text: _url, textKey: ValueKey('proto-url'), large: true),
        const SizedBox(height: TpSpacing.s4),
        TpFilledButton(
          label: _copyUrl,
          onPressed: () => _copy(context, _url, '已複製網址'),
        ),
        const SizedBox(height: TpSpacing.s8),
        const _ForBot(text: protoForBotLoginText, hint: _forBotHintLogin),
      ],
    );
  }
}
