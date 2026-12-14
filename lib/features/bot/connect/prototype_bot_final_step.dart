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
import '../../../ui/tp_settings_group.dart';
import '../../../ui/tp_tag.dart';
import '../../account/third_party_access_widgets.dart';
import '../bot_widgets.dart';

const protoBotFinalStepPath = '/prototype/bot-final-step';

const _url = 'https://tripline.example/mcp';
const _token = 'tl_pat_EXAMPLE_7f3k9QmZ2vB8xR4nW6pL1sD5';
const _tokenPlaceholder = '<在設定畫面填入你的存取權杖>';
const _onlyOnce = '只會顯示這一次';
const _tokenReminder = '存取權杖請貼進 Bot 的連線設定欄位，不要直接貼進對話或提示詞。';
const _forBotLabel = '複製給你的 Bot 看';
const _forBotHintToken = '複製一段連線說明，貼給 Bot，它就知道要怎麼接上 Tripline。說明裡不含存取權杖。';
const _forBotHintLogin = '複製一段連線說明，貼給 Bot，它就知道要怎麼接上 Tripline。';

const protoForBotTokenText =
    '請幫我把 Tripline 加成 MCP 連線（Streamable HTTP）。\n'
    '\n'
    '網址：$_url\n'
    '驗證方式：每個請求帶 HTTP header「Authorization: Bearer $_tokenPlaceholder」\n'
    '\n'
    '$_tokenReminder\n'
    '我不會在對話裡給你存取權杖；如果你的連線設定有存取權杖或 header 欄位，請告訴我要填在哪裡。';

const protoForBotLoginText =
    '請幫我把 Tripline 加成 MCP 連線。\n'
    '\n'
    '網址：$_url\n'
    '連線時會要求登入 Tripline。';

const protoBotFinalStepVariants = <String, String>{
  'token-a': '存取權杖 A：設定清單',
  'token-b': '存取權杖 B：步驟引導',
  'token-c': '存取權杖 C：權杖優先',
  'login-a': '帳號登入 A：設定清單',
  'login-b': '帳號登入 B：步驟引導',
  'login-c': '帳號登入 C：一個網址',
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
      'token-b' => const _TokenStepsVariant(),
      'token-c' => const _TokenFirstVariant(),
      'login-a' => const _LoginListVariant(),
      'login-b' => const _LoginStepsVariant(),
      'login-c' => const _LoginSingleUrlVariant(),
      _ => const _TokenListVariant(),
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
              bottom: 120,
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

void _done(BuildContext context) => showAppNotice(context, '完成（prototype）');

void _copyForBot(BuildContext context, String text) =>
    unawaited(copyWithNotice(context, text, notice: '已複製給 Bot 的連線說明'));

TextStyle? _mono(TextStyle? base) => base?.copyWith(
  fontFamily: 'Menlo',
  fontFamilyFallback: const ['Courier', 'monospace'],
);

class _Reminder extends StatelessWidget {
  const _Reminder({this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_bubble,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: TpSpacing.s2),
          Expanded(
            child: Text(
              _tokenReminder,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text, {this.center = false});

  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.children,
    this.doneInBar = true,
    this.bottom,
  });

  final String title;
  final List<Widget> children;
  final bool doneInBar;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final bottom = this.bottom;
    return Scaffold(
      appBar: TpAppBar(
        role: doneInBar ? TpAppBarRole.modalInstant : TpAppBarRole.standalone,
        title: Text(title),
        primaryActionLabel: doneInBar ? '完成' : null,
        onPrimaryAction: doneInBar ? () => _done(context) : null,
      ),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.form,
        child: ListView(
          padding: const EdgeInsets.only(bottom: TpSpacing.s8),
          children: children,
        ),
      ),
      bottomNavigationBar: bottom == null
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s3,
                    TpSpacing.s4,
                    TpSpacing.s3,
                  ),
                  child: bottom,
                ),
              ),
            ),
    );
  }
}

class _ForBotRow extends StatelessWidget {
  const _ForBotRow({required this.text, required this.hint});

  final String text;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return TpSettingsGroup(
      children: [
        TpSettingsRow(
          key: const ValueKey('proto-for-bot'),
          leading: const Icon(CupertinoIcons.chat_bubble_text),
          title: _forBotLabel,
          subtitle: hint,
          trailing: const Icon(CupertinoIcons.doc_on_doc),
          onTap: () => _copyForBot(context, text),
        ),
      ],
    );
  }
}

class _TokenListVariant extends StatelessWidget {
  const _TokenListVariant();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      title: '存取權杖已建立',
      children: [
        ThirdPartyIntro('在 Bot 的連線設定填入網址和存取權杖。'),
        TpSettingsGroup(
          title: '網址',
          children: [
            BotCopyableText(
              text: _url,
              textKey: ValueKey('proto-url'),
              tooltip: '複製網址',
              notice: '已複製網址',
            ),
          ],
        ),
        _TokenGroupWithFooter(),
        _ForBotRow(text: protoForBotTokenText, hint: _forBotHintToken),
      ],
    );
  }
}

class _TokenGroupWithFooter extends StatelessWidget {
  const _TokenGroupWithFooter();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s7,
            TpSpacing.s3,
            TpSpacing.s7,
            0,
          ),
          child: Row(
            children: [
              Text(
                '存取權杖',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: TpSpacing.s2),
              const TpTag(label: _onlyOnce, emphasized: true),
            ],
          ),
        ),
        const TpSettingsGroup(
          children: [
            BotCopyableText(
              text: _token,
              textKey: ValueKey('proto-token'),
              tooltip: '複製存取權杖',
              notice: '已複製存取權杖',
              monospace: true,
            ),
          ],
        ),
        const _Reminder(
          padding: EdgeInsets.fromLTRB(TpSpacing.s7, 0, TpSpacing.s7, 0),
        ),
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.title,
    this.children = const [],
  });

  final int number;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        0,
        TpSpacing.s4,
        TpSpacing.s3,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(TpRadius.lg),
        ),
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: scheme.tintFill,
                child: Text(
                  '$number',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: TpSpacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: TpSpacing.s2,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        title,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s6,
        TpSpacing.s4,
        TpSpacing.s6,
        TpSpacing.s5,
      ),
      child: Column(
        spacing: TpSpacing.s2,
        children: [
          Icon(icon, size: 44, color: theme.colorScheme.primary),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) _Footnote(subtitle, center: true),
        ],
      ),
    );
  }
}

class _ForBotButtonBlock extends StatelessWidget {
  const _ForBotButtonBlock({required this.text, required this.hint});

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
          onPressed: () => _copyForBot(context, text),
        ),
        _Footnote(hint, center: true),
      ],
    );
  }
}

class _DoneButton extends StatelessWidget {
  const _DoneButton();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: TpFilledButton(label: '完成', onPressed: () => _done(context)),
  );
}

class _TokenStepsVariant extends StatelessWidget {
  const _TokenStepsVariant();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      title: '接上新的 Bot',
      doneInBar: false,
      bottom: _DoneButton(),
      children: [
        _Hero(
          icon: CupertinoIcons.checkmark_seal_fill,
          title: '最後一步：把連線資料填進 Bot',
        ),
        _StepCard(
          number: 1,
          title: '打開 Bot 的連線設定，填入網址',
          children: [
            BotCopyableText(
              text: _url,
              textKey: ValueKey('proto-url'),
              tooltip: '複製網址',
              notice: '已複製網址',
              boxed: true,
            ),
          ],
        ),
        _StepCard(
          number: 2,
          title: '在同一個設定畫面填入存取權杖',
          children: [
            TpTag(label: _onlyOnce, emphasized: true),
            BotCopyableText(
              text: _token,
              textKey: ValueKey('proto-token'),
              tooltip: '複製存取權杖',
              notice: '已複製存取權杖',
              monospace: true,
              boxed: true,
            ),
            _Reminder(),
          ],
        ),
        _StepCard(
          number: 3,
          title: '不知道欄位在哪？問你的 Bot',
          children: [
            _ForBotButtonBlock(
              text: protoForBotTokenText,
              hint: _forBotHintToken,
            ),
          ],
        ),
      ],
    );
  }
}

class _TokenFirstVariant extends StatelessWidget {
  const _TokenFirstVariant();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Page(
      title: '存取權杖已建立',
      doneInBar: false,
      bottom: const Column(
        mainAxisSize: MainAxisSize.min,
        spacing: TpSpacing.s3,
        children: [
          _ForBotButtonBlock(
            text: protoForBotTokenText,
            hint: _forBotHintToken,
          ),
          _DoneButton(),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s4,
            TpSpacing.s4,
            0,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(TpRadius.xl),
            ),
            child: Padding(
              padding: const EdgeInsets.all(TpSpacing.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TpSpacing.s3,
                children: [
                  Row(
                    children: [
                      Icon(
                        CupertinoIcons.lock_shield_fill,
                        color: scheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: TpSpacing.s2),
                      Expanded(
                        child: Text(
                          '存取權杖',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        _onlyOnce,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SelectableText(
                    _token,
                    key: const ValueKey('proto-token'),
                    style: _mono(
                      theme.textTheme.titleMedium,
                    )?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                  TpFilledButton(
                    label: '複製存取權杖',
                    onPressed: () => unawaited(
                      copyWithNotice(context, _token, notice: '已複製存取權杖'),
                    ),
                  ),
                  Text(
                    _tokenReminder,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const TpSettingsGroup(
          children: [
            TpSettingsRow(
              title: '網址',
              subtitle: _url,
              trailing: BotCopyButton(
                text: _url,
                tooltip: '複製網址',
                notice: '已複製網址',
              ),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: TpSpacing.s7),
          child: _Footnote('兩個都填進 Bot 的連線設定，就完成了。'),
        ),
      ],
    );
  }
}

class _LoginListVariant extends StatelessWidget {
  const _LoginListVariant();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      title: '用 Tripline 帳號登入',
      children: [
        ThirdPartyIntro('在 Bot 的連線設定加入這個網址，連線時用 Tripline 帳號登入。'),
        TpSettingsGroup(
          title: '網址',
          children: [
            BotCopyableText(
              text: _url,
              textKey: ValueKey('proto-url'),
              tooltip: '複製網址',
              notice: '已複製網址',
            ),
          ],
        ),
        _ForBotRow(text: protoForBotLoginText, hint: _forBotHintLogin),
      ],
    );
  }
}

class _LoginStepsVariant extends StatelessWidget {
  const _LoginStepsVariant();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      title: '接上新的 Bot',
      doneInBar: false,
      bottom: _DoneButton(),
      children: [
        _Hero(
          icon: CupertinoIcons.person_crop_circle_badge_checkmark,
          title: '最後一步：在 Bot 那邊登入',
        ),
        _StepCard(
          number: 1,
          title: '在 Bot 的連線設定加入網址',
          children: [
            BotCopyableText(
              text: _url,
              textKey: ValueKey('proto-url'),
              tooltip: '複製網址',
              notice: '已複製網址',
              boxed: true,
            ),
          ],
        ),
        _StepCard(number: 2, title: '連線時用 Tripline 帳號登入，按同意'),
        _StepCard(
          number: 3,
          title: '不知道從哪裡加？問你的 Bot',
          children: [
            _ForBotButtonBlock(
              text: protoForBotLoginText,
              hint: _forBotHintLogin,
            ),
          ],
        ),
      ],
    );
  }
}

class _LoginSingleUrlVariant extends StatelessWidget {
  const _LoginSingleUrlVariant();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Page(
      title: '用 Tripline 帳號登入',
      children: [
        const SizedBox(height: TpSpacing.s6),
        const _Hero(
          icon: CupertinoIcons.link,
          title: '把這個網址交給 Bot',
          subtitle: '連線時會要求登入 Tripline。',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TpSpacing.s3,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(TpRadius.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TpSpacing.s5,
                    vertical: TpSpacing.s4,
                  ),
                  child: SelectableText(
                    _url,
                    key: const ValueKey('proto-url'),
                    textAlign: TextAlign.center,
                    style: _mono(theme.textTheme.bodyLarge),
                  ),
                ),
              ),
              const SizedBox(height: TpSpacing.s2),
              TpFilledButton(
                label: '複製網址',
                onPressed: () =>
                    unawaited(copyWithNotice(context, _url, notice: '已複製網址')),
              ),
              const _ForBotButtonBlock(
                text: protoForBotLoginText,
                hint: _forBotHintLogin,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
