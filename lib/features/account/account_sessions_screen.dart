/// Account sessions settings screen.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/error_message.dart';
import '../../api/providers.dart';
import '../../app/logout_confirm.dart';
import '../../app/adaptive.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/user.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_activity_indicator.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_settings_group.dart';
import '../offline/offline_sync.dart';
import 'account_display.dart';
import 'session_revoke.dart';
import '../../ui/tp_button.dart';

/// 登入裝置清單 provider（GET /account/sessions）。
final accountSessionsProvider =
    AsyncNotifierProvider<AccountSessionsNotifier, AccountSessionsPage>(
      AccountSessionsNotifier.new,
    );

class AccountSessionsNotifier extends AsyncNotifier<AccountSessionsPage> {
  @override
  Future<AccountSessionsPage> build() =>
      ref.watch(accountRepositoryProvider).fetchAccountSessions();

  /// 登出目前這台以外的所有裝置；失敗會丟出，清單不變。
  Future<void> revokeOthers({String? password}) async {
    await ref
        .read(accountRepositoryProvider)
        .revokeOtherAccountSessions(password: password);
    final page = state.value;
    if (page == null) return;
    state = AsyncData(
      AccountSessionsPage(
        currentSid: page.currentSid,
        sessions: [
          for (final session in page.sessions)
            if (session.isCurrent) session,
        ],
      ),
    );
  }
}

const _revokeOthersFailedMessage = '登出其他裝置失敗，其他裝置可能仍保持登入。';

typedef _RevokeResult = ({bool revoked, String? error});

typedef _RevokeSession =
    Future<_RevokeResult> Function(
      BuildContext context,
      AccountSession session,
      VoidCallback onVerified,
    );

/// 登入裝置管理頁。
class AccountSessionsScreen extends ConsumerStatefulWidget {
  const AccountSessionsScreen({super.key});

  @override
  ConsumerState<AccountSessionsScreen> createState() =>
      _AccountSessionsScreenState();
}

class _AccountSessionsScreenState extends ConsumerState<AccountSessionsScreen> {
  String? _busySessionSid;
  String? _mutationError;
  bool _verifyingOthers = false;
  bool _revokingOthers = false;
  bool _revokeOthersFailed = false;

  @override
  Widget build(BuildContext context) {
    final sessionsAsync = ref.watch(accountSessionsProvider);
    final currentUser = ref.watch(authStateProvider).value;

    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: const Text('登入裝置')),
      body: sessionsAsync.when(
        loading: () =>
            const AppListLoadingSkeleton(key: Key('account-sessions-loading')),
        error: (error, stackTrace) => _SessionsLoadError(
          onRetry: () => ref.invalidate(accountSessionsProvider),
        ),
        data: (page) => _SessionsList(
          sessions: page.sessions,
          currentUserEmail: currentUser?.email,
          busySessionSid: _busySessionSid,
          mutationError: _mutationError,
          onRetry: () => ref.invalidate(accountSessionsProvider),
          onRefresh: () async {
            ref.invalidate(accountSessionsProvider);
            // 等資料回來才收起轉圈；失敗時由 provider 的 error 狀態呈現。
            try {
              await ref.read(accountSessionsProvider.future);
            } on Object {
              // 錯誤畫面會接手，這裡只需結束轉圈。
            }
          },
          onRevoke: _revokeSession,
          online: ref.watch(deviceOnlineProvider),
          verifyingOthers: _verifyingOthers,
          revokingOthers: _revokingOthers,
          revokeOthersFailed: _revokeOthersFailed,
          onRevokeOthers: _confirmRevokeOthers,
          onRetryRevokeOthers: _revokeOthers,
          onOpenMyBots: () => _leaveTo('/bot'),
          onLogout: () => _confirmLogout(context, ref),
        ),
      ),
    );
  }

  void _leaveTo(String location) {
    final router = GoRouter.maybeOf(context);
    TpLargeSheetNavigationScope.maybeOf(context)?.onClose();
    router?.go(location);
  }

  Future<_RevokeResult> _revokeSession(
    BuildContext detailContext,
    AccountSession session,
    VoidCallback onVerified,
  ) async {
    setState(() {
      _mutationError = null;
      _revokeOthersFailed = false;
    });
    try {
      final outcome = await verifyAndRevokeSessions(
        detailContext,
        ref,
        target: session.uaSummary ?? '此裝置',
        confirmLabel: '登出',
        failureMessage: '登出此裝置失敗，該裝置可能仍保持登入。',
        revoke: (password) => ref
            .read(accountRepositoryProvider)
            .revokeAccountSession(session.sid, password: password),
        onVerified: () {
          onVerified();
          if (mounted) setState(() => _busySessionSid = session.sid);
        },
      );
      if (!mounted) return (revoked: false, error: null);
      switch (outcome) {
        case SessionRevokeOutcome.revoked:
          ref.invalidate(accountSessionsProvider);
          showAppNotice(context, '已登出該裝置');
          return (revoked: true, error: null);
        case SessionRevokeOutcome.setPassword:
          _leaveTo('/login/forgot');
        case SessionRevokeOutcome.cancelled:
          break;
      }
      return (revoked: false, error: null);
    } catch (error) {
      final message = _errorMessage(error);
      if (mounted) setState(() => _mutationError = message);
      return (revoked: false, error: message);
    } finally {
      if (mounted) setState(() => _busySessionSid = null);
    }
  }

  Future<void> _confirmRevokeOthers() async {
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '登出其他所有裝置？',
      message: '目前裝置不受影響。其他登入過的瀏覽器 / 手機都會立即跳回登入畫面。',
      confirmLabel: '登出全部',
    );
    if (confirmed && mounted) await _revokeOthers();
  }

  Future<void> _revokeOthers() async {
    if (_verifyingOthers || _revokingOthers) return;
    setState(() {
      _verifyingOthers = true;
      _revokeOthersFailed = false;
      _mutationError = null;
    });
    SessionRevokeOutcome? outcome;
    try {
      outcome = await verifyAndRevokeSessions(
        context,
        ref,
        target: '其他所有裝置',
        confirmLabel: '登出全部',
        failureMessage: _revokeOthersFailedMessage,
        revoke: (password) => ref
            .read(accountSessionsProvider.notifier)
            .revokeOthers(password: password),
        onVerified: () => setState(() => _revokingOthers = true),
      );
    } on Object {
      outcome = null;
    }
    if (!mounted) return;
    setState(() {
      _verifyingOthers = false;
      _revokingOthers = false;
      _revokeOthersFailed = outcome == null;
    });
    if (outcome == SessionRevokeOutcome.revoked) {
      showAppNotice(context, '已登出其他所有裝置');
    } else if (outcome == SessionRevokeOutcome.setPassword) {
      _leaveTo('/login/forgot');
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final shouldLogout = await confirmLogout(context, ref);
    if (shouldLogout && mounted) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }

  String _errorMessage(Object error) =>
      userFacingApiError(error, fallback: '登出裝置失敗，請稍後再試');
}

class _SessionsList extends StatelessWidget {
  const _SessionsList({
    required this.sessions,
    required this.currentUserEmail,
    required this.busySessionSid,
    required this.mutationError,
    required this.onRetry,
    required this.onRefresh,
    required this.onRevoke,
    required this.online,
    required this.verifyingOthers,
    required this.revokingOthers,
    required this.revokeOthersFailed,
    required this.onRevokeOthers,
    required this.onRetryRevokeOthers,
    required this.onOpenMyBots,
    required this.onLogout,
  });

  final List<AccountSession> sessions;
  final String? currentUserEmail;
  final String? busySessionSid;
  final String? mutationError;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;
  final _RevokeSession onRevoke;
  final bool online;
  final bool verifyingOthers;
  final bool revokingOthers;
  final bool revokeOthersFailed;
  final VoidCallback onRevokeOthers;
  final VoidCallback onRetryRevokeOthers;
  final VoidCallback onOpenMyBots;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final canRevokeOthers =
        online && !verifyingOthers && !revokingOthers && busySessionSid == null;
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(TpSpacing.s4),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (currentUserEmail != null) ...[
            _SessionAccountHeader(email: currentUserEmail!),
            const SizedBox(height: TpSpacing.s4),
          ],
          if (mutationError != null) ...[
            _InlineErrorPanel(message: mutationError!, onRetry: onRetry),
            const SizedBox(height: TpSpacing.s4),
          ],
          if (sessions.isEmpty)
            const _EmptySessionsState()
          else
            TpGroupedSurface(
              separatorIndent: 0,
              separatorEndIndent: 0,
              children: [
                for (var index = 0; index < sessions.length; index++)
                  _SessionTile(
                    session: sessions[index],
                    isBusy: busySessionSid == sessions[index].sid,
                    enabled: sessions[index].isCurrent || !revokingOthers,
                    onRevoke: onRevoke,
                  ),
              ],
            ),
          const SizedBox(height: TpSpacing.s4),
          if (sessions.any((session) => !session.isCurrent)) ...[
            if (revokeOthersFailed) ...[
              _InlineErrorPanel(
                message: _revokeOthersFailedMessage,
                onRetry: canRevokeOthers ? onRetryRevokeOthers : null,
              ),
              const SizedBox(height: TpSpacing.s4),
            ],
            _RevokeOthersSection(
              busy: revokingOthers,
              offline: !online,
              onTap: canRevokeOthers ? onRevokeOthers : null,
            ),
          ],
          _SessionsInfoPanel(onOpenMyBots: onOpenMyBots),
          const SizedBox(height: TpSpacing.s4),
          _SessionsFooter(onLogout: onLogout),
        ],
      ),
    );
  }
}

class _RevokeOthersSection extends StatelessWidget {
  const _RevokeOthersSection({
    required this.busy,
    required this.offline,
    required this.onTap,
  });

  final bool busy;
  final bool offline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = busy ? '登出中…' : '登出其他所有裝置';
    return TpFormSection(
      footer: offline ? '目前離線，連線後才能登出其他裝置。' : null,
      children: [
        Semantics(
          key: const Key('account-sessions-revoke-others'),
          container: true,
          button: true,
          enabled: onTap != null,
          liveRegion: busy,
          label: label,
          onTap: onTap,
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            child: TpFormRowLayout(
              label: label,
              emphasized: true,
              enabled: onTap != null,
              labelColor: onTap == null ? null : scheme.error,
              trailing: busy
                  ? TpActivityIndicator(color: scheme.onSurfaceVariant)
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionAccountHeader extends StatelessWidget {
  const _SessionAccountHeader({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '帳號',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s1),
          Text(
            email,
            key: const Key('account-sessions-user-email'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionsInfoPanel extends StatelessWidget {
  const _SessionsInfoPanel({required this.onOpenMyBots});

  final VoidCallback onOpenMyBots;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      key: const Key('account-sessions-oauth-note'),
      padding: const EdgeInsets.all(TpSpacing.s4),
      decoration: BoxDecoration(
        // 說明卡裡有品牌色的連結按鈕；底色用 grouped 那一階，淺色下品牌色對它 4.9:1，
        // 對最高階填充（#D1D1D6）只有 3.62:1，達不到小字 4.5:1（#544 A5）。
        color: colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.all(Radius.circular(TpRadius.md)),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            CupertinoIcons.info_circle,
            color: colorScheme.onSurfaceVariant,
            size: 20,
          ),
          const SizedBox(width: TpSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('第三方工具不受影響', style: theme.textTheme.titleSmall),
                const SizedBox(height: TpSpacing.s1),
                Text(
                  '登出裝置只會移除瀏覽器或手機的登入狀態；接上的 Bot 請到 Bot 分頁的「我的 Bot」管理。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TpSpacing.s2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('account-sessions-my-bots'),
                    onPressed: onOpenMyBots,
                    icon: const Icon(CupertinoIcons.square_grid_2x2, size: 18),
                    label: const Text('前往我的 Bot'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionsFooter extends StatelessWidget {
  const _SessionsFooter({required this.onLogout});

  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return TpGroupedSurface(
      children: [
        ListTile(
          key: const Key('account-sessions-logout'),
          leading: Icon(
            CupertinoIcons.square_arrow_right,
            size: 20,
            color: colorScheme.error,
          ),
          title: Text(
            '登出此帳號',
            style: TextStyle(
              color: colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
          onTap: onLogout,
        ),
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.isBusy,
    required this.enabled,
    required this.onRevoke,
  });

  final AccountSession session;
  final bool isBusy;
  final bool enabled;
  final _RevokeSession onRevoke;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: Key('account-session-row-${session.sid}'),
      onTap: enabled ? () => _showDetails(context) : null,
      leading: Icon(
        session.isCurrent
            ? CupertinoIcons.device_phone_portrait
            : CupertinoIcons.device_laptop,
        size: 22,
      ),
      title: Text(session.uaSummary ?? '未知裝置'),
      subtitle: Text(_subtitle),
      trailing: session.isCurrent
          ? const _CurrentSessionChip()
          : isBusy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
          : const Icon(CupertinoIcons.chevron_forward, size: 18),
    );
  }

  Future<void> _showDetails(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SessionDetails(
          session: session,
          subtitle: _subtitle,
          initiallyBusy: isBusy,
          onRevoke: onRevoke,
        ),
      ),
    );
  }

  String get _subtitle {
    final parts = <String>[
      if (session.lastSeenAt.isNotEmpty)
        '最近活動：${humanAccountTime(session.lastSeenAt)}',
      if (session.createdAt.isNotEmpty)
        '首次登入：${humanAccountTime(session.createdAt)}',
    ];
    return parts.isEmpty ? '沒有活動時間' : parts.join('\n');
  }
}

class _SessionDetails extends ConsumerStatefulWidget {
  const _SessionDetails({
    required this.session,
    required this.subtitle,
    required this.initiallyBusy,
    required this.onRevoke,
  });

  final AccountSession session;
  final String subtitle;
  final bool initiallyBusy;
  final _RevokeSession onRevoke;

  @override
  ConsumerState<_SessionDetails> createState() => _SessionDetailsState();
}

class _SessionDetailsState extends ConsumerState<_SessionDetails> {
  late bool _isBusy = widget.initiallyBusy;
  bool _verifying = false;
  String? _errorText;

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final online = ref.watch(deviceOnlineProvider);
    final canRevoke = online && !_verifying && !_isBusy;
    return Scaffold(
      key: const ValueKey('account-session-details'),
      appBar: const TpAppBar(role: TpAppBarRole.detail, title: Text('裝置詳情')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s5,
          TpSpacing.s2,
          TpSpacing.s5,
          TpSpacing.s5,
        ),
        children: [
          Text(
            session.uaSummary ?? '未知裝置',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: TpSpacing.s3),
          Text(widget.subtitle),
          if (session.ipHashPrefix != null) ...[
            const SizedBox(height: TpSpacing.s2),
            Text(
              '安全識別碼：${session.ipHashPrefix}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (!session.isCurrent) ...[
            if (_errorText != null) ...[
              const SizedBox(height: TpSpacing.s4),
              _InlineErrorPanel(
                message: _errorText!,
                onRetry: canRevoke ? () => unawaited(_confirmRevoke()) : null,
              ),
            ],
            const SizedBox(height: TpSpacing.s5),
            TpButton(
              key: Key('account-session-revoke-${session.sid}'),
              label: '登出此裝置',
              onPressed: canRevoke ? _confirmRevoke : null,
              icon: CupertinoIcons.square_arrow_right,
              size: TpButtonSize.wide,
              role: TpButtonRole.destructive,
              busy: _isBusy,
            ),
            if (!online) ...[
              const SizedBox(height: TpSpacing.s2),
              Text(
                revokeOfflineMessage,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _confirmRevoke() async {
    final sessionName = widget.session.uaSummary ?? '此裝置';
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '登出 $sessionName？',
      message: '這會立即移除此裝置的登入狀態，之後必須重新登入。這項操作無法復原。',
      confirmLabel: '登出',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _verifying = true;
      _errorText = null;
    });
    final result = await widget.onRevoke(context, widget.session, () {
      if (mounted) setState(() => _isBusy = true);
    });
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _isBusy = false;
      _errorText = result.error;
    });
    if (result.revoked) await Navigator.of(context).maybePop();
  }
}

class _CurrentSessionChip extends StatelessWidget {
  const _CurrentSessionChip();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s2,
        vertical: TpSpacing.s1,
      ),
      decoration: ShapeDecoration(
        color: colorScheme.primaryContainer,
        shape: const StadiumBorder(),
      ),
      child: Text(
        '目前裝置',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _SessionsLoadError extends StatelessWidget {
  const _SessionsLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(TpSpacing.s4),
      children: [_InlineErrorPanel(message: '無法載入登入裝置', onRetry: onRetry)],
    );
  }
}

class _InlineErrorPanel extends StatelessWidget {
  const _InlineErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: TpGroupedSurface(
        color: colorScheme.errorContainer,
        children: [
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  CupertinoIcons.exclamationmark_circle,
                  color: colorScheme.onErrorContainer,
                ),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
                TextButton(
                  key: const Key('account-sessions-retry'),
                  onPressed: onRetry,
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySessionsState extends StatelessWidget {
  const _EmptySessionsState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: TpSpacing.s8),
      child: Center(child: Text('目前沒有登入裝置')),
    );
  }
}
