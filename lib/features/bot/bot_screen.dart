/// Bot 頁：已登入時是「我的 Bot」清單與「接上新的 Bot」；未登入只有說明卡與登入。
///
/// 詞彙依 GLOSSARY「第三方存取」：存取範圍、行程範圍、公開 MCP（ADR-0014、ADR-0015）。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/providers.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/my_bot.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_filled_button.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_tag.dart';
import '../account/third_party_access_widgets.dart';
import 'bot_widgets.dart';
import 'my_bot_detail_screen.dart';
import 'my_bot_presentation.dart';
import 'my_bots_provider.dart';

class BotScreen extends ConsumerStatefulWidget {
  const BotScreen({super.key});

  @override
  ConsumerState<BotScreen> createState() => _BotScreenState();
}

class _BotScreenState extends ConsumerState<BotScreen> {
  final Set<String> _revokedKeys = {};

  void _connectNew() {
    unawaited(context.push<void>('/bot/connect'));
  }

  Future<void> _openDetail(MyBot bot) async {
    final revoked = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => MyBotDetailScreen(bot: bot)),
    );
    if (revoked != true || !mounted) return;
    setState(() => _revokedKeys.add(bot.key));
    ref.invalidate(myBotsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = ref.watch(authStateProvider).value != null;
    return TpRootScaffold(
      header: TpRootHeaderConfig(
        title: const Text('Bot'),
        titleMode: TpRootTitleMode.large,
        showAccount: loggedIn,
      ),
      body: TpRootScrollView(
        onRefresh: loggedIn ? () => ref.refresh(myBotsProvider.future) : null,
        slivers: [
          SliverToBoxAdapter(
            child: AppAdaptiveContent(
              maxWidth: AppContentWidth.form,
              contentKey: const ValueKey('bot-content'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: loggedIn
                    ? [
                        _MyBotsSection(
                          hiddenKeys: _revokedKeys,
                          onOpen: (bot) => unawaited(_openDetail(bot)),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            TpSpacing.s4,
                            0,
                            TpSpacing.s4,
                            TpSpacing.s2,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TpFilledButton(
                              key: const ValueKey('bot-connect-new'),
                              label: '接上新的 Bot',
                              onPressed: _connectNew,
                            ),
                          ),
                        ),
                      ]
                    : [
                        _IntroCard(
                          actions: [
                            TpFilledButton(
                              key: const ValueKey('bot-login'),
                              label: '登入',
                              onPressed: () => context.go(
                                '/welcome?redirect_after=${Uri.encodeComponent('/bot')}',
                              ),
                            ),
                          ],
                        ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyBotsSection extends ConsumerWidget {
  const _MyBotsSection({required this.hiddenKeys, required this.onOpen});

  final Set<String> hiddenKeys;
  final ValueChanged<MyBot> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(myBotsProvider)
        .when(
          loading: () => const SizedBox(
            height: 200,
            child: AppListLoadingSkeleton(
              key: ValueKey('my-bots-loading'),
              itemCount: 2,
            ),
          ),
          error: (error, stackTrace) => Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: ThirdPartyErrorPanel(
              message: '無法載入我的 Bot',
              onRetry: () => ref.invalidate(myBotsProvider),
            ),
          ),
          data: (bots) {
            final visible = [
              for (final bot in bots)
                if (!hiddenKeys.contains(bot.key)) bot,
            ];
            final now = DateTime.now();
            return TpSettingsGroup(
              title: '我的 Bot',
              children: visible.isEmpty
                  ? const [
                      TpSettingsRow(
                        key: ValueKey('my-bots-empty'),
                        title: '還沒有接上任何 Bot',
                        subtitle:
                            '按「接上新的 Bot」，選用 Tripline 帳號登入或用存取權杖，照步驟設定好，它就會出現在這裡。',
                      ),
                    ]
                  : [
                      for (final bot in visible)
                        _MyBotRow(bot: bot, now: now, onTap: () => onOpen(bot)),
                    ],
            );
          },
        );
  }
}

class _MyBotRow extends StatelessWidget {
  const _MyBotRow({required this.bot, required this.now, required this.onTap});

  final MyBot bot;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final presentation = bot.present(now);
    return TpSettingsRow(
      key: ValueKey('my-bot-row-${bot.key}'),
      title: bot.name,
      tags: [
        TpTag(label: presentation.kindLabel),
        if (bot.isExpiringSoon(now)) const BotExpiringTag(),
      ],
      subtitle: presentation.listSubtitle,
      onTap: onTap,
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s2,
      ),
      child: TpGroupedSurface(
        key: const ValueKey('bot-intro-card'),
        children: [
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.sparkles,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: TpSpacing.s2),
                    Expanded(
                      child: Text(
                        '讓你的 Bot 管理行程',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TpSpacing.s2),
                Text(
                  'Tripline 不內建 AI。用 Tripline 帳號登入或存取權杖把你的 Bot（例如 Claude、MuseBot）接上 Tripline，'
                  '它就能以你的身分查看與編輯行程、做健檢、整理筆記，改動立即生效。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TpSpacing.s4),
                Wrap(
                  spacing: TpSpacing.s2,
                  runSpacing: TpSpacing.s2,
                  children: actions,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
