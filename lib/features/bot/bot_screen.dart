/// Bot 頁：讓使用者的第三方工具（Bot）透過公開 MCP 管理行程的接入說明。
///
/// 詞彙依 GLOSSARY「第三方存取」：存取範圍、行程範圍、公開 MCP（ADR-0014、ADR-0015）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../models/access_token.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_filled_button.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_settings_group.dart';
import '../account/access_tokens_screen.dart';
import '../account/account_sheet.dart';
import '../account/third_party_access_widgets.dart';

const _tokenPlaceholder = '<你的存取權杖>';
const _accessTokenIdleDays = 90;
const _accessTokenSoonDays = 7;

String get _claudeCodeOAuthCommand =>
    'claude mcp add --transport http tripline $kPublicMcpUrl';

String _claudeCodeTokenCommand(String token) =>
    '$_claudeCodeOAuthCommand --header "Authorization: Bearer $token"';

String _museBotMcpJson(String token) =>
    const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'tripline': {
          'url': kPublicMcpUrl,
          'headers': {'Authorization': 'Bearer $token'},
        },
      },
    });

class BotScreen extends ConsumerStatefulWidget {
  const BotScreen({super.key});

  @override
  ConsumerState<BotScreen> createState() => _BotScreenState();
}

class _BotScreenState extends ConsumerState<BotScreen> {
  final _claudeSectionKey = GlobalKey();

  void _createAccessToken() {
    unawaited(
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const AccessTokenCreateScreen(),
        ),
      ),
    );
  }

  void _showClaudeSection() {
    final target = _claudeSectionKey.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      ),
    );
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
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _IntroCard(
                  actions: loggedIn
                      ? [
                          TpFilledButton(
                            key: const ValueKey('bot-create-access-token'),
                            label: '建立存取權杖',
                            onPressed: _createAccessToken,
                          ),
                          TpFilledButton(
                            key: const ValueKey('bot-connect-claude'),
                            label: '用 Claude 連接',
                            tonal: true,
                            onPressed: _showClaudeSection,
                          ),
                        ]
                      : [
                          TpFilledButton(
                            key: const ValueKey('bot-login'),
                            label: '登入',
                            onPressed: () => context.go(
                              '/welcome?redirect_after=${Uri.encodeComponent('/bot')}',
                            ),
                          ),
                        ],
                ),
                _GuideSection(
                  id: 'url',
                  title: '公開 MCP 網址',
                  children: [
                    const _Paragraph('每種工具都填這個網址：'),
                    _CodeBlock(
                      testKey: 'bot-guide-mcp-url',
                      text: kPublicMcpUrl,
                    ),
                    const _Paragraph(
                      '存取權杖與 OAuth 授權都只能用在這個網址，不能拿來呼叫 Tripline 其他 API。',
                    ),
                  ],
                ),
                _GuideSection(
                  id: 'musebot',
                  title: 'MuseBot（存取權杖）',
                  children: [
                    const _Steps([
                      '建立一組存取權杖，複製只顯示一次的明文。',
                      '把下面這段加進 MuseBot 的 mcp.json，把 $_tokenPlaceholder 換成剛才複製的明文。',
                    ]),
                    _CodeBlock(
                      testKey: 'bot-guide-musebot-json',
                      text: _museBotMcpJson(_tokenPlaceholder),
                    ),
                    const _Paragraph(
                      'MuseBot 會把 headers 帶在每個請求上。權杖以明文存在 mcp.json，'
                      '請只讓信任的人存取那台主機與設定檔。',
                    ),
                  ],
                ),
                _GuideSection(
                  key: _claudeSectionKey,
                  id: 'claude',
                  title: 'Claude 連接器（OAuth）',
                  children: [
                    _Steps([
                      '在 Claude 的連接器設定新增自訂連接器，網址填 $kPublicMcpUrl，不必填 client ID 或 secret。',
                      '連線時會開啟 Tripline 的授權頁：登入後確認要給的存取範圍與行程範圍，按同意。',
                    ]),
                    const _Paragraph(
                      '這條路走 OAuth，不需要存取權杖。授權過的工具在「已連結的應用程式」查看與撤銷。',
                    ),
                    if (loggedIn)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          key: const ValueKey('bot-open-connected-apps'),
                          onPressed: () => unawaited(
                            showAccountSheet(context, page: 'connected-apps'),
                          ),
                          child: const Text('查看已連結的應用程式'),
                        ),
                      ),
                  ],
                ),
                _GuideSection(
                  id: 'claude-code',
                  title: 'Claude Code（OAuth 或存取權杖）',
                  children: [
                    const _Paragraph(
                      '用 OAuth：加入後在 Claude Code 輸入 /mcp，依提示開瀏覽器登入 Tripline 並同意。',
                    ),
                    _CodeBlock(
                      testKey: 'bot-guide-claude-code-oauth',
                      text: _claudeCodeOAuthCommand,
                    ),
                    const _Paragraph(
                      '或用存取權杖：以 --header 帶上，把 $_tokenPlaceholder 換成明文。',
                    ),
                    _CodeBlock(
                      testKey: 'bot-guide-claude-code-token',
                      text: _claudeCodeTokenCommand(_tokenPlaceholder),
                    ),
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
                    _Paragraph(
                      '第三方工具看不到其他成員的 email 與緊急聯絡人電話，只看得到顯示名稱；你自己的資料照常提供。',
                    ),
                  ],
                ),
                const _GuideSection(
                  id: 'expiry',
                  title: '有效期限',
                  children: [
                    _Bullets([
                      '存取權杖預設 $kAccessTokenDefaultExpiryDays 天到期，'
                          '最長 $kAccessTokenMaxExpiryDays 天，不能設成永不過期。',
                      '連續 $_accessTokenIdleDays 天沒有使用會自動失效。',
                      '剩 $_accessTokenSoonDays 天內可重新建立，用同一組設定建立新的，再把新明文換進工具設定。',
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
                    _Bullets([
                      '給群組 bot 用時，只勾「查看行程」，行程範圍選「指定行程」。',
                      '每個 bot 各建一組存取權杖，不再使用或懷疑外流就立刻撤銷。',
                    ]),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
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
                  'Tripline 不內建 AI。把 MuseBot、Claude 這類 Bot 接上公開 MCP，'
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
    super.key,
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

class _Steps extends StatelessWidget {
  const _Steps(this.items);

  final List<String> items;

  @override
  Widget build(BuildContext context) =>
      _ListItems(items: items, marker: (index) => '${index + 1}.');
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.items);

  final List<String> items;

  @override
  Widget build(BuildContext context) =>
      _ListItems(items: items, marker: (_) => '•');
}

class _ListItems extends StatelessWidget {
  const _ListItems({required this.items, required this.marker});

  final List<String> items;
  final String Function(int index) marker;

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
              SizedBox(width: 20, child: Text(marker(index), style: style)),
              Expanded(child: Text(items[index], style: style)),
            ],
          ),
      ],
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.testKey, required this.text});

  final String testKey;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                text,
                key: ValueKey(testKey),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'Menlo',
                  fontFamilyFallback: const ['Courier', 'monospace'],
                ),
              ),
            ),
            IconButton(
              tooltip: '複製',
              constraints: const BoxConstraints(
                minWidth: TpSpacing.tapMin,
                minHeight: TpSpacing.tapMin,
              ),
              icon: const Icon(CupertinoIcons.doc_on_doc, size: 18),
              onPressed: () => unawaited(copyWithNotice(context, text)),
            ),
          ],
        ),
      ),
    );
  }
}
