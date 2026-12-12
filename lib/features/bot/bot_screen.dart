/// Bot 頁：已登入時最上方是「我的 Bot」清單與「接上新的 Bot」，接入說明在下方預設收合；
/// 未登入只有說明卡、登入與接入說明。
///
/// 詞彙依 GLOSSARY「第三方存取」：存取範圍、行程範圍、公開 MCP（ADR-0014、ADR-0015）。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/providers.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/access_token.dart';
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

const _tokenPlaceholder = '<你的存取權杖>';
const _accessTokenIdleDays = 90;

class BotScreen extends ConsumerStatefulWidget {
  const BotScreen({super.key});

  @override
  ConsumerState<BotScreen> createState() => _BotScreenState();
}

class _BotScreenState extends ConsumerState<BotScreen> {
  final Set<String> _revokedKeys = {};
  bool _guideExpanded = false;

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
                        TpSettingsGroup(
                          children: [
                            Semantics(
                              key: const ValueKey('bot-guide-toggle'),
                              expanded: _guideExpanded,
                              child: TpSettingsRow(
                                title: '接入說明',
                                subtitle: '公開 MCP 網址、兩種連線方式與存取範圍',
                                trailing: Icon(
                                  _guideExpanded
                                      ? CupertinoIcons.chevron_up
                                      : CupertinoIcons.chevron_down,
                                  size: 16,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                                onTap: () => setState(
                                  () => _guideExpanded = !_guideExpanded,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_guideExpanded) ..._guideSections(),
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
                        ..._guideSections(),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _guideSections() => [
    _GuideSection(
      id: 'url',
      title: '公開 MCP 網址',
      children: [
        const _Paragraph('每種工具都填這個網址：'),
        BotCopyableText(
          textKey: const ValueKey('bot-guide-mcp-url'),
          text: kPublicMcpUrl,
          monospace: true,
          boxed: true,
        ),
        const _Paragraph('存取權杖與登入授權都只能用在這個網址，不能拿來呼叫 Tripline 其他 API。'),
      ],
    ),
    _GuideSection(
      id: 'oauth',
      title: '登入授權（OAuth）',
      children: [
        const _Paragraph(
          '適合支援 MCP 登入授權的 AI 助理，例如 Claude、ChatGPT。'
          '不用複製權杖，可隨時在「我的 Bot」撤銷。',
        ),
        const BotListItems.numbered([
          '在 Bot 的連接器或 MCP 設定加入上面的公開 MCP 網址，不必填 client ID 或 secret。',
          '連線時會跳出 Tripline 登入，登入後確認要給的存取範圍與行程範圍，按同意。',
          '完成後它會出現在「我的 Bot」。',
        ]),
      ],
    ),
    _GuideSection(
      id: 'access-token',
      title: '存取權杖',
      children: [
        const _Paragraph(
          '適合只能填固定 header 的 Bot 或自動化工具，例如 MuseBot、群組聊天 bot、自己寫的腳本。',
        ),
        const BotListItems.numbered([
          '建立一組存取權杖，複製只顯示一次的明文。',
          '在 Bot 的 MCP 設定填公開 MCP 網址，並在每個請求帶上這個 header，把 $_tokenPlaceholder 換成剛才複製的明文：',
        ]),
        BotCopyableText(
          monospace: true,
          boxed: true,
          textKey: const ValueKey('bot-guide-auth-header'),
          text: 'Authorization: Bearer $_tokenPlaceholder',
        ),
        const _Paragraph('範例：常見的 mcp.json 格式'),
        BotCopyableText(
          monospace: true,
          boxed: true,
          textKey: const ValueKey('bot-guide-mcp-json-example'),
          text: mcpJsonExample(_tokenPlaceholder),
        ),
        const _Paragraph('權杖以明文存在 Bot 的設定裡，請只讓信任的人存取那台主機與設定檔。'),
      ],
    ),
    TpSettingsGroup(
      title: '存取範圍',
      children: [
        for (final scope in kAccessScopes)
          TpSettingsRow(
            title: accessScopeLabel(scope),
            subtitle: accessScopeDetail(scope),
          ),
      ],
    ),
    const AccessScopeFootnote(),
    const _GuideSection(
      id: 'trip-range',
      title: '行程範圍',
      children: [
        _Paragraph('行程範圍可選「全部行程」（含之後新建或加入的行程）或「指定行程」。'),
        _Paragraph('第三方工具看不到其他成員的 email 與緊急聯絡人電話，只看得到顯示名稱；你自己的資料照常提供。'),
      ],
    ),
    const _GuideSection(
      id: 'expiry',
      title: '有效期限',
      children: [
        BotListItems.bulleted([
          '存取權杖預設 $kAccessTokenDefaultExpiryDays 天到期，'
              '最長 $kAccessTokenMaxExpiryDays 天，不能設成永不過期。',
          '連續 $_accessTokenIdleDays 天沒有使用會自動失效。',
          '剩 $kBotExpiringSoonDays 天內會標「即將到期」，可重新建立，用同一組設定建立新的，再把新明文換進工具設定。',
          '撤銷立即失效，無法復原。',
        ]),
      ],
    ),
    const Padding(
      padding: EdgeInsets.symmetric(horizontal: TpSpacing.s4),
      child: GroupBotWarning(hasWriteScope: true),
    ),
    const _GuideSection(
      id: 'group-risk',
      title: '群組 bot 的風險',
      children: [
        BotListItems.bulleted([
          '給群組 bot 用時，只勾「查看行程」，行程範圍選「指定行程」。',
          '每個 bot 各建一組存取權杖，不再使用或懷疑外流就立刻撤銷。',
        ]),
      ],
    ),
  ];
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
                        subtitle: '按「接上新的 Bot」，用登入授權或存取權杖讓你的 Bot 以你的身分查看與編輯行程。',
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
                  'Tripline 不內建 AI。用登入授權或存取權杖把你的 Bot（例如 Claude、MuseBot）接上公開 MCP，'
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

class _GuideSection extends StatelessWidget {
  const _GuideSection({
    required this.id,
    required this.title,
    required this.children,
  });

  final String id;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: ValueKey('bot-guide-$id'),
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s3,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s3,
              0,
              TpSpacing.s3,
              TpSpacing.s2,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          TpGroupedSurface(
            children: [
              Padding(
                padding: const EdgeInsets.all(TpSpacing.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TpSpacing.s3,
                  children: children,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}
