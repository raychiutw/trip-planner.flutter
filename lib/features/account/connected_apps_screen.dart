/// 已連結的應用程式：列表＋詳情。
///
/// 列出使用者透過 OAuth 同意畫面授權過的第三方工具（預先註冊的 OAuth client 與公開 MCP 的
/// CIMD client），列表只放名稱與授權日期，存取範圍、行程範圍與撤銷在詳情頁。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/error_message.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/oauth.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_settings_group.dart';
import '../trips/trips_list_screen.dart';
import 'account_display.dart';
import 'ai_authorize_card.dart';
import 'third_party_access_widgets.dart';

/// 已授權 OAuth app 清單（GET /account/connected-apps）。
final connectedAppsProvider = FutureProvider<List<ConnectedApp>>((ref) {
  return ref.watch(accountRepositoryProvider).fetchConnectedApps();
});

/// 讓使用者辨識來源的網域：首頁網址優先，MCP client 退回 client_id（網址）。
String? _appHost(ConnectedApp app) {
  for (final candidate in [app.homepageUrl, if (app.isMcp) app.clientId]) {
    if (candidate == null) continue;
    final host = Uri.tryParse(candidate)?.host;
    if (host != null && host.isNotEmpty) return host;
  }
  return null;
}

/// 使用者管理已授權 app。
class ConnectedAppsScreen extends ConsumerStatefulWidget {
  const ConnectedAppsScreen({super.key});

  @override
  ConsumerState<ConnectedAppsScreen> createState() =>
      _ConnectedAppsScreenState();
}

class _ConnectedAppsScreenState extends ConsumerState<ConnectedAppsScreen> {
  /// 已撤銷的授權時間：離線退回快取時，撤銷前的舊授權不會復活；重新授權（更晚的時間）照常顯示。
  final Map<String, int> _revokedGrantTimes = {};
  int _aiAuthorizationRevision = 0;

  @override
  Widget build(BuildContext context) {
    final appsAsync = ref.watch(connectedAppsProvider);
    return Scaffold(
      appBar: const TpAppBar(
        role: TpAppBarRole.detail,
        title: Text('已連結的應用程式'),
      ),
      body: appsAsync.when(
        loading: () => const AppListLoadingSkeleton(
          key: ValueKey('connected-apps-loading'),
          itemCount: 3,
        ),
        error: (error, stackTrace) => ListView(
          padding: const EdgeInsets.all(TpSpacing.s4),
          children: [
            ThirdPartyErrorPanel(
              message: '無法載入已連結的應用程式',
              onRetry: () => ref.invalidate(connectedAppsProvider),
            ),
          ],
        ),
        data: (apps) {
          final visibleApps = apps
              .where(
                (app) =>
                    app.grantedAt > (_revokedGrantTimes[app.clientId] ?? -1),
              )
              .toList();
          return RefreshIndicator.adaptive(
            onRefresh: _refreshAll,
            child: ListView(
              padding: const EdgeInsets.only(bottom: TpSpacing.s8),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s4,
                    0,
                  ),
                  child: AiAuthorizeCard(
                    key: ValueKey(_aiAuthorizationRevision),
                    onAuthorized: () {
                      ref.invalidate(connectedAppsProvider);
                    },
                  ),
                ),
                const ThirdPartyIntro(
                  '你在網頁上按「允許」授權過的第三方工具（例如 Claude）。新增連結請在該工具裡發起；'
                  '只能帶固定 header 的工具請改用「存取權杖」。',
                ),
                if (visibleApps.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: TpSpacing.s8),
                    child: Center(child: Text('目前沒有已連結的應用程式')),
                  )
                else
                  TpSettingsGroup(
                    children: [
                      for (final app in visibleApps)
                        TpSettingsRow(
                          key: Key('connected-app-row-${app.clientId}'),
                          leading: _AppMonogram(app: app, size: 30),
                          title: app.appName,
                          subtitle: [
                            _appHost(app) ?? app.appDescription,
                            '授權於 ${humanEpochTime(app.grantedAt)}',
                          ].whereType<String>().join(' · '),
                          onTap: () => unawaited(_openDetail(app)),
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openDetail(ConnectedApp app) async {
    final revoked = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ConnectedAppDetailScreen(app: app),
      ),
    );
    if (revoked != true || !mounted) return;
    setState(() {
      _revokedGrantTimes[app.clientId] = app.grantedAt;
      _aiAuthorizationRevision++;
    });
    ref.invalidate(connectedAppsProvider);
  }

  Future<void> _refreshAll() async {
    setState(() {
      _aiAuthorizationRevision++;
    });
    ref.invalidate(connectedAppsProvider);
    try {
      await ref.read(connectedAppsProvider.future);
    } on Exception {
      // 載入錯誤由 provider 的 persistent error state 顯示。
    }
  }
}

/// 單一已連結應用程式的詳情：存取範圍、行程範圍（MCP client）、授權時間與撤銷。
/// 撤銷成功時以 `true` pop。
class ConnectedAppDetailScreen extends ConsumerStatefulWidget {
  const ConnectedAppDetailScreen({super.key, required this.app});

  final ConnectedApp app;

  @override
  ConsumerState<ConnectedAppDetailScreen> createState() =>
      _ConnectedAppDetailScreenState();
}

class _ConnectedAppDetailScreenState
    extends ConsumerState<ConnectedAppDetailScreen> {
  bool _revoking = false;
  String? _errorText;

  Future<void> _revoke() async {
    final app = widget.app;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '撤銷 ${app.appName}？',
      message:
          '這會立即撤銷 ${app.appName} 的存取權與既有授權，應用程式將無法再讀取你的 Tripline 資料。這項操作無法復原；之後必須重新授權。',
      confirmLabel: '撤銷',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _revoking = true;
      _errorText = null;
    });
    try {
      await ref
          .read(accountRepositoryProvider)
          .revokeConnectedApp(app.clientId);
      if (!mounted) return;
      showAppNotice(context, '已撤銷 ${app.appName}');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _revoking = false;
        _errorText = userFacingApiError(error, fallback: '撤銷應用程式失敗，請稍後再試');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final theme = Theme.of(context);
    final host = _appHost(app);
    final tripRange = app.tripRange;
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(app.appName)),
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
          const SizedBox(height: TpSpacing.s4),
          Center(child: _AppMonogram(app: app, size: 64)),
          const SizedBox(height: TpSpacing.s2),
          Text(
            app.appName,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (host != null)
            Text(
              host,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (app.appDescription != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s7,
                TpSpacing.s2,
                TpSpacing.s7,
                0,
              ),
              child: Text(
                app.appDescription!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (app.isMcp)
            AccessScopeGroup(scopes: app.scopes)
          else
            TpSettingsGroup(
              title: '存取範圍',
              children: [
                for (final scope in app.scopes)
                  TpSettingsRow(title: oauthScopeLabel(scope)),
              ],
            ),
          if (tripRange != null)
            TpSettingsGroup(
              title: '行程範圍',
              children: [
                TpSettingsRow(
                  title: tripRangeLabel(
                    tripRange,
                    // 只有指定行程需要名稱；全部行程不去讀行程清單。讀不到時只報數量。
                    tripRange.isAll
                        ? const []
                        : ref.watch(myTripsProvider).value ?? const [],
                  ),
                ),
              ],
            ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(title: '授權於', value: humanEpochTime(app.grantedAt)),
              if (!app.isMcp)
                TpSettingsRow(title: '狀態', value: app.statusLabel),
            ],
          ),
          if (app.isMcp) const AccessScopeFootnote(),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                key: Key('connected-app-revoke-${app.clientId}'),
                title: '撤銷 ${app.appName} 的存取',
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

/// 應用程式字首圖示（不載入第三方 logo 網址，避免替第三方發出追蹤請求）。
class _AppMonogram extends StatelessWidget {
  const _AppMonogram({required this.app, required this.size});

  final ConnectedApp app;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = app.appName.trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(size * 0.25),
        ),
        child: name.isEmpty
            ? Icon(CupertinoIcons.square_grid_2x2, size: size * 0.5)
            : Text(
                name.characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: size * 0.45,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
      ),
    );
  }
}
