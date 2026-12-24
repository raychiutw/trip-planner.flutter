/// Developer OAuth apps screens.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/error_message.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/oauth.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_tag.dart';
import '../../ui/tp_button.dart';

/// 開發者 OAuth apps 清單（GET /dev/apps）。
final developerAppsProvider = FutureProvider<List<DeveloperApp>>((ref) {
  return ref.watch(accountRepositoryProvider).fetchDeveloperApps();
});

/// 單一開發者 OAuth app，供編輯頁保留 loading/error 與返回出口。
final developerAppProvider = FutureProvider.family<DeveloperApp, String>((
  ref,
  clientId,
) {
  return ref.watch(accountRepositoryProvider).fetchDeveloperApp(clientId);
});

class DeveloperAppsScreen extends ConsumerWidget {
  const DeveloperAppsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appsAsync = ref.watch(developerAppsProvider);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('開發者應用'),
        actions: [
          TpToolbarIconButton(
            key: const Key('developer-apps-new'),
            tooltip: '新增 OAuth 應用',
            onPressed: () {
              if (TpLargeSheetNavigationScope.maybeOf(context) != null) {
                unawaited(
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const DeveloperAppNewScreen(),
                    ),
                  ),
                );
              } else {
                unawaited(
                  GoRouter.maybeOf(
                        context,
                      )?.push<void>('/settings/developer-apps/new') ??
                      Future<void>.value(),
                );
              }
            },
            icon: CupertinoIcons.add,
          ),
        ],
      ),
      body: appsAsync.when(
        loading: () => const AppListLoadingSkeleton(
          key: ValueKey('developer-apps-loading'),
          itemCount: 3,
        ),
        error: (error, stackTrace) => _DeveloperAppsLoadError(
          onRetry: () => ref.invalidate(developerAppsProvider),
        ),
        data: (apps) => RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(developerAppsProvider);
            // 等資料回來才收起轉圈；失敗時由 provider 的 error 狀態呈現。
            try {
              await ref.read(developerAppsProvider.future);
            } on Object {
              // 錯誤畫面會接手，這裡只需結束轉圈。
            }
          },
          child: ListView(
            padding: const EdgeInsets.all(TpSpacing.s4),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (apps.isEmpty)
                const _EmptyDeveloperAppsState()
              else
                TpFormSection(
                  footer: '每個應用程式對應一組 Client ID。',
                  children: [
                    for (final app in apps)
                      _DeveloperAppTile(
                        app: app,
                        onTap: () => unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => DeveloperAppEditScreen(
                                clientId: app.clientId,
                              ),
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

class DeveloperAppNewScreen extends _DeveloperAppFormScreen {
  const DeveloperAppNewScreen({super.key});
}

/// 載入並編輯既有 OAuth app；所有狀態都保留同一個 Account stack 出口。
class DeveloperAppEditScreen extends ConsumerWidget {
  const DeveloperAppEditScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appAsync = ref.watch(developerAppProvider(clientId));
    return appAsync.when(
      loading: () => const Scaffold(
        appBar: TpAppBar(role: TpAppBarRole.detail, title: Text('編輯 OAuth 應用')),
        body: AppListLoadingSkeleton(
          key: ValueKey('developer-app-edit-loading'),
          itemCount: 4,
        ),
      ),
      error: (error, stackTrace) => Scaffold(
        appBar: const TpAppBar(
          role: TpAppBarRole.detail,
          title: Text('編輯 OAuth 應用'),
        ),
        body: _DeveloperAppsLoadError(
          message: '無法載入應用程式',
          onRetry: () => ref.invalidate(developerAppProvider(clientId)),
        ),
      ),
      data: (app) => _DeveloperAppFormScreen(app: app),
    );
  }
}

class _DeveloperAppFormScreen extends ConsumerStatefulWidget {
  const _DeveloperAppFormScreen({super.key, this.app});

  final DeveloperApp? app;

  @override
  ConsumerState<_DeveloperAppFormScreen> createState() =>
      _DeveloperAppFormScreenState();
}

class _DeveloperAppFormScreenState
    extends ConsumerState<_DeveloperAppFormScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _homepageController;
  late final TextEditingController _redirectUrisController;
  final _nameFocusNode = FocusNode();
  final _descriptionFocusNode = FocusNode();
  final _homepageFocusNode = FocusNode();
  final _redirectUrisFocusNode = FocusNode();
  late final Set<String> _selectedScopes;
  late String _clientType;
  late DeveloperApp? _baselineApp;
  bool _isSubmitting = false;
  bool _isDeleting = false;
  bool _completed = false;
  bool _showErrors = false;
  String? _errorText;

  DeveloperApp? get _app => _baselineApp;

  String get _pendingLabel {
    if (_isDeleting) return '正在停用應用程式';
    return _app == null ? '正在建立應用程式' : '正在儲存應用程式';
  }

  bool get _hasChanges {
    final app = _app;
    if (app == null) {
      return _nameController.text.isNotEmpty ||
          _descriptionController.text.isNotEmpty ||
          _homepageController.text.isNotEmpty ||
          _redirectUrisController.text.isNotEmpty ||
          _clientType != 'public' ||
          !_sameScopes(const {'openid', 'profile'});
    }
    return _nameController.text != app.appName ||
        _descriptionController.text != (app.appDescription ?? '') ||
        _homepageController.text != (app.homepageUrl ?? '') ||
        _redirectUrisController.text != app.redirectUris.join('\n') ||
        !_sameScopes(app.allowedScopes.toSet());
  }

  bool _sameScopes(Set<String> expected) =>
      _selectedScopes.length == expected.length &&
      _selectedScopes.containsAll(expected);

  @override
  void initState() {
    super.initState();
    _baselineApp = widget.app;
    final app = _app;
    _nameController = TextEditingController(text: app?.appName);
    _descriptionController = TextEditingController(text: app?.appDescription);
    _homepageController = TextEditingController(text: app?.homepageUrl);
    _redirectUrisController = TextEditingController(
      text: app?.redirectUris.join('\n'),
    );
    _selectedScopes = {
      ...?app?.allowedScopes,
      if (app == null) 'openid',
      if (app == null) 'profile',
    };
    _clientType = app?.clientType ?? 'public';
    for (final controller in [
      _nameController,
      _descriptionController,
      _homepageController,
      _redirectUrisController,
    ]) {
      controller.addListener(_formChanged);
    }
  }

  void _formChanged() => setState(() {});

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _homepageController.dispose();
    _redirectUrisController.dispose();
    _nameFocusNode.dispose();
    _descriptionFocusNode.dispose();
    _homepageFocusNode.dispose();
    _redirectUrisFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _nameController.text.trim();
    final editing = _app != null;
    return AppFormPage(
      title: editing ? '編輯 OAuth 應用' : '新增 OAuth 應用',
      hasChanges: !_completed && _hasChanges,
      busy: _isSubmitting,
      error: _errorText,
      action: AppFormAction(
        key: Key(
          editing ? 'developer-app-edit-submit' : 'developer-app-create-submit',
        ),
        label: editing ? '儲存' : '建立',
        busyLabel: _pendingLabel,
        onPressed: _hasChanges ? () => unawaited(_submit()) : null,
      ),
      children: [
        TpFormSection(
          title: '類型',
          footer: editing ? '應用程式類型建立後無法變更。' : '建立後不能變更。',
          noteKey: editing ? const Key('developer-app-client-type-note') : null,
          children: [
            for (final (type, label, subtitle) in const [
              ('public', 'Public', 'App 端或 SPA，沒有密鑰，強制使用 PKCE'),
              ('confidential', 'Confidential', 'Server-side，會產生 client_secret'),
            ])
              if (!editing)
                TpFormChoiceRow(
                  key: Key('developer-app-type-$type'),
                  label: label,
                  subtitle: subtitle,
                  selected: _clientType == type,
                  onSelected: () => setState(() => _clientType = type),
                )
              else if (_clientType == type) ...[
                TpFormRow(label: '類型', value: label),
                TpFormRow(label: '狀態', value: _app!.statusLabel),
              ],
          ],
        ),
        TpFormSection(
          title: '基本資料',
          footer: '使用者會在同意畫面看到名稱。',
          error: _showErrors && (name.length < 2 || name.length > 80)
              ? '名稱需 2-80 字'
              : null,
          children: [
            TpFormTextField(
              fieldKey: const Key('developer-app-name'),
              controller: _nameController,
              focusNode: _nameFocusNode,
              label: '應用程式名稱',
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _descriptionFocusNode.requestFocus(),
            ),
            TpFormTextField(
              fieldKey: const Key('developer-app-description'),
              controller: _descriptionController,
              focusNode: _descriptionFocusNode,
              label: '描述（選填）',
              minLines: 1,
              maxLines: 2,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _homepageFocusNode.requestFocus(),
            ),
            TpFormTextField(
              fieldKey: const Key('developer-app-homepage'),
              controller: _homepageController,
              focusNode: _homepageFocusNode,
              label: '首頁 URL（選填）',
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _redirectUrisFocusNode.requestFocus(),
            ),
          ],
        ),
        TpFormSection(
          title: 'Redirect URI',
          footer: '每行一個 URI',
          error:
              _showErrors && _redirectUris(_redirectUrisController.text).isEmpty
              ? '至少需要一個 Redirect URI'
              : null,
          children: [
            TpFormTextField(
              fieldKey: const Key('developer-app-redirect-uris'),
              controller: _redirectUrisController,
              focusNode: _redirectUrisFocusNode,
              label: 'Redirect URI',
              hint: 'https://example.com/callback',
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _redirectUrisFocusNode.unfocus(),
              autocorrect: false,
              minLines: 2,
              maxLines: 4,
            ),
          ],
        ),
        TpFormSection(
          title: 'Scopes',
          children: [
            for (final scope in kDeveloperAllowedScopes)
              TpFormCheckRow(
                key: Key('developer-app-scope-$scope'),
                label: scope,
                subtitle: oauthScopeLabel(scope),
                checked: _selectedScopes.contains(scope),
                onChanged: (checked) => setState(() {
                  if (checked) {
                    _selectedScopes.add(scope);
                  } else {
                    _selectedScopes.remove(scope);
                  }
                }),
              ),
          ],
        ),
        if (editing)
          TpFormSection(
            children: [
              TpFormRow(
                key: const Key('developer-app-delete'),
                label: '停用應用程式',
                role: TpFormRowRole.destructive,
                enabled: !_isSubmitting,
                onTap: () => unawaited(_confirmDelete()),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_hasChanges) return;
    final name = _nameController.text.trim();
    if (name.length < 2 ||
        name.length > 80 ||
        _redirectUris(_redirectUrisController.text).isEmpty) {
      setState(() => _showErrors = true);
      return;
    }
    final allowedScopes = kDeveloperAllowedScopes
        .where(_selectedScopes.contains)
        .toList();
    if (allowedScopes.isEmpty) {
      setState(() {
        _errorText = '至少需要一個 scope';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _isDeleting = false;
      _errorText = null;
    });
    try {
      final repository = ref.read(accountRepositoryProvider);
      final editingApp = _app;
      if (editingApp != null) {
        final description = _trimmedOrNull(_descriptionController.text);
        final homepage = _trimmedOrNull(_homepageController.text);
        final updated = await repository.updateDeveloperApp(
          clientId: editingApp.clientId,
          appName: _nameController.text.trim(),
          appDescription: description,
          clearAppDescription: description == null,
          homepageUrl: homepage,
          clearHomepageUrl: homepage == null,
          redirectUris: _redirectUris(_redirectUrisController.text),
          allowedScopes: allowedScopes,
        );
        if (!mounted) return;
        _baselineApp = updated;
        ref.invalidate(developerAppsProvider);
        final container = ProviderScope.containerOf(context, listen: false);
        HapticFeedback.lightImpact();
        showAppNotice(context, '已儲存 ${updated.appName}');
        setState(() {
          _isSubmitting = false;
          _completed = true;
        });
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        await Navigator.of(context).maybePop();
        container.invalidate(developerAppProvider(editingApp.clientId));
        return;
      }

      final created = await repository.createDeveloperApp(
        appName: _nameController.text.trim(),
        clientType: _clientType,
        redirectUris: _redirectUris(_redirectUrisController.text),
        allowedScopes: allowedScopes,
        appDescription: _trimmedOrNull(_descriptionController.text),
        homepageUrl: _trimmedOrNull(_homepageController.text),
      );
      if (!mounted) return;
      ref.invalidate(developerAppsProvider);
      HapticFeedback.lightImpact();
      setState(() {
        _isSubmitting = false;
        _showErrors = false;
        _clientType = 'public';
        _selectedScopes
          ..clear()
          ..addAll(const {'openid', 'profile'});
      });
      for (final controller in [
        _nameController,
        _descriptionController,
        _homepageController,
        _redirectUrisController,
      ]) {
        controller.clear();
      }
      await _showCreatedDialog(created);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorText = _errorMessage(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _confirmDelete() async {
    final app = _app;
    if (app == null || _isSubmitting) return;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '停用 ${app.appName}？',
      message: '這會停用 ${app.appName} 的 OAuth 憑證，所有既有連線都將失效。這項操作無法復原。',
      confirmLabel: '停用',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _isSubmitting = true;
      _isDeleting = true;
      _errorText = null;
    });
    try {
      await ref
          .read(accountRepositoryProvider)
          .suspendDeveloperApp(app.clientId);
      if (!mounted) return;
      ref.invalidate(developerAppsProvider);
      final container = ProviderScope.containerOf(context, listen: false);
      showAppNotice(context, '已停用 ${app.appName}');
      setState(() {
        _isSubmitting = false;
        _completed = true;
      });
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await Navigator.of(context).maybePop();
      container.invalidate(developerAppProvider(app.clientId));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorText = _deleteErrorMessage(error);
        _isSubmitting = false;
        _isDeleting = false;
      });
    }
  }

  Future<void> _showCreatedDialog(CreatedDeveloperApp app) async {
    await showAppContentSheet<void>(
      context,
      title: '應用建立成功',
      dismissible: app.clientSecret == null,
      builder: (sheetContext) => ListView(
        padding: const EdgeInsets.all(TpSpacing.s4),
        children: [
          TpFormSection(
            title: app.clientSecret == null
                ? 'Client ID 已產生'
                : '請立即複製 client_secret，它只顯示這一次',
            error: app.clientSecret == null
                ? null
                : '此 secret 不會再顯示，請存到密碼管理器或環境變數。',
            footer: app.statusLabel,
            children: [
              _SecretValueRow(
                value: app.clientId,
                copyLabel: 'Client ID',
                copyKey: const Key('developer-app-copy-client-id'),
                onCopy: () => unawaited(_copyToClipboard(app.clientId)),
              ),
              if (app.clientSecret case final secret?)
                _SecretValueRow(
                  value: secret,
                  copyLabel: 'Client Secret',
                  copyKey: const Key('developer-app-copy-client-secret'),
                  onCopy: () => unawaited(_copyToClipboard(secret)),
                ),
            ],
          ),
          TpButton(
            key: const Key('developer-app-secret-acknowledge'),
            label: '我已複製，繼續',
            onPressed: () => unawaited(closeAppRouteOrSheet(sheetContext)),
            size: TpButtonSize.wide,
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (TpLargeSheetNavigationScope.maybeOf(context) != null) {
      await Navigator.of(context).maybePop();
    } else {
      GoRouter.maybeOf(context)?.go('/settings/developer-apps');
    }
  }

  Future<void> _copyToClipboard(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
  }

  List<String> _redirectUris(String value) {
    return value
        .split(RegExp(r'[\r\n]+'))
        .map((uri) => uri.trim())
        .where((uri) => uri.isNotEmpty)
        .toList();
  }

  String? _trimmedOrNull(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String _errorMessage(Object error) => userFacingApiError(
    error,
    fallback: _app == null ? '建立應用程式失敗，請稍後再試' : '儲存應用程式失敗，請稍後再試',
  );

  String _deleteErrorMessage(Object error) =>
      userFacingApiError(error, fallback: '停用應用程式失敗，請稍後再試');
}

class _SecretValueRow extends StatelessWidget {
  const _SecretValueRow({
    required this.value,
    required this.copyLabel,
    required this.copyKey,
    required this.onCopy,
  });

  final String value;

  /// 複製鈕的對象名稱（「Client ID」「Client Secret」），VoiceOver 才分得出兩顆。
  final String copyLabel;
  final Key copyKey;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(copyLabel, style: theme.textTheme.bodyLarge),
                SelectableText(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: copyKey,
            tooltip: '複製 $copyLabel',
            onPressed: onCopy,
            icon: const Icon(CupertinoIcons.doc_on_doc),
          ),
        ],
      ),
    );
  }
}

class _DeveloperAppTile extends StatelessWidget {
  const _DeveloperAppTile({required this.app, required this.onTap});

  final DeveloperApp app;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TpFormRow(
    key: Key('developer-app-row-${app.clientId}'),
    onTap: onTap,
    emphasized: true,
    label: app.appName,
    subtitle: [
      app.clientId,
      '${app.clientTypeLabel} · ${app.redirectUris.join(', ')}',
    ].join('\n'),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: TpSpacing.s2,
      children: [
        TpTag(label: app.statusLabel, emphasized: true),
        const Icon(CupertinoIcons.chevron_forward, size: 16),
      ],
    ),
  );
}

class _DeveloperAppsLoadError extends StatelessWidget {
  const _DeveloperAppsLoadError({
    this.message = '無法載入開發者應用',
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('developer-apps-load-error'),
      container: true,
      liveRegion: true,
      child: ListView(
        padding: const EdgeInsets.all(TpSpacing.s4),
        children: [
          TpGroupedSurface(
            color: Theme.of(context).colorScheme.errorContainer,
            children: [
              Padding(
                padding: const EdgeInsets.all(TpSpacing.s4),
                child: Row(
                  children: [
                    Expanded(child: Text(message)),
                    TextButton(onPressed: onRetry, child: const Text('重試')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyDeveloperAppsState extends StatelessWidget {
  const _EmptyDeveloperAppsState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: TpSpacing.s8),
      child: Center(child: Text('目前沒有開發者應用')),
    );
  }
}
