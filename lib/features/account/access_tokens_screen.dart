/// 存取權杖頁：列表、建立（整頁表單）、明文只顯示一次的建立完成頁、詳情與撤銷。
///
/// 存取權杖讓只能帶固定 header 的第三方工具以使用者身分存取公開 MCP（ADR-0014）。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('存取權杖'),
        actions: [
          TpToolbarIconButton(
            key: const Key('access-tokens-new'),
            icon: CupertinoIcons.add,
            tooltip: '建立存取權杖',
            onPressed: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const AccessTokenCreateScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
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

/// 建立存取權杖的整頁表單。成功後換成建立完成頁（明文只在那裡出現一次）。
class AccessTokenCreateScreen extends ConsumerStatefulWidget {
  const AccessTokenCreateScreen({super.key});

  @override
  ConsumerState<AccessTokenCreateScreen> createState() =>
      _AccessTokenCreateScreenState();
}

class _AccessTokenCreateScreenState
    extends ConsumerState<AccessTokenCreateScreen> {
  static const _expiryPresets = [7, 30, 60, 90];

  final _dismissController = AppUnsavedChangesController();
  final _nameController = TextEditingController();
  final Set<String> _scopes = {...kDefaultAccessScopes};
  bool _forGroupBot = false;
  List<String>? _selectedTripIds; // null＝全部行程
  int _expiresInDays = kAccessTokenDefaultExpiryDays;
  DateTime? _customExpiry;
  bool _submitting = false;
  bool _completed = false;
  String? _errorText;

  bool get _hasWriteScope => _scopes.any(isWriteAccessScope);

  bool get _canSubmit =>
      !_submitting &&
      _nameController.text.trim().isNotEmpty &&
      _scopes.isNotEmpty &&
      (_selectedTripIds == null || _selectedTripIds!.isNotEmpty);

  bool get _hasChanges =>
      _nameController.text.isNotEmpty ||
      _forGroupBot ||
      _scopes.length != kDefaultAccessScopes.length ||
      !_scopes.containsAll(kDefaultAccessScopes) ||
      _selectedTripIds != null ||
      _expiresInDays != kAccessTokenDefaultExpiryDays;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickTrips() async {
    final picked = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute<List<String>>(
        builder: (_) =>
            _TripPickerScreen(initial: _selectedTripIds ?? const []),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedTripIds = picked);
    }
  }

  Future<void> _pickCustomExpiry() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showAppDatePicker(
      context,
      initialDate: today.add(Duration(days: _expiresInDays)),
      firstDate: today.add(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: kAccessTokenMaxExpiryDays)),
    );
    if (picked == null || !mounted) return;
    final date = DateTime(picked.year, picked.month, picked.day);
    final days = date
        .difference(today)
        .inDays
        .clamp(1, kAccessTokenMaxExpiryDays);
    setState(() {
      _customExpiry = date;
      _expiresInDays = days;
    });
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final created = await ref
          .read(accountRepositoryProvider)
          .createAccessToken(
            name: _nameController.text.trim(),
            scopes: kAccessScopes.where(_scopes.contains).toList(),
            tripRange: _selectedTripIds == null
                ? const TripRange.all()
                : TripRange.selected(_selectedTripIds!),
            expiresInDays: _expiresInDays,
          );
      if (!mounted) return;
      ref.invalidate(accessTokensProvider);
      HapticFeedback.lightImpact();
      setState(() => _completed = true);
      unawaited(
        Navigator.of(context).pushReplacement<void, void>(
          MaterialPageRoute<void>(
            builder: (_) => AccessTokenSecretScreen(created: created),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = userFacingApiError(
          error,
          fallback: '建立存取權杖失敗，請稍後再試',
          byCode: const {
            'ACCESS_TOKEN_LIMIT_REACHED': '最多只能有 10 組存取權杖，請先撤銷不用的再建立。',
          },
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trips = _knownTrips(ref);
    return AppUnsavedChangesGuard(
      controller: _dismissController,
      hasChanges: !_completed && _hasChanges,
      dismissalEnabled: !_submitting,
      child: Scaffold(
        appBar: TpAppBar(
          role: TpAppBarRole.modalForm,
          title: const Text('建立存取權杖'),
          onCancel: _dismissController.requestPop,
          primaryActionLabel: '建立',
          primaryActionKey: const Key('access-token-create-submit'),
          primaryActionEnabled: _canSubmit,
          onPrimaryAction: () => unawaited(_submit()),
        ),
        body: ListView(
          key: const Key('access-token-create-form'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                  onRetry: null,
                ),
              ),
            TpSettingsGroup(
              title: '名稱',
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                  child: TextField(
                    key: const Key('access-token-name'),
                    controller: _nameController,
                    enabled: !_submitting,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(
                        kAccessTokenNameMaxLength,
                      ),
                    ],
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: '例如「MuseBot 旅遊群組」',
                    ),
                  ),
                ),
              ],
            ),
            TpSettingsGroup(
              title: '誰會使用',
              children: [
                TpSettingsRow(
                  title: '只有我自己的工具',
                  selected: !_forGroupBot,
                  inMutuallyExclusiveGroup: true,
                  onTap: () => setState(() => _forGroupBot = false),
                ),
                TpSettingsRow(
                  title: '群組裡的 bot（多人共用）',
                  selected: _forGroupBot,
                  inMutuallyExclusiveGroup: true,
                  onTap: () => setState(() => _forGroupBot = true),
                ),
              ],
            ),
            if (_forGroupBot)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                child: GroupBotWarning(hasWriteScope: _hasWriteScope),
              ),
            TpSettingsGroup(
              title: '存取範圍',
              children: [
                for (final scope in kAccessScopes)
                  TpSettingsRow(
                    title: accessScopeLabel(scope),
                    subtitle: accessScopeDetail(scope),
                    trailing: Switch.adaptive(
                      key: Key('access-token-scope-$scope'),
                      value: _scopes.contains(scope),
                      onChanged: _submitting
                          ? null
                          : (on) => setState(() {
                              on ? _scopes.add(scope) : _scopes.remove(scope);
                            }),
                    ),
                  ),
              ],
            ),
            const AccessScopeFootnote(),
            TpSettingsGroup(
              title: '行程範圍',
              children: [
                TpSettingsRow(
                  title: '全部行程',
                  subtitle: '包含之後新建或加入的行程',
                  selected: _selectedTripIds == null,
                  inMutuallyExclusiveGroup: true,
                  onTap: () => setState(() => _selectedTripIds = null),
                ),
                TpSettingsRow(
                  title: '指定行程',
                  value: _selectedTripIds == null
                      ? null
                      : tripRangeLabel(
                          TripRange.selected(_selectedTripIds!),
                          trips,
                        ),
                  onTap: () => unawaited(_pickTrips()),
                ),
              ],
            ),
            TpSettingsGroup(
              title: '到期日',
              children: [
                for (final days in _expiryPresets)
                  TpSettingsRow(
                    title: days == kAccessTokenDefaultExpiryDays
                        ? '$days 天（建議）'
                        : '$days 天',
                    selected: _customExpiry == null && _expiresInDays == days,
                    inMutuallyExclusiveGroup: true,
                    onTap: () => setState(() {
                      _expiresInDays = days;
                      _customExpiry = null;
                    }),
                  ),
                TpSettingsRow(
                  title: '自訂日期',
                  value: _customExpiry == null
                      ? null
                      : formatAppFullDate(context, _customExpiry!),
                  onTap: () => unawaited(_pickCustomExpiry()),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s7),
              child: Text(
                '最長 $kAccessTokenMaxExpiryDays 天。到期後自動失效，需要時再建立一組。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 行程範圍「指定行程」的挑選頁，回傳選中的行程 id；取消回 null。
class _TripPickerScreen extends ConsumerStatefulWidget {
  const _TripPickerScreen({required this.initial});

  final List<String> initial;

  @override
  ConsumerState<_TripPickerScreen> createState() => _TripPickerScreenState();
}

class _TripPickerScreenState extends ConsumerState<_TripPickerScreen> {
  late final List<String> _selected = [...widget.initial];

  static const _roleLabels = {
    'owner': '擁有者',
    'admin': '管理員',
    'member': '共編成員',
    'viewer': '檢視成員',
  };

  @override
  Widget build(BuildContext context) {
    final tripsAsync = ref.watch(myTripsProvider);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalForm,
        title: const Text('指定行程'),
        onCancel: () => Navigator.of(context).pop(),
        primaryActionLabel: '完成',
        primaryActionEnabled: _selected.isNotEmpty,
        onPrimaryAction: () => Navigator.of(context).pop(_selected),
      ),
      body: tripsAsync.when(
        loading: () => const AppListLoadingSkeleton(itemCount: 4),
        error: (error, stackTrace) => ListView(
          padding: const EdgeInsets.all(TpSpacing.s4),
          children: [
            ThirdPartyErrorPanel(
              message: '無法載入行程',
              onRetry: () => ref.invalidate(myTripsProvider),
            ),
          ],
        ),
        data: (trips) => ListView(
          padding: const EdgeInsets.only(bottom: TpSpacing.s8),
          children: [
            if (trips.isEmpty)
              const Padding(
                padding: EdgeInsets.all(TpSpacing.s8),
                child: Center(child: Text('還沒有行程')),
              )
            else
              TpSettingsGroup(
                title: '可存取的行程',
                children: [
                  for (final trip in trips)
                    TpSettingsRow(
                      title: trip.name,
                      subtitle: trip.role == null
                          ? null
                          : '你的角色：${_roleLabels[trip.role] ?? trip.role}',
                      selected: _selected.contains(trip.tripId),
                      onTap: () => setState(() {
                        if (!_selected.remove(trip.tripId)) {
                          _selected.add(trip.tripId);
                        }
                      }),
                    ),
                ],
              ),
            const AccessScopeFootnote(),
          ],
        ),
      ),
    );
  }
}

/// 建立完成頁：唯一一次顯示完整的存取權杖。離開後明文就不存在於 App 任何地方。
class AccessTokenSecretScreen extends StatefulWidget {
  const AccessTokenSecretScreen({super.key, required this.created});

  final CreatedAccessToken created;

  @override
  State<AccessTokenSecretScreen> createState() =>
      _AccessTokenSecretScreenState();
}

class _AccessTokenSecretScreenState extends State<AccessTokenSecretScreen> {
  bool _copied = false;
  bool _leaving = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.created.token));
    if (!mounted) return;
    setState(() => _copied = true);
    showAppNotice(context, '已複製存取權杖');
  }

  Future<void> _done() async {
    if (!_copied) {
      final leave = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '還沒複製存取權杖',
        message: '離開後就看不到完整的存取權杖，只能撤銷再建立一組。',
        confirmLabel: '仍要離開',
        cancelLabel: '返回複製',
      );
      if (!leave || !mounted) return;
    }
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_done());
      },
      child: Scaffold(
        appBar: TpAppBar(
          role: TpAppBarRole.modalInstant,
          title: const Text('存取權杖已建立'),
          primaryActionLabel: '完成',
          onPrimaryAction: () => unawaited(_done()),
        ),
        body: ListView(
          padding: const EdgeInsets.all(TpSpacing.s4),
          children: [
            const SizedBox(height: TpSpacing.s4),
            Icon(
              CupertinoIcons.checkmark_seal_fill,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: TpSpacing.s3),
            Text(
              '現在複製「${widget.created.accessToken.name}」',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: TpSpacing.s2),
            Text(
              '這是唯一一次顯示完整的存取權杖。離開這頁後只看得到末四碼；遺失了就撤銷再建立一組。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: TpSpacing.s5),
            TpGroupedSurface(
              color: theme.colorScheme.surfaceContainerHigh,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s2,
                    TpSpacing.s1,
                    TpSpacing.s2,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          widget.created.token,
                          key: const Key('access-token-secret'),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '複製存取權杖',
                        constraints: const BoxConstraints(
                          minWidth: TpSpacing.tapMin,
                          minHeight: TpSpacing.tapMin,
                        ),
                        icon: const Icon(CupertinoIcons.doc_on_doc),
                        onPressed: () => unawaited(_copy()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: TpSpacing.s4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('在第三方工具的 MCP 設定填入：', style: mutedSmall),
                  const SizedBox(height: TpSpacing.s1),
                  SelectableText('URL: $kPublicMcpUrl', style: mutedSmall),
                  Text('Authorization: Bearer <存取權杖>', style: mutedSmall),
                ],
              ),
            ),
          ],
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
