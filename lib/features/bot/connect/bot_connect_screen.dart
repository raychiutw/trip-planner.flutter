/// 「接上新的 Bot」：全螢幕逐步推頁。先選連線方式；存取權杖走 誰會使用 → 存取範圍 →
/// 行程範圍 → 名稱與到期日 → 完成，登入授權（OAuth）只顯示 MCP 網址與通用步驟。
///
/// 帶 `fromTokenId`（`/bot/connect?from=<id>`）是「重新建立」：帶入原設定從「誰會使用」開始，
/// 建好後詢問是否撤銷舊的存取權杖（規格 trip-planner#1797 決策 4–7、10、15、16 與業主修正）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/error_message.dart';
import '../../../models/access_token.dart';
import '../../../models/my_bot.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_settings_group.dart';
import '../../account/third_party_access_widgets.dart';
import '../../trips/trips_list_screen.dart' show myTripsProvider;
import '../my_bots_provider.dart';
import 'bot_connect_draft.dart';

const _tokenStepCount = 5;

String _exampleMcpJson(String token) =>
    const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'tripline': {
          'url': kPublicMcpUrl,
          'headers': {'Authorization': 'Bearer $token'},
        },
      },
    });

class BotConnectScreen extends ConsumerStatefulWidget {
  const BotConnectScreen({super.key, this.fromTokenId});

  final String? fromTokenId;

  @override
  ConsumerState<BotConnectScreen> createState() => _BotConnectScreenState();
}

class _BotConnectScreenState extends ConsumerState<BotConnectScreen> {
  AccessToken? _original;

  @override
  Widget build(BuildContext context) {
    final fromId = widget.fromTokenId;
    if (fromId == null) return const _ConnectFlow(rebuildOf: null);
    final original = _original;
    if (original != null) return _ConnectFlow(rebuildOf: original);
    final botsAsync = ref.watch(myBotsProvider);
    return botsAsync.when(
      loading: () => const _LoadingOrMissing(
        child: SizedBox(
          height: 240,
          child: AppListLoadingSkeleton(
            key: ValueKey('bot-connect-loading'),
            itemCount: 3,
          ),
        ),
      ),
      error: (error, stackTrace) => _LoadingOrMissing(
        child: ThirdPartyErrorPanel(
          message: '無法載入要重新建立的存取權杖',
          onRetry: () => ref.invalidate(myBotsProvider),
        ),
      ),
      data: (bots) {
        final found = [
          for (final bot in bots)
            if (bot case AccessTokenBot(:final token) when token.id == fromId)
              token,
        ];
        if (found.isEmpty) {
          return const _LoadingOrMissing(
            child: ThirdPartyErrorPanel(
              message: '找不到這組存取權杖，可能已撤銷或過期。請改用「接上新的 Bot」建立一組。',
              onRetry: null,
            ),
          );
        }
        _original = found.first;
        return _ConnectFlow(rebuildOf: found.first);
      },
    );
  }
}

class _LoadingOrMissing extends StatelessWidget {
  const _LoadingOrMissing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TpAppBar(
        role: TpAppBarRole.modalContent,
        title: Text('重新建立存取權杖'),
      ),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.form,
        child: ListView(
          padding: const EdgeInsets.all(TpSpacing.s4),
          children: [child],
        ),
      ),
    );
  }
}

void _closeFlow(BuildContext context, {bool? originalRevoked}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (navigator.canPop()) {
    navigator.pop(originalRevoked);
  } else {
    context.go('/bot');
  }
}

/// 流程共用的狀態與動作，由各步驟頁透過 [_FlowScope] 取得。
class _ConnectFlow extends ConsumerStatefulWidget {
  const _ConnectFlow({required this.rebuildOf});

  final AccessToken? rebuildOf;

  @override
  ConsumerState<_ConnectFlow> createState() => _ConnectFlowState();
}

class _ConnectFlowState extends ConsumerState<_ConnectFlow> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final BotConnectDraft _draft = widget.rebuildOf == null
      ? BotConnectDraft()
      : BotConnectDraft.fromToken(widget.rebuildOf!);
  final _stackDepth = _StackDepthObserver();
  final _doneHandle = _DoneHandle();
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _draft.addListener(_onChanged);
    _stackDepth.addListener(_onChanged);
  }

  @override
  void dispose() {
    _draft
      ..removeListener(_onChanged)
      ..dispose();
    _stackDepth.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _canLeaveDirectly =>
      _leaving ||
      (_stackDepth.depth <= 1 && !_doneHandle.active && !_draft.touched);

  Future<void> leave({bool? originalRevoked}) async {
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) _closeFlow(context, originalRevoked: originalRevoked);
  }

  Future<void> requestLeave() async {
    if (_draft.touched) {
      final discard = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '放棄這次設定？',
        message: '目前選的設定不會保留，也不會建立存取權杖。',
        confirmLabel: '放棄',
        cancelLabel: '繼續設定',
      );
      if (!discard || !mounted) return;
    }
    await leave();
  }

  void _handleBack() {
    if (_doneHandle.active) {
      unawaited(_doneHandle.finish?.call());
      return;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
      return;
    }
    unawaited(requestLeave());
  }

  Route<void> _route(Widget page) =>
      MaterialPageRoute<void>(builder: (_) => page);

  void push(Widget page) =>
      unawaited(_navigatorKey.currentState!.push(_route(page)));

  void showDone(CreatedAccessToken created) {
    _doneHandle.active = true;
    unawaited(
      _navigatorKey.currentState!.pushAndRemoveUntil(
        _route(_DoneStep(created: created)),
        (_) => false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canLeaveDirectly,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: _FlowScope(
        state: this,
        child: Navigator(
          key: _navigatorKey,
          observers: [_stackDepth],
          onGenerateInitialRoutes: (_, _) => [
            _route(
              widget.rebuildOf == null
                  ? const _MethodStep()
                  : const _AudienceStep(),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoneHandle {
  bool active = false;
  Future<void> Function()? finish;
}

class _StackDepthObserver extends NavigatorObserver with ChangeNotifier {
  int depth = 0;

  void _set(int value) {
    depth = value;
    WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(depth + 1);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(depth - 1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(depth - 1);
}

class _FlowScope extends InheritedWidget {
  const _FlowScope({required this.state, required super.child});

  final _ConnectFlowState state;

  static _ConnectFlowState of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FlowScope>()!.state;

  @override
  bool updateShouldNotify(_FlowScope oldWidget) => false;
}

/// 步驟頁的共同骨架：固定 bar、進度與限寬內容。第一頁的 leading 是關閉或「取消」，其餘是返回。
class _StepScaffold extends StatelessWidget {
  const _StepScaffold({
    required this.title,
    required this.children,
    this.step,
    this.primaryLabel,
    this.primaryKey,
    this.primaryEnabled = true,
    this.onPrimary,
  });

  final String title;
  final int? step;
  final List<Widget> children;
  final String? primaryLabel;
  final Key? primaryKey;
  final bool primaryEnabled;
  final VoidCallback? onPrimary;

  @override
  Widget build(BuildContext context) {
    final flow = _FlowScope.of(context);
    final isFirst = !(ModalRoute.of(context)?.canPop ?? false);
    final theme = Theme.of(context);
    final step = this.step;
    final closesFlow = isFirst && primaryLabel == null;
    return PopScope(
      canPop: !closesFlow,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(flow.requestLeave());
      },
      child: Scaffold(
        appBar: TpAppBar(
          role: closesFlow
              ? TpAppBarRole.modalContent
              : isFirst
              ? TpAppBarRole.modalForm
              : TpAppBarRole.detail,
          title: Text(title),
          onCancel: () => unawaited(flow.requestLeave()),
          primaryActionLabel: primaryLabel,
          primaryActionKey: primaryKey,
          primaryActionEnabled: primaryEnabled,
          onPrimaryAction: onPrimary,
        ),
        body: AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: TpSpacing.s8),
            children: [
              if (step != null)
                Padding(
                  key: const ValueKey('bot-connect-progress'),
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s7,
                    TpSpacing.s3,
                    TpSpacing.s7,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '第 $step 步，共 $_tokenStepCount 步',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: TpSpacing.s2),
                      TpProgressBar(
                        value: step / _tokenStepCount,
                        semanticLabel: null,
                      ),
                    ],
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// 第一步：選擇連線方式。
class _MethodStep extends StatelessWidget {
  const _MethodStep();

  @override
  Widget build(BuildContext context) {
    final flow = _FlowScope.of(context);
    return _StepScaffold(
      title: '接上新的 Bot',
      children: [
        const ThirdPartyIntro('接上後，Bot 就能以你的身分查看或整理行程，之後可隨時在「我的 Bot」撤銷。'),
        TpSettingsGroup(
          title: '選擇連線方式',
          children: [
            TpSettingsRow(
              key: const ValueKey('bot-connect-method-oauth'),
              leading: const Icon(
                CupertinoIcons.person_crop_circle_badge_checkmark,
              ),
              title: '登入授權（OAuth）',
              subtitle:
                  '在 Bot 那邊用 Tripline 帳號登入並同意權限，不用複製權杖。'
                  '適合支援 MCP 登入授權的 AI 助理，例如 Claude、ChatGPT。',
              trailing: const _Chevron(),
              onTap: () => flow.push(const _LoginAuthorizationStep()),
            ),
            TpSettingsRow(
              key: const ValueKey('bot-connect-method-token'),
              leading: const Icon(CupertinoIcons.lock_shield),
              title: '存取權杖',
              subtitle:
                  '建立一組存取權杖，貼進 Bot 設定的 Authorization header。'
                  '適合只能填固定 header 的 Bot 或自動化工具，例如 MuseBot、群組聊天 bot、自己寫的腳本。',
              trailing: const _Chevron(),
              onTap: () => flow.push(const _AudienceStep()),
            ),
          ],
        ),
      ],
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.chevron_forward,
    size: 17,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// 登入授權：MCP 網址與通用步驟，不建立存取權杖。
class _LoginAuthorizationStep extends StatelessWidget {
  const _LoginAuthorizationStep();

  @override
  Widget build(BuildContext context) {
    final flow = _FlowScope.of(context);
    return _StepScaffold(
      title: '登入授權',
      primaryLabel: '完成',
      primaryKey: const ValueKey('bot-connect-oauth-done'),
      onPrimary: () => unawaited(flow.leave()),
      children: [
        const ThirdPartyIntro(
          '這個方式不會建立存取權杖。把下面的 MCP 網址加進 Bot，再到 Bot 那邊登入 Tripline 並同意權限。',
        ),
        TpSettingsGroup(
          title: 'MCP 網址',
          children: [
            _CopyableText(
              text: kPublicMcpUrl,
              textKey: const ValueKey('bot-connect-mcp-url'),
              copyTooltip: '複製 MCP 網址',
              notice: '已複製 MCP 網址',
            ),
          ],
        ),
        const _NumberedSteps([
          '在 Bot 的連接器或 MCP 設定加入上面的網址，不必填 client ID 或 secret。',
          '連線時會跳出 Tripline 登入頁，用你的帳號登入。',
          '確認要給的存取範圍與行程範圍，按同意。',
          '完成後，它會出現在「我的 Bot」，可隨時撤銷。',
        ]),
      ],
    );
  }
}

/// 第 1 步：誰會使用。
class _AudienceStep extends StatelessWidget {
  const _AudienceStep();

  @override
  Widget build(BuildContext context) {
    final flow = _FlowScope.of(context);
    final draft = flow._draft;
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => _StepScaffold(
        title: flow.widget.rebuildOf == null ? '誰會使用' : '重新建立：誰會使用',
        step: 1,
        primaryLabel: '下一步',
        primaryKey: const ValueKey('bot-connect-next'),
        primaryEnabled: draft.audience != null,
        onPrimary: () => flow.push(const _ScopeStep()),
        children: [
          ThirdPartyIntro(
            flow.widget.rebuildOf == null
                ? '會建立一組存取權杖，讓 Bot 以你的身分存取行程。誰會使用這組存取權杖？'
                : '會用「${flow.widget.rebuildOf!.name}」的設定建立一組新的存取權杖，每一步都可以修改。誰會使用這組存取權杖？',
          ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                key: const ValueKey('bot-connect-audience-self'),
                title: '只有我自己',
                subtitle: '個人用的 Bot，預設可查看與修改全部行程',
                selected: draft.audience == ConnectAudience.self,
                inMutuallyExclusiveGroup: true,
                onTap: () => draft.chooseAudience(ConnectAudience.self),
              ),
              TpSettingsRow(
                key: const ValueKey('bot-connect-audience-group'),
                title: '群組裡的 bot（多人共用）',
                subtitle: '群組成員都能用它，預設只能查看指定的行程',
                selected: draft.audience == ConnectAudience.group,
                inMutuallyExclusiveGroup: true,
                onTap: () => draft.chooseAudience(ConnectAudience.group),
              ),
            ],
          ),
          if (draft.audience == ConnectAudience.group)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: GroupBotWarning(hasWriteScope: draft.hasWriteScope),
            ),
        ],
      ),
    );
  }
}

/// 第 2 步：存取範圍。
class _ScopeStep extends StatelessWidget {
  const _ScopeStep();

  @override
  Widget build(BuildContext context) {
    final flow = _FlowScope.of(context);
    final draft = flow._draft;
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => _StepScaffold(
        title: '存取範圍',
        step: 2,
        primaryLabel: '下一步',
        primaryKey: const ValueKey('bot-connect-next'),
        primaryEnabled: draft.canLeaveScopes,
        onPrimary: () => flow.push(const _TripRangeStep()),
        children: [
          const ThirdPartyIntro('這組存取權杖可以做哪些事？至少要選一項。'),
          if (draft.audience == ConnectAudience.group)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                TpSpacing.s3,
                TpSpacing.s4,
                0,
              ),
              child: GroupBotWarning(hasWriteScope: draft.hasWriteScope),
            ),
          TpSettingsGroup(
            children: [
              for (final scope in kAccessScopes)
                TpSettingsRow(
                  title: accessScopeLabel(scope),
                  subtitle: accessScopeDetail(scope),
                  trailing: Switch.adaptive(
                    key: ValueKey('bot-connect-scope-$scope'),
                    value: draft.scopes.contains(scope),
                    onChanged: (on) => draft.setScope(scope, on),
                  ),
                ),
            ],
          ),
          const AccessScopeFootnote(),
        ],
      ),
    );
  }
}

/// 第 3 步：行程範圍。
class _TripRangeStep extends ConsumerWidget {
  const _TripRangeStep();

  static const _roleLabels = {
    'owner': '擁有者',
    'admin': '管理員',
    'member': '共編成員',
    'viewer': '檢視成員',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = _FlowScope.of(context);
    final draft = flow._draft;
    final tripsAsync = ref.watch(myTripsProvider);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final range = draft.tripRange;
        return _StepScaffold(
          title: '行程範圍',
          step: 3,
          primaryLabel: '下一步',
          primaryKey: const ValueKey('bot-connect-next'),
          primaryEnabled: draft.canLeaveTripRange,
          onPrimary: () => flow.push(const _NameExpiryStep()),
          children: [
            const ThirdPartyIntro('這組存取權杖能碰哪些行程？'),
            TpSettingsGroup(
              children: [
                TpSettingsRow(
                  key: const ValueKey('bot-connect-range-all'),
                  title: '全部行程',
                  subtitle: '包含之後新建或加入的行程',
                  selected: range.isAll,
                  inMutuallyExclusiveGroup: true,
                  onTap: draft.chooseAllTrips,
                ),
                TpSettingsRow(
                  key: const ValueKey('bot-connect-range-selected'),
                  title: '指定行程',
                  subtitle: '只能碰下面勾選的行程',
                  selected: !range.isAll,
                  inMutuallyExclusiveGroup: true,
                  onTap: draft.chooseSelectedTrips,
                ),
              ],
            ),
            if (!range.isAll)
              tripsAsync.when(
                loading: () => const SizedBox(
                  height: 240,
                  child: AppListLoadingSkeleton(itemCount: 3),
                ),
                error: (error, stackTrace) => Padding(
                  padding: const EdgeInsets.all(TpSpacing.s4),
                  child: ThirdPartyErrorPanel(
                    message: '無法載入行程',
                    onRetry: () => ref.invalidate(myTripsProvider),
                  ),
                ),
                data: (trips) => trips.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(TpSpacing.s8),
                        child: Center(child: Text('還沒有行程')),
                      )
                    : TpSettingsGroup(
                        title: range.tripIds.isEmpty
                            ? '選擇行程（至少一個）'
                            : '已選 ${range.tripIds.length} 個行程',
                        children: [
                          for (final trip in trips)
                            TpSettingsRow(
                              key: ValueKey('bot-connect-trip-${trip.tripId}'),
                              title: trip.name,
                              subtitle: trip.role == null
                                  ? null
                                  : '你的角色：${_roleLabels[trip.role] ?? trip.role}',
                              selected: range.tripIds.contains(trip.tripId),
                              onTap: () => draft.toggleTrip(trip.tripId),
                            ),
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }
}

/// 第 4 步：名稱與到期日，按「建立」送出。
class _NameExpiryStep extends ConsumerStatefulWidget {
  const _NameExpiryStep();

  @override
  ConsumerState<_NameExpiryStep> createState() => _NameExpiryStepState();
}

class _NameExpiryStepState extends ConsumerState<_NameExpiryStep> {
  late final _ConnectFlowState _flow = _FlowScope.of(context);
  late final TextEditingController _nameController = TextEditingController(
    text: _flow._draft.name,
  );
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickCustomExpiry() async {
    final draft = _flow._draft;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showAppDatePicker(
      context,
      initialDate: today.add(Duration(days: draft.expiresInDays)),
      firstDate: today.add(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: kAccessTokenMaxExpiryDays)),
    );
    if (picked == null || !mounted) return;
    draft.chooseCustomExpiry(picked);
  }

  Future<void> _submit() async {
    final draft = _flow._draft;
    if (_submitting || !draft.canSubmit) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final created = await ref
          .read(accountRepositoryProvider)
          .createAccessToken(
            name: draft.name.trim(),
            scopes: draft.orderedScopes,
            tripRange: draft.tripRange,
            expiresInDays: draft.expiresInDays,
          );
      if (!mounted) return;
      ref.invalidate(myBotsProvider);
      HapticFeedback.lightImpact();
      _flow.showDone(created);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = userFacingApiError(
          error,
          fallback: '建立存取權杖失敗，請稍後再試',
          byCode: const {
            'ACCESS_TOKEN_LIMIT_REACHED':
                '最多只能有 10 組存取權杖。請先到「我的 Bot」撤銷不用的，再回來建立。',
          },
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _flow._draft;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => _StepScaffold(
        title: '名稱與到期日',
        step: 4,
        primaryLabel: '建立',
        primaryKey: const ValueKey('bot-connect-create'),
        primaryEnabled: !_submitting && draft.canSubmit,
        onPrimary: () => unawaited(_submit()),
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
                onRetry: _submitting ? null : () => unawaited(_submit()),
              ),
            ),
          TpSettingsGroup(
            title: '名稱',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                child: TextField(
                  key: const ValueKey('bot-connect-name'),
                  controller: _nameController,
                  enabled: !_submitting,
                  onChanged: draft.setName,
                  onSubmitted: (_) => unawaited(_submit()),
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(kAccessTokenNameMaxLength),
                  ],
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: draft.audience == ConnectAudience.group
                        ? '例如「旅遊群組 bot」'
                        : '例如「我的行程助理」',
                  ),
                ),
              ),
            ],
          ),
          TpSettingsGroup(
            title: '到期日',
            children: [
              for (final days in kConnectExpiryPresets)
                TpSettingsRow(
                  key: ValueKey('bot-connect-expiry-$days'),
                  title: days == kAccessTokenDefaultExpiryDays
                      ? '$days 天（建議）'
                      : '$days 天',
                  selected:
                      draft.customExpiry == null && draft.expiresInDays == days,
                  inMutuallyExclusiveGroup: true,
                  onTap: _submitting
                      ? null
                      : () => draft.chooseExpiryPreset(days),
                ),
              TpSettingsRow(
                key: const ValueKey('bot-connect-expiry-custom'),
                title: '自訂日期',
                value: draft.customExpiry == null
                    ? null
                    : formatAppFullDate(context, draft.customExpiry!),
                onTap: _submitting
                    ? null
                    : () => unawaited(_pickCustomExpiry()),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s7),
            child: Text(
              '最長 $kAccessTokenMaxExpiryDays 天。到期後自動失效，需要時再重新建立。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 第 5 步：完成。唯一一次顯示完整的存取權杖與設定片段；重新建立時離開前詢問是否撤銷舊的。
class _DoneStep extends ConsumerStatefulWidget {
  const _DoneStep({required this.created});

  final CreatedAccessToken created;

  @override
  ConsumerState<_DoneStep> createState() => _DoneStepState();
}

class _DoneStepState extends ConsumerState<_DoneStep> {
  late final _ConnectFlowState _flow = _FlowScope.of(context);
  bool _copied = false;
  bool _finishing = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _flow._doneHandle.finish = _finish;
  }

  Future<void> _copy(String text, String notice) async {
    await copyWithNotice(context, text, notice: notice);
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _finish() async {
    if (_finishing) return;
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
    final original = _flow.widget.rebuildOf;
    var originalRevoked = false;
    if (original != null) {
      final revoke = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '撤銷舊的「${original.name}」？',
        message:
            '「${original.name}」會立即失去存取權，已經貼在工具裡的設定會失效，無法復原。'
            '也可以先保留，等新的存取權杖換進 Bot 設定後再撤銷。',
        confirmLabel: '撤銷',
        cancelLabel: '先保留',
      );
      if (!mounted) return;
      if (revoke) {
        setState(() {
          _finishing = true;
          _errorText = null;
        });
        try {
          await ref
              .read(accountRepositoryProvider)
              .revokeAccessToken(original.id);
        } on Object {
          if (!mounted) return;
          setState(() {
            _finishing = false;
            _errorText = '撤銷舊的存取權杖失敗，請重試；也可以之後到「我的 Bot」撤銷。';
          });
          return;
        }
        if (!mounted) return;
        originalRevoked = true;
        showAppNotice(context, '已撤銷「${original.name}」');
      }
    }
    ref.invalidate(myBotsProvider);
    await _flow.leave(
      originalRevoked: original == null ? null : originalRevoked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalInstant,
        title: const Text('存取權杖已建立'),
        primaryActionLabel: '完成',
        primaryActionKey: const ValueKey('bot-connect-done'),
        primaryActionEnabled: !_finishing,
        onPrimaryAction: () => unawaited(_finish()),
      ),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.form,
        child: ListView(
          padding: const EdgeInsets.only(bottom: TpSpacing.s8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s7,
                TpSpacing.s3,
                TpSpacing.s7,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '第 $_tokenStepCount 步，共 $_tokenStepCount 步',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s2),
                  const TpProgressBar(value: 1, semanticLabel: null),
                ],
              ),
            ),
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
                  onRetry: _finishing ? null : () => unawaited(_finish()),
                ),
              ),
            const SizedBox(height: TpSpacing.s4),
            Icon(
              CupertinoIcons.checkmark_seal_fill,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: TpSpacing.s3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: Text(
                '現在複製「${widget.created.accessToken.name}」',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: TpSpacing.s2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: Text(
                '這是唯一一次顯示完整的存取權杖。離開這頁後只看得到末四碼；遺失了就撤銷再建立一組。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            TpSettingsGroup(
              title: '存取權杖',
              children: [
                _CopyableText(
                  text: widget.created.token,
                  textKey: const ValueKey('bot-connect-secret'),
                  copyTooltip: '複製存取權杖',
                  notice: '已複製存取權杖',
                  onCopy: _copy,
                ),
              ],
            ),
            TpSettingsGroup(
              title: '在 Bot 的 MCP 設定填入',
              children: [
                TpSettingsRow(
                  title: 'MCP 網址',
                  subtitle: kPublicMcpUrl,
                  trailing: _CopyButton(
                    text: kPublicMcpUrl,
                    tooltip: '複製 MCP 網址',
                    notice: '已複製 MCP 網址',
                  ),
                ),
                TpSettingsRow(
                  key: const ValueKey('bot-connect-header'),
                  title: 'Authorization header',
                  subtitle: 'Bearer ${widget.created.token}',
                  trailing: _CopyButton(
                    text: 'Bearer ${widget.created.token}',
                    tooltip: '複製 Authorization header',
                    notice: '已複製 Authorization header',
                    onCopy: _copy,
                  ),
                ),
              ],
            ),
            TpSettingsGroup(
              title: '範例：常見的 mcp.json 格式',
              children: [
                _CopyableText(
                  text: _exampleMcpJson(widget.created.token),
                  textKey: const ValueKey('bot-connect-example-json'),
                  copyTooltip: '複製範例 mcp.json',
                  notice: '已複製範例 mcp.json',
                  onCopy: _copy,
                  monospace: true,
                ),
              ],
            ),
            const ThirdPartyIntro(
              '實際欄位名稱依 Bot 而定，以 Bot 的說明為準。設定好之後，它會出現在「我的 Bot」。',
            ),
          ],
        ),
      ),
    );
  }
}

class _CopyableText extends StatelessWidget {
  const _CopyableText({
    required this.text,
    required this.textKey,
    required this.copyTooltip,
    required this.notice,
    this.onCopy,
    this.monospace = false,
  });

  final String text;
  final Key textKey;
  final String copyTooltip;
  final String notice;
  final Future<void> Function(String text, String notice)? onCopy;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = monospace
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s1,
        TpSpacing.s2,
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(text, key: textKey, style: style),
          ),
          _CopyButton(
            text: text,
            tooltip: copyTooltip,
            notice: notice,
            onCopy: onCopy,
          ),
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({
    required this.text,
    required this.tooltip,
    required this.notice,
    this.onCopy,
  });

  final String text;
  final String tooltip;
  final String notice;
  final Future<void> Function(String text, String notice)? onCopy;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    constraints: const BoxConstraints(
      minWidth: TpSpacing.tapMin,
      minHeight: TpSpacing.tapMin,
    ),
    icon: const Icon(CupertinoIcons.doc_on_doc),
    onPressed: () => unawaited(
      onCopy?.call(text, notice) ??
          copyWithNotice(context, text, notice: notice),
    ),
  );
}

class _NumberedSteps extends StatelessWidget {
  const _NumberedSteps(this.steps);

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s7,
        TpSpacing.s4,
        TpSpacing.s7,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: TpSpacing.s2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text('${i + 1}.', style: style)),
                  Expanded(child: Text(steps[i], style: style)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
