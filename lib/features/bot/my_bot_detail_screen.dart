/// 我的 Bot 詳情：類型、時間、完整存取範圍與行程清單；可撤銷，存取權杖另可重新建立。
///
/// 撤銷成功時以 `true` pop，清單據此把這一筆藏起來。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/error_message.dart';
import '../../models/access_token.dart';
import '../../models/my_bot.dart';
import '../../models/oauth.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_tag.dart';
import '../account/account_display.dart';
import '../account/third_party_access_widgets.dart';
import '../trips/trips_list_screen.dart';

/// 單一 Bot（存取權杖或登入授權）的詳情。
class MyBotDetailScreen extends ConsumerStatefulWidget {
  const MyBotDetailScreen({super.key, required this.bot});

  final MyBot bot;

  @override
  ConsumerState<MyBotDetailScreen> createState() => _MyBotDetailScreenState();
}

class _MyBotDetailScreenState extends ConsumerState<MyBotDetailScreen> {
  bool _revoking = false;
  String? _errorText;

  Future<void> _revoke() async {
    final bot = widget.bot;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '撤銷「${bot.name}」？',
      message: '「${bot.name}」會立即失去存取權，已經貼在工具裡的設定會失效，無法復原。',
      confirmLabel: '撤銷',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _revoking = true;
      _errorText = null;
    });
    try {
      final repository = ref.read(accountRepositoryProvider);
      switch (bot) {
        case AccessTokenBot(:final token):
          await repository.revokeAccessToken(token.id);
        case LoginAuthorizationBot(:final app):
          await repository.revokeConnectedApp(app.clientId);
      }
      if (!mounted) return;
      showAppNotice(context, '已撤銷「${bot.name}」');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _revoking = false;
        _errorText = userFacingApiError(error, fallback: '撤銷失敗，請稍後再試');
      });
    }
  }

  Future<void> _recreate(AccessToken token) async {
    final originalRevoked = await context.push<bool>(
      '/bot/connect?from=${Uri.encodeQueryComponent(token.id)}',
    );
    if (originalRevoked == null || !mounted) return;
    Navigator.of(context).pop(originalRevoked);
  }

  @override
  Widget build(BuildContext context) {
    final bot = widget.bot;
    final theme = Theme.of(context);
    final expiringSoon = bot.isExpiringSoon(DateTime.now());
    final tripRange = bot.tripRange;
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(bot.name)),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.form,
        contentKey: const ValueKey('my-bot-detail-content'),
        child: ListView(
          padding: const EdgeInsets.only(bottom: TpSpacing.s8),
          children: [
            if (_errorText != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TpSpacing.s4,
                  TpSpacing.s3,
                  TpSpacing.s4,
                  0,
                ),
                child: ThirdPartyErrorPanel(
                  message: _errorText!,
                  onRetry: _revoking ? null : () => unawaited(_revoke()),
                ),
              ),
            TpSettingsGroup(
              children: [
                TpSettingsRow(title: '類型', value: bot.kindLabel),
                ...switch (bot) {
                  AccessTokenBot(:final token) => [
                    TpSettingsRow(
                      title: '存取權杖',
                      value: '••••${token.tokenHint}',
                    ),
                    TpSettingsRow(
                      title: '建立於',
                      value: humanAccountTime(token.createdAt),
                    ),
                    TpSettingsRow(
                      title: '到期日',
                      value: humanAccountTime(token.expiresAt),
                      trailing: expiringSoon
                          ? const TpTag(label: '即將到期', emphasized: true)
                          : null,
                    ),
                    TpSettingsRow(
                      title: '最後使用',
                      value: token.lastUsedAt == null
                          ? '尚未使用'
                          : humanAccountTime(token.lastUsedAt!),
                    ),
                  ],
                  LoginAuthorizationBot(:final app) => [
                    TpSettingsRow(
                      title: '授權於',
                      value: humanEpochTime(app.grantedAt),
                    ),
                  ],
                },
              ],
            ),
            if (expiringSoon)
              _Footnote(
                '這組存取權杖快到期了。用「重新建立」做一組新的，再把新的設定換進工具。',
                style: theme.textTheme.bodySmall,
              ),
            switch (bot) {
              LoginAuthorizationBot(:final app) when !app.isMcp =>
                TpSettingsGroup(
                  title: '存取範圍',
                  children: [
                    for (final scope in app.scopes)
                      TpSettingsRow(title: oauthScopeLabel(scope)),
                  ],
                ),
              _ => AccessScopeGroup(scopes: bot.scopes),
            },
            if (tripRange != null)
              if (tripRange.isAll)
                _TripRangeGroup(_tripRangeRows(tripRange, const []))
              else
                ref
                    .watch(myTripsProvider)
                    .when(
                      loading: () => SizedBox(
                        height: 120,
                        child: AppListLoadingSkeleton(
                          key: const ValueKey('my-bot-trips-loading'),
                          itemCount: tripRange.tripIds.length.clamp(1, 3),
                        ),
                      ),
                      error: (error, stackTrace) => Padding(
                        padding: const EdgeInsets.all(TpSpacing.s4),
                        child: ThirdPartyErrorPanel(
                          message: '無法載入行程名稱',
                          onRetry: () => ref.invalidate(myTripsProvider),
                        ),
                      ),
                      data: (trips) =>
                          _TripRangeGroup(_tripRangeRows(tripRange, trips)),
                    ),
            const AccessScopeFootnote(),
            TpSettingsGroup(
              children: [
                if (bot case AccessTokenBot(:final token))
                  TpSettingsRow(
                    key: const ValueKey('my-bot-recreate'),
                    title: '重新建立',
                    onTap: _revoking ? null : () => unawaited(_recreate(token)),
                  ),
                TpSettingsRow(
                  key: const ValueKey('my-bot-revoke'),
                  title: '撤銷',
                  destructive: true,
                  trailing: _revoking
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        )
                      : null,
                  onTap: _revoking ? null : () => unawaited(_revoke()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 行程範圍一列一個行程；讀不到名稱的（例如已被移出）合成一列只報數量。
List<String> _tripRangeRows(TripRange range, List<TripSummary> trips) {
  if (range.isAll) return const ['全部行程'];
  if (range.tripIds.isEmpty) return const ['沒有行程'];
  final names = {
    for (final trip in trips) trip.tripId: trip.title ?? trip.name,
  };
  final known = [
    for (final id in range.tripIds)
      if (names[id] != null) names[id]!,
  ];
  final unknown = range.tripIds.length - known.length;
  return [
    ...known,
    if (unknown > 0) known.isEmpty ? '$unknown 個行程' : '另有 $unknown 個行程',
  ];
}

class _TripRangeGroup extends StatelessWidget {
  const _TripRangeGroup(this.labels);

  final List<String> labels;

  @override
  Widget build(BuildContext context) => TpSettingsGroup(
    title: '行程範圍',
    children: [for (final label in labels) TpSettingsRow(title: label)],
  );
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text, {required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s7,
        0,
        TpSpacing.s7,
        TpSpacing.s3,
      ),
      child: Text(
        text,
        style: style?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
