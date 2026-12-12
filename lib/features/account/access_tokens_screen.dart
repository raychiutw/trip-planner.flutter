/// 存取權杖頁：列表、詳情與撤銷。建立改走 Bot 分頁的「接上新的 Bot」（`/bot/connect`）。
///
/// 存取權杖讓只能帶固定 header 的第三方工具以使用者身分存取公開 MCP（ADR-0014）。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/error_message.dart';
import '../../models/access_token.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_settings_group.dart';
import '../trips/trips_list_screen.dart';
import 'account_display.dart';
import 'third_party_access_widgets.dart';

/// 目前有效的存取權杖（GET /account/access-tokens）。
final accessTokensProvider = FutureProvider<List<AccessToken>>((ref) {
  return ref.watch(accountRepositoryProvider).fetchAccessTokens();
});

/// 行程名稱只用來把行程範圍的 id 換成名字；讀不到時 [tripRangeLabel] 退回只報數量，
/// 不另畫 loading／error（內容本體是存取權杖，不是行程清單）。
List<TripSummary> _knownTrips(WidgetRef ref) =>
    ref.watch(myTripsProvider).value ?? const [];

DateTime? _parseTime(String raw) => DateTime.tryParse(raw)?.toLocal();

String _expiryLabel(AccessToken token) {
  final expiresAt = _parseTime(token.expiresAt);
  if (expiresAt == null) return '';
  final days = expiresAt.difference(DateTime.now()).inDays;
  return days < 1 ? '今天到期' : '剩 $days 天';
}

String _lastUsedLabel(String? lastUsedAt) =>
    lastUsedAt == null ? '尚未使用' : humanAccountTime(lastUsedAt);

String _maskedToken(AccessToken token) => 'tripline_pat_••••${token.tokenHint}';

/// 存取權杖列表。
class AccessTokensScreen extends ConsumerWidget {
  const AccessTokensScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokensAsync = ref.watch(accessTokensProvider);
    final trips = _knownTrips(ref);
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: const Text('存取權杖')),
      body: tokensAsync.when(
        loading: () => const AppListLoadingSkeleton(
          key: ValueKey('access-tokens-loading'),
          itemCount: 3,
        ),
        error: (error, stackTrace) => ListView(
          padding: const EdgeInsets.all(TpSpacing.s4),
          children: [
            ThirdPartyErrorPanel(
              message: '無法載入存取權杖',
              onRetry: () => ref.invalidate(accessTokensProvider),
            ),
          ],
        ),
        data: (tokens) => RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(accessTokensProvider);
            try {
              await ref.read(accessTokensProvider.future);
            } on Object {
              // 錯誤由 provider 的 error 狀態呈現，這裡只結束轉圈。
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: TpSpacing.s8),
            children: [
              const ThirdPartyIntro(
                '存取權杖讓 MuseBot 這類只能帶固定 header 的工具以你的身分存取行程，'
                '只能用在公開 MCP，可隨時撤銷。',
              ),
              if (tokens.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(TpSpacing.s8),
                  child: Center(child: Text('還沒有存取權杖')),
                )
              else
                TpSettingsGroup(
                  title: '使用中',
                  children: [
                    for (final token in tokens)
                      TpSettingsRow(
                        key: Key('access-token-row-${token.id}'),
                        leading: const Icon(CupertinoIcons.lock_shield),
                        title: token.name,
                        subtitle:
                            '${accessScopeSummary(token.scopes)} · '
                            '${tripRangeLabel(token.tripRange, trips)}\n'
                            '${_expiryLabel(token)} · '
                            '${token.lastUsedAt == null ? '尚未使用' : '上次使用 ${_lastUsedLabel(token.lastUsedAt)}'}',
                        onTap: () => unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  AccessTokenDetailScreen(token: token),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 存取權杖詳情：末四碼、時間、存取範圍、行程範圍與撤銷。
class AccessTokenDetailScreen extends ConsumerStatefulWidget {
  const AccessTokenDetailScreen({super.key, required this.token});

  final AccessToken token;

  @override
  ConsumerState<AccessTokenDetailScreen> createState() =>
      _AccessTokenDetailScreenState();
}

class _AccessTokenDetailScreenState
    extends ConsumerState<AccessTokenDetailScreen> {
  bool _revoking = false;
  String? _errorText;

  Future<void> _revoke() async {
    final token = widget.token;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '撤銷「${token.name}」？',
      message: '使用這組存取權杖的第三方工具會立即無法存取你的行程。這項操作無法復原。',
      confirmLabel: '撤銷',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _revoking = true;
      _errorText = null;
    });
    try {
      await ref.read(accountRepositoryProvider).revokeAccessToken(token.id);
      if (!mounted) return;
      ref.invalidate(accessTokensProvider);
      showAppNotice(context, '已撤銷「${token.name}」');
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _revoking = false;
        _errorText = userFacingApiError(error, fallback: '撤銷存取權杖失敗，請稍後再試');
      });
    }
  }

  String _date(String raw) {
    final parsed = _parseTime(raw);
    return parsed == null ? raw : formatAppFullDate(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.token;
    final trips = _knownTrips(ref);
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(token.name)),
      body: ListView(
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
              TpSettingsRow(title: '存取權杖', value: _maskedToken(token)),
              TpSettingsRow(title: '建立於', value: _date(token.createdAt)),
              TpSettingsRow(title: '到期日', value: _date(token.expiresAt)),
              TpSettingsRow(
                title: '上次使用',
                value: _lastUsedLabel(token.lastUsedAt),
              ),
            ],
          ),
          AccessScopeGroup(scopes: token.scopes),
          TpSettingsGroup(
            title: '行程範圍',
            children: [
              TpSettingsRow(title: tripRangeLabel(token.tripRange, trips)),
            ],
          ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                key: const Key('access-token-revoke'),
                title: '撤銷存取權杖',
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
    );
  }
}
