/// 帳號 hub 畫面：由內容頁右上角 Account sheet 開啟，包含 profile、設定與登出。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_error.dart';
import '../../app/error_message.dart';
import '../../api/auth_repository.dart';
import '../../api/oauth/oauth_providers.dart';
import '../../api/providers.dart';
import '../../app/logout_confirm.dart';
import '../../app/adaptive.dart';
import '../../app/app_version.dart';
import '../../app/external_links.dart';
import '../../models/user.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_dialog.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_tap_target.dart';
import 'account_sessions_screen.dart';
import 'developer_apps_screen.dart';
import 'settings/app_lock_row.dart';
import 'settings/biometric_login_row.dart';
import 'settings/appearance_screen.dart';
import 'settings/change_password_screen.dart';
import 'settings/notifications_screen.dart';
import 'settings/profile_edit_screen.dart';
import 'settings/theme_mode_controller.dart';

/// 帳號統計（GET /account/stats）；每次開啟帳號頁重新取得。
final accountStatsProvider = FutureProvider.autoDispose<AccountStats>((ref) {
  return ref.watch(accountRepositoryProvider).fetchAccountStats();
});

/// 帳號 hub。
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _loadingAccountDeletion = false;

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authStateProvider).value;
    // 未登入（含登出後）由 router redirect 導向 /login，這裡不渲染內容。
    if (currentUser == null) return const SizedBox.shrink();

    return CustomScrollView(
      key: const ValueKey('account-sheet-content'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.zero,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _AccountHero(
                user: currentUser,
                onTap: () => _openSheetPage(context, const ProfileEditScreen()),
              ),
              const _SettingsGroup(),
              _PrivacyAndAccountGroup(
                loadingDeletion: _loadingAccountDeletion,
                onPrivacyPolicy: () =>
                    unawaited(openPrivacyPolicy(ref.read(webThemeProvider)())),
                onDeleteAccount: _confirmDeleteAccount,
              ),
              _LogoutRow(onTap: () => _confirmLogout(context, ref)),
              const _VersionFooter(),
            ]),
          ),
        ),
      ],
    );
  }

  /// 登出前確認，確認才呼叫 authStateProvider.logout()。
  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await confirmLogout(context, ref);
    if (ok) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_loadingAccountDeletion) return;
    setState(() => _loadingAccountDeletion = true);
    try {
      final repository = ref.read(authRepositoryProvider);
      final preview = await repository.fetchAccountDeletionPreview();
      if (!mounted) return;
      setState(() => _loadingAccountDeletion = false);
      final deleted = await _confirmPasswordOrBlock(preview, repository);
      if (deleted != true || !mounted) return;
      final router = GoRouter.maybeOf(context);
      await ref.read(authStateProvider.notifier).accountDeleted();
      if (!mounted) return;
      Navigator.of(context).pop();
      router?.go('/welcome');
    } on Exception catch (error) {
      if (!mounted) return;
      await showAppAlert(
        context,
        title: '無法載入刪除資訊',
        message: error is ApiError
            ? userFacingApiError(error, fallback: '請稍後再試一次。')
            : '請檢查網路連線後再試一次。',
      );
    } finally {
      if (mounted) setState(() => _loadingAccountDeletion = false);
    }
  }

  /// 有密碼：密碼確認對話框；沒有密碼：不送刪除，轉安全刪除說明（現實中不存在，仍須擋住）。
  Future<bool?> _confirmPasswordOrBlock(
    AccountDeletionPreview preview,
    AuthRepository repository,
  ) async {
    if (!preview.hasPassword) {
      final viewHelp = await showAppConfirm(
        context,
        title: '需要重新驗證才能刪除',
        message:
            '此帳號沒有可在 App 內重新驗證的密碼。目前無法在 App 內安全地重新驗證，'
            '因此不會送出刪除要求。你可以查看安全刪除方式，使用註冊信箱提出申請。',
        confirmLabel: '查看安全刪除方式',
      );
      if (viewHelp) {
        unawaited(openAccountDeletionHelp(ref.read(webThemeProvider)()));
      }
      return null;
    }
    return showCupertinoDialog<bool>(
      context: context,
      builder: (context) => _DeleteAccountDialog(
        preview: preview,
        onDelete: (password) => repository.deleteAccount(password: password),
      ),
    );
  }
}

class _VersionFooter extends ConsumerWidget {
  const _VersionFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = ref
        .watch(appVersionProvider)
        .when(
          data: (version) => version.label,
          loading: () => '版本 …',
          error: (_, _) => '版本資訊無法取得',
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s3,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      child: Text(
        label,
        key: const ValueKey('account-version-footer'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AccountHero extends StatelessWidget {
  const _AccountHero({required this.user, required this.onTap});

  final UserInfo user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = _resolveDisplayName(user);
    final email = user.email.trim();
    final subtitle = email.isEmpty ? '帳號資訊與個人資料' : email;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        0,
      ),
      child: TpBrandHeroSurface(
        key: const ValueKey('account-hero'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TpTapTarget(
              key: const ValueKey('account-sheet-profile'),
              onTap: onTap,
              button: true,
              label: '$name，$subtitle',
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: CircleAvatar(
                      radius: 32,
                      backgroundColor: scheme.tintFill,
                      child: Text(
                        name.characters.first.toUpperCase(),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: TpSpacing.s4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _EmailText(
                          subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ExcludeSemantics(
                    child: Icon(
                      CupertinoIcons.chevron_forward,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const _AccountStatsSection(),
          ],
        ),
      ),
    );
  }
}

class _AccountStatsSection extends ConsumerWidget {
  const _AccountStatsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(accountStatsProvider)
        .when(
          skipLoadingOnRefresh: false,
          data: (stats) => Semantics(
            container: true,
            explicitChildNodes: true,
            child: _cells(
              trips: '${stats.tripCount} 個',
              days: '${stats.totalDays} 天',
              companions: '${stats.collaboratorCount} 位',
            ),
          ),
          loading: () => Semantics(
            container: true,
            liveRegion: true,
            label: '統計載入中',
            excludeSemantics: true,
            child: _cells(trips: '…', days: '…', companions: '…'),
          ),
          error: (_, _) => _AccountStatsError(
            onRetry: () => ref.invalidate(accountStatsProvider),
          ),
        );
  }

  Widget _cells({
    required String trips,
    required String days,
    required String companions,
  }) => TpBrandHeroStats(
    stackAtLargeText: true,
    stats: [
      TpBrandHeroStat(label: '行程', value: trips),
      TpBrandHeroStat(label: '旅程', value: days),
      TpBrandHeroStat(label: '旅伴', value: companions),
    ],
  );
}

class _AccountStatsError extends StatelessWidget {
  const _AccountStatsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: TpSpacing.s4),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s3,
          vertical: TpSpacing.s1,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(TpRadius.cell),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TpSpacing.s3,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                '無法載入統計',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('account-stats-retry'),
              onPressed: onRetry,
              child: const Text('重試'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmailText extends StatelessWidget {
  const _EmailText(this.text, {required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final at = text.lastIndexOf('@');
    if (at <= 0 || !isLargeTextScale(context)) return Text(text, style: style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        );
        var resolved = DefaultTextStyle.of(context).style.merge(style);
        if (MediaQuery.boldTextOf(context)) {
          resolved = resolved.copyWith(fontWeight: FontWeight.bold);
        }
        bool fits(String line) {
          painter
            ..text = TextSpan(text: line, style: resolved)
            ..layout();
          return painter.width <= constraints.maxWidth;
        }

        final lines = fits(text)
            ? [text]
            : [
                ..._evenLines(text.substring(0, at), fits),
                ..._evenLines(text.substring(at), fits),
              ];
        painter.dispose();
        return Text(lines.join('\n'), style: style);
      },
    );
  }

  static List<String> _evenLines(String text, bool Function(String) fits) {
    final characters = text.characters.toList();
    for (var count = 1; count < characters.length; count++) {
      final lines = [
        for (var i = 0; i < count; i++)
          characters
              .sublist(
                i * characters.length ~/ count,
                (i + 1) * characters.length ~/ count,
              )
              .join(),
      ];
      if (lines.every(fits)) return lines;
    }
    return [text];
  }
}

/// displayName 為空時 fallback 至 email local part。
String _resolveDisplayName(UserInfo user) {
  final displayName = user.displayName;
  if (displayName != null && displayName.trim().isNotEmpty) {
    return displayName;
  }
  return user.email.split('@').first;
}

/// 設定群組：iOS grouped inset 風格,依語意分「帳號」「偏好」「安全性」三 section。
class _SettingsGroup extends ConsumerWidget {
  const _SettingsGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Widget page) => _openSheetPage(context, page);
    final themeMode = ref.watch(themeModeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TpSettingsGroup(
          title: '偏好',
          children: [
            TpSettingsRow(
              key: const ValueKey('settings-appearance'),
              leading: const Icon(CupertinoIcons.paintbrush),
              title: '外觀',
              value: themeModeLabel(themeMode),
              onTap: () => open(const AppearanceScreen()),
            ),
            TpSettingsRow(
              key: const ValueKey('settings-notifications'),
              leading: const Icon(CupertinoIcons.bell),
              title: '通知',
              onTap: () => open(const NotificationsScreen()),
            ),
          ],
        ),
        TpSettingsGroup(
          title: '安全性',
          children: [
            const AppLockRow(),
            const BiometricLoginRow(),
            // 能力探測列（不是內容資料）：loading／error 刻意不畫，見 [accountHasPasswordProvider]。
            if (ref.watch(accountHasPasswordProvider) case AsyncData(
              value: true,
            ))
              TpSettingsRow(
                key: const ValueKey('settings-change-password'),
                leading: const Icon(CupertinoIcons.lock),
                title: '變更密碼',
                onTap: () => open(const ChangePasswordScreen()),
              ),
            TpSettingsRow(
              key: const ValueKey('settings-sessions'),
              leading: const Icon(CupertinoIcons.device_phone_portrait),
              title: '登入裝置',
              onTap: () => open(const AccountSessionsScreen()),
            ),
            TpSettingsRow(
              key: const ValueKey('settings-developer-apps'),
              leading: const Icon(
                CupertinoIcons.chevron_left_slash_chevron_right,
              ),
              title: '開發者應用',
              onTap: () => open(const DeveloperAppsScreen()),
            ),
          ],
        ),
      ],
    );
  }
}

class _PrivacyAndAccountGroup extends StatelessWidget {
  const _PrivacyAndAccountGroup({
    required this.loadingDeletion,
    required this.onPrivacyPolicy,
    required this.onDeleteAccount,
  });

  final bool loadingDeletion;
  final VoidCallback onPrivacyPolicy;
  final VoidCallback onDeleteAccount;

  @override
  Widget build(BuildContext context) {
    return TpSettingsGroup(
      title: '隱私與帳號',
      children: [
        TpSettingsRow(
          key: const ValueKey('settings-privacy-policy'),
          leading: const Icon(CupertinoIcons.lock_shield),
          title: '隱私權政策',
          onTap: onPrivacyPolicy,
        ),
        TpSettingsRow(
          key: const ValueKey('settings-delete-account'),
          leading: loadingDeletion
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Icon(CupertinoIcons.delete),
          title: '刪除帳號',
          subtitle: loadingDeletion ? '正在載入刪除資訊…' : '永久刪除帳號與擁有的行程',
          destructive: true,
          onTap: loadingDeletion ? null : onDeleteAccount,
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.preview, required this.onDelete});

  final AccountDeletionPreview preview;
  final Future<void> Function(String confirmation) onDelete;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  // 對話框只在帳號有密碼時開啟（無密碼帳號在上游就被擋下），所以只需密碼非空。
  bool get _canSubmit => _controller.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_refresh);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _error = null);

  Future<void> _delete() async {
    if (!_canSubmit || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onDelete(_controller.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.code) {
          'ACCOUNT_DELETE_PASSWORD_INVALID' => '密碼不正確，請重新輸入',
          'ACCOUNT_DELETE_CONFIRM_REQUIRED' => '請輸入確認內容',
          _ => '刪除失敗，請稍後再試',
        };
      });
    } on Exception {
      if (mounted) setState(() => _error = '刪除失敗，請稍後再試');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final scheme = Theme.of(context).colorScheme;
    return TpAlertDialog(
      key: const ValueKey('delete-account-dialog'),
      title: const Text('永久刪除帳號？'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: TpSpacing.s2),
          Text(
            '將一併刪除你擁有的 ${preview.tripsOwned} 個行程，'
            '並影響 ${preview.collaboratorsAffected} 位共編者。此操作無法復原。',
          ),
          const SizedBox(height: TpSpacing.s3),
          CupertinoTextField(
            key: const ValueKey('delete-account-confirmation-field'),
            controller: _controller,
            enabled: !_submitting,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.password],
            placeholder: '目前密碼（重新驗證）',
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
            placeholderStyle: TextStyle(color: scheme.onSurfaceVariant),
            style: TextStyle(color: scheme.onSurface),
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            onSubmitted: (_) => _delete(),
          ),
          if (_error != null) ...[
            const SizedBox(height: TpSpacing.s2),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        CupertinoDialogAction(
          key: const ValueKey('delete-account-confirm-button'),
          isDestructiveAction: true,
          textStyle: tpDestructiveActionStyle(context),
          onPressed: _canSubmit && !_submitting ? _delete : null,
          child: _submitting
              ? const CupertinoActivityIndicator()
              : const Text('永久刪除'),
        ),
      ],
    );
  }
}

void _openSheetPage(BuildContext context, Widget page) {
  unawaited(
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => page)),
  );
}

/// 登出 destructive row。
class _LogoutRow extends StatelessWidget {
  const _LogoutRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TpSettingsGroup(
      children: [
        TpSettingsRow(
          title: '登出',
          leading: const Icon(CupertinoIcons.square_arrow_right),
          destructive: true,
          // 動作列（跳確認框）不是導航，不畫向右 chevron（A25 同型）。
          trailing: const SizedBox.shrink(),
          onTap: onTap,
        ),
      ],
    );
  }
}
