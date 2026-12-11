/// PROTOTYPE（#1767，丟棄式）：「存取權杖」頁三個變體。
///
/// 三個變體在 Account sheet「安全性」群組的同一個入口下切換（`?page=tokens&variant=A|B|C`
/// 或底部浮動切換列），全部用記憶體假資料，不接 API。
///
/// - A：設定清單＋整頁表單（iOS「設定」App 的 drill-down 慣例）
/// - B：卡片列表＋三步驟建立（先問「誰會用」，再問範圍、到期）
/// - C：單頁精簡＋預設組合（唯讀／可編輯／自訂，明文在列表頂端就地顯示一次）
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../app/adaptive.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../../ui/tp_settings_group.dart';
import 'proto_data.dart';
import 'proto_shared.dart';

/// 建立表單的草稿（各變體共用的資料形狀，不共用版面）。
class _Draft {
  String name = '';
  bool forGroupBot = false;
  Set<ProtoScope> scopes = {ProtoScope.tripsRead};
  Set<String>? tripIds; // null＝全部行程
  int? expiryPresetDays = protoDefaultExpiryDays;
  DateTime? customExpiry;

  DateTime get expiresAt {
    if (customExpiry != null) return customExpiry!;
    return DateTime.now().add(Duration(days: expiryPresetDays!));
  }

  bool get hasWriteScope => scopes.any((s) => s.isWrite);
  bool get isValid =>
      name.trim().isNotEmpty &&
      scopes.isNotEmpty &&
      (tripIds == null || tripIds!.isNotEmpty);

  ProtoToken toToken(String secret) => ProtoToken(
    id: 'tok${DateTime.now().microsecondsSinceEpoch}',
    name: name.trim(),
    scopes: {...scopes},
    tripIds: tripIds == null ? null : {...tripIds!},
    createdAt: DateTime.now(),
    expiresAt: expiresAt,
    lastFour: secret.substring(secret.length - 4),
    forGroupBot: forGroupBot,
  );
}

String _expiryText(BuildContext context, DateTime date) {
  final days = date.difference(DateTime.now()).inDays + 1;
  return '${formatAppFullDate(context, date)}（$days 天後）';
}

Future<void> _revoke(
  BuildContext context,
  ProtoToken token,
  VoidCallback onRevoked,
) async {
  final ok = await protoConfirmRevoke(
    context,
    name: token.name,
    impact: '使用這組存取權杖的第三方工具會立即無法存取你的行程。',
  );
  if (!ok || !context.mounted) return;
  onRevoked();
  showAppNotice(context, '已撤銷「${token.name}」');
}

// ════════════════════════════════════════════════════════════════════
// 變體 A：設定清單＋整頁表單
// ════════════════════════════════════════════════════════════════════

class AccessTokensVariantA extends StatefulWidget {
  const AccessTokensVariantA({super.key});

  static const label = '設定清單＋整頁表單';

  @override
  State<AccessTokensVariantA> createState() => _AccessTokensVariantAState();
}

class _AccessTokensVariantAState extends State<AccessTokensVariantA> {
  final _tokens = protoInitialTokens();

  Future<void> _create() async {
    final created = await Navigator.of(context).push<(ProtoToken, String)>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _CreateFormA(),
      ),
    );
    if (created == null || !mounted) return;
    setState(() => _tokens.insert(0, created.$1));
    // 明文另開一頁、只顯示這一次。
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            _SecretRevealPageA(token: created.$1, secret: created.$2),
      ),
    );
  }

  Future<void> _open(ProtoToken token) async {
    final revoked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _TokenDetailA(token: token)),
    );
    if (revoked == true) setState(() => _tokens.remove(token));
  }

  @override
  Widget build(BuildContext context) {
    final active = _tokens.where((t) => !t.isExpired).toList();
    final expired = _tokens.where((t) => t.isExpired).toList();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('存取權杖'),
        actions: [
          TpToolbarIconButton(
            icon: CupertinoIcons.add,
            tooltip: '建立存取權杖',
            onPressed: () => unawaited(_create()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s7,
              TpSpacing.s3,
              TpSpacing.s7,
              0,
            ),
            child: Text(
              '存取權杖讓 MuseBot 這類只能帶固定 header 的工具以你的身分存取行程，'
              '只能用在公開 MCP，可隨時撤銷。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (active.isEmpty)
            const Padding(
              padding: EdgeInsets.all(TpSpacing.s8),
              child: Center(child: Text('還沒有存取權杖')),
            )
          else
            TpSettingsGroup(
              title: '使用中',
              children: [
                for (final t in active)
                  TpSettingsRow(
                    leading: Icon(
                      t.forGroupBot
                          ? CupertinoIcons.person_3
                          : CupertinoIcons.lock_shield,
                    ),
                    title: t.name,
                    subtitle:
                        '${protoScopeSummary(t.scopes)} · ${protoTripSummary(t.tripIds)}\n'
                        '${protoExpiryLabel(t)} · 上次使用 ${protoRelative(t.lastUsedAt)}',
                    onTap: () => unawaited(_open(t)),
                  ),
              ],
            ),
          if (expired.isNotEmpty)
            TpSettingsGroup(
              title: '已過期',
              children: [
                for (final t in expired)
                  TpSettingsRow(
                    leading: const Icon(CupertinoIcons.clock),
                    title: t.name,
                    subtitle: '已過期，第三方工具無法再使用',
                    onTap: () => unawaited(_open(t)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TokenDetailA extends StatelessWidget {
  const _TokenDetailA({required this.token});

  final ProtoToken token;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(token.name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          if (token.forGroupBot)
            const Padding(
              padding: EdgeInsets.fromLTRB(
                TpSpacing.s4,
                TpSpacing.s3,
                TpSpacing.s4,
                0,
              ),
              child: ProtoGroupBotWarning(),
            ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(title: '存取權杖', value: token.maskedValue),
              TpSettingsRow(
                title: '建立於',
                value: formatAppFullDate(context, token.createdAt),
              ),
              TpSettingsRow(
                title: token.isExpired ? '過期於' : '到期日',
                value: formatAppFullDate(context, token.expiresAt),
              ),
              TpSettingsRow(
                title: '上次使用',
                value: protoRelative(token.lastUsedAt),
              ),
            ],
          ),
          TpSettingsGroup(
            title: '存取範圍',
            children: [
              for (final s in ProtoScope.values.where(token.scopes.contains))
                TpSettingsRow(title: s.label, subtitle: s.detail),
            ],
          ),
          TpSettingsGroup(
            title: '行程範圍',
            children: [TpSettingsRow(title: protoTripSummary(token.tripIds))],
          ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                title: '撤銷存取權杖',
                destructive: true,
                onTap: () => unawaited(
                  _revoke(
                    context,
                    token,
                    () => Navigator.of(context).pop(true),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CreateFormA extends StatefulWidget {
  const _CreateFormA();

  @override
  State<_CreateFormA> createState() => _CreateFormAState();
}

class _CreateFormAState extends State<_CreateFormA> {
  final _d = _Draft();

  Future<void> _pickTrips() async {
    final picked = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute(
        builder: (_) => ProtoTripPickerPage(initial: _d.tripIds ?? {}),
      ),
    );
    if (picked != null) setState(() => _d.tripIds = picked);
  }

  Future<void> _pickCustomExpiry() async {
    final picked = await protoPickExpiryDate(context, _d.expiresAt);
    if (picked != null) {
      setState(() {
        _d.customExpiry = picked;
        _d.expiryPresetDays = null;
      });
    }
  }

  void _submit() {
    final secret = protoGenerateSecret();
    Navigator.of(context).pop((_d.toToken(secret), secret));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalForm,
        title: const Text('建立存取權杖'),
        onCancel: () => Navigator.of(context).pop(),
        primaryActionLabel: '建立',
        primaryActionEnabled: _d.isValid,
        onPrimaryAction: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          TpSettingsGroup(
            title: '名稱',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                child: TextField(
                  autofocus: false,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '例如「MuseBot 旅遊群組」',
                  ),
                  onChanged: (v) => setState(() => _d.name = v),
                ),
              ),
            ],
          ),
          TpSettingsGroup(
            title: '誰會使用',
            children: [
              TpSettingsRow(
                title: '只有我自己的工具',
                selected: !_d.forGroupBot,
                inMutuallyExclusiveGroup: true,
                onTap: () => setState(() => _d.forGroupBot = false),
              ),
              TpSettingsRow(
                title: '群組裡的 bot（多人共用）',
                selected: _d.forGroupBot,
                inMutuallyExclusiveGroup: true,
                onTap: () => setState(() => _d.forGroupBot = true),
              ),
            ],
          ),
          if (_d.forGroupBot)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
              child: ProtoGroupBotWarning(hasWriteScope: _d.hasWriteScope),
            ),
          TpSettingsGroup(
            title: '存取範圍',
            children: [
              for (final s in ProtoScope.values)
                TpSettingsRow(
                  title: s.label,
                  subtitle: s.detail,
                  trailing: Switch.adaptive(
                    value: _d.scopes.contains(s),
                    onChanged: (on) => setState(() {
                      on ? _d.scopes.add(s) : _d.scopes.remove(s);
                    }),
                  ),
                ),
            ],
          ),
          const ProtoScopeFootnote(),
          TpSettingsGroup(
            title: '行程範圍',
            children: [
              TpSettingsRow(
                title: '全部行程',
                subtitle: '包含之後新建或加入的行程',
                selected: _d.tripIds == null,
                inMutuallyExclusiveGroup: true,
                onTap: () => setState(() => _d.tripIds = null),
              ),
              TpSettingsRow(
                title: '指定行程',
                value: _d.tripIds == null ? null : protoTripSummary(_d.tripIds),
                onTap: () => unawaited(_pickTrips()),
              ),
            ],
          ),
          TpSettingsGroup(
            title: '到期日',
            children: [
              for (final days in protoExpiryPresets)
                TpSettingsRow(
                  title: days == protoDefaultExpiryDays
                      ? '$days 天（建議）'
                      : '$days 天',
                  selected: _d.expiryPresetDays == days,
                  inMutuallyExclusiveGroup: true,
                  onTap: () => setState(() {
                    _d.expiryPresetDays = days;
                    _d.customExpiry = null;
                  }),
                ),
              TpSettingsRow(
                title: '自訂日期',
                value: _d.customExpiry == null
                    ? null
                    : formatAppFullDate(context, _d.customExpiry!),
                onTap: () => unawaited(_pickCustomExpiry()),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s7),
            child: Text(
              '最長 90 天。到期後自動失效，需要時再建立一組。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SecretRevealPageA extends StatefulWidget {
  const _SecretRevealPageA({required this.token, required this.secret});

  final ProtoToken token;
  final String secret;

  @override
  State<_SecretRevealPageA> createState() => _SecretRevealPageAState();
}

class _SecretRevealPageAState extends State<_SecretRevealPageA> {
  bool _copied = false;

  Future<void> _done() async {
    if (!_copied && !await protoConfirmLeaveWithoutCopy(context)) return;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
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
              '現在複製「${widget.token.name}」',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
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
            ProtoSecretBox(
              secret: widget.secret,
              onCopied: () => setState(() => _copied = true),
            ),
            const SizedBox(height: TpSpacing.s4),
            const ProtoUsageHint(),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
// 變體 B：卡片列表＋三步驟建立
// ════════════════════════════════════════════════════════════════════

class AccessTokensVariantB extends StatefulWidget {
  const AccessTokensVariantB({super.key});

  static const label = '卡片列表＋三步驟建立';

  @override
  State<AccessTokensVariantB> createState() => _AccessTokensVariantBState();
}

class _AccessTokensVariantBState extends State<AccessTokensVariantB> {
  final _tokens = protoInitialTokens();

  Future<void> _create() async {
    final token = await Navigator.of(context).push<ProtoToken>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _CreateWizardB(),
      ),
    );
    if (token != null) setState(() => _tokens.insert(0, token));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TpAppBar(role: TpAppBarRole.detail, title: Text('存取權杖')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s3,
          TpSpacing.s4,
          120,
        ),
        children: [
          TpFilledButton(
            label: '建立存取權杖',
            onPressed: () => unawaited(_create()),
          ),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '給只能帶固定 header 的第三方工具（例如 MuseBot）。Claude 這類支援登入授權的工具，請改用「已連結的應用」。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s4),
          if (_tokens.isEmpty)
            const Padding(
              padding: EdgeInsets.all(TpSpacing.s8),
              child: Center(child: Text('還沒有存取權杖')),
            ),
          for (final t in _tokens) ...[
            _TokenCardB(
              token: t,
              onRevoke: () => unawaited(
                _revoke(context, t, () => setState(() => _tokens.remove(t))),
              ),
            ),
            const SizedBox(height: TpSpacing.s3),
          ],
        ],
      ),
    );
  }
}

class _TokenCardB extends StatelessWidget {
  const _TokenCardB({required this.token, required this.onRevoke});

  final ProtoToken token;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = token.expiresAt.difference(token.createdAt).inHours;
    final left = token.expiresAt.difference(DateTime.now()).inHours;
    final ratio = total <= 0 ? 0.0 : (left / total).clamp(0.0, 1.0).toDouble();
    return Opacity(
      opacity: token.isExpired ? 0.6 : 1.0,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(TpRadius.xl),
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(token.name, style: theme.textTheme.titleLarge),
                  ),
                  if (token.forGroupBot) const ProtoBadge(label: '群組 bot'),
                ],
              ),
              const SizedBox(height: TpSpacing.s1),
              Text(
                token.maskedValue,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'Menlo',
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: TpSpacing.s3),
              Wrap(
                spacing: TpSpacing.s1,
                runSpacing: TpSpacing.s1,
                children: [
                  for (final s in ProtoScope.values.where(
                    token.scopes.contains,
                  ))
                    ProtoBadge(label: s.label, emphasis: s.isWrite),
                ],
              ),
              const SizedBox(height: TpSpacing.s2),
              Row(
                children: [
                  Icon(
                    CupertinoIcons.map,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: TpSpacing.s1),
                  Expanded(
                    child: Text(
                      protoTripSummary(token.tripIds),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TpSpacing.s3),
              ClipRRect(
                borderRadius: BorderRadius.circular(TpRadius.pill),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  backgroundColor: scheme.surfaceContainerHigh,
                  color: token.expiresSoon ? scheme.error : scheme.tintFill,
                ),
              ),
              const SizedBox(height: TpSpacing.s1),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${protoExpiryLabel(token)} · 上次使用 ${protoRelative(token.lastUsedAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: token.expiresSoon
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                      minimumSize: const Size(
                        TpSpacing.tapMin,
                        TpSpacing.tapMin,
                      ),
                    ),
                    onPressed: onRevoke,
                    child: Text('撤銷', semanticsLabel: '撤銷 ${token.name}'),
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

class _CreateWizardB extends StatefulWidget {
  const _CreateWizardB();

  @override
  State<_CreateWizardB> createState() => _CreateWizardBState();
}

class _CreateWizardBState extends State<_CreateWizardB> {
  final _d = _Draft();
  int _step = 0; // 0 誰會用、1 範圍、2 名稱與到期、3 明文
  String? _secret;
  ProtoToken? _created;
  bool _copied = false;

  bool get _canNext => switch (_step) {
    0 => true,
    1 => _d.scopes.isNotEmpty && (_d.tripIds == null || _d.tripIds!.isNotEmpty),
    2 => _d.name.trim().isNotEmpty,
    _ => true,
  };

  Future<void> _next() async {
    if (_step == 2) {
      final secret = protoGenerateSecret();
      setState(() {
        _secret = secret;
        _created = _d.toToken(secret);
        _step = 3;
      });
      return;
    }
    if (_step == 3) {
      if (!_copied && !await protoConfirmLeaveWithoutCopy(context)) return;
      if (mounted) Navigator.of(context).pop(_created);
      return;
    }
    setState(() => _step++);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primaryLabel = switch (_step) {
      2 => '建立',
      3 => '完成',
      _ => '下一步',
    };
    final body = switch (_step) {
      0 => _stepWho(context),
      1 => _stepScope(context),
      2 => _stepNameExpiry(context),
      _ => _stepSecret(context),
    };
    return PopScope(
      canPop: _step < 3,
      child: Scaffold(
        appBar: _step == 3
            ? TpAppBar(
                role: TpAppBarRole.modalInstant,
                title: const Text('存取權杖已建立'),
                primaryActionLabel: primaryLabel,
                onPrimaryAction: () => unawaited(_next()),
              )
            : TpAppBar(
                role: TpAppBarRole.modalForm,
                title: Text('建立存取權杖（${_step + 1}／3）'),
                onCancel: () => Navigator.of(context).pop(),
                primaryActionLabel: primaryLabel,
                primaryActionEnabled: _canNext,
                onPrimaryAction: () => unawaited(_next()),
              ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s3,
            TpSpacing.s4,
            120,
          ),
          children: [
            if (_step < 3) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(TpRadius.pill),
                child: LinearProgressIndicator(
                  value: (_step + 1) / 3,
                  minHeight: 4,
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  color: theme.colorScheme.tintFill,
                ),
              ),
              const SizedBox(height: TpSpacing.s4),
            ],
            ...body,
            if (_step > 0 && _step < 3) ...[
              const SizedBox(height: TpSpacing.s4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(CupertinoIcons.chevron_back, size: 16),
                  label: const Text('上一步'),
                  onPressed: () => setState(() => _step--),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _title(BuildContext context, String text, String sub) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: theme.textTheme.headlineSmall),
        const SizedBox(height: TpSpacing.s1),
        Text(
          sub,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: TpSpacing.s4),
      ],
    );
  }

  List<Widget> _stepWho(BuildContext context) => [
    _title(context, '誰會使用這組存取權杖？', '決定之後的建議範圍。'),
    _ChoiceCardB(
      icon: CupertinoIcons.person,
      title: '只有我自己的工具',
      body: '例如自己電腦上的腳本或個人 bot。',
      selected: !_d.forGroupBot,
      onTap: () => setState(() => _d.forGroupBot = false),
    ),
    const SizedBox(height: TpSpacing.s3),
    _ChoiceCardB(
      icon: CupertinoIcons.person_3,
      title: '群組裡的 bot',
      body: '例如 LINE／Telegram 群組裡的 MuseBot，多人共用同一組。',
      selected: _d.forGroupBot,
      onTap: () => setState(() {
        _d.forGroupBot = true;
        // 選群組 bot 時把範圍收回只讀（ADR-0014：建議只給讀取）。
        _d.scopes = {ProtoScope.tripsRead};
      }),
    ),
    if (_d.forGroupBot) ...[
      const SizedBox(height: TpSpacing.s4),
      const ProtoGroupBotWarning(),
    ],
  ];

  List<Widget> _stepScope(BuildContext context) => [
    _title(context, '可以做什麼？', '預設只能讀取行程。之後無法修改，只能撤銷再建立。'),
    if (_d.forGroupBot && _d.hasWriteScope) ...[
      const ProtoGroupBotWarning(hasWriteScope: true),
      const SizedBox(height: TpSpacing.s3),
    ],
    TpGroupedSurface(
      children: [
        for (final s in ProtoScope.values)
          CheckboxListTile.adaptive(
            value: _d.scopes.contains(s),
            title: Text(s.label),
            subtitle: Text(s.detail),
            onChanged: (on) => setState(() {
              on == true ? _d.scopes.add(s) : _d.scopes.remove(s);
            }),
          ),
      ],
    ),
    const SizedBox(height: TpSpacing.s2),
    const ProtoScopeFootnote(),
    const SizedBox(height: TpSpacing.s5),
    Text('哪些行程？', style: Theme.of(context).textTheme.titleMedium),
    const SizedBox(height: TpSpacing.s2),
    TpSegmentedControl<bool>(
      value: _d.tripIds == null,
      options: const {true: '全部行程', false: '指定行程'},
      onChanged: (all) => setState(() => _d.tripIds = all ? null : <String>{}),
    ),
    const SizedBox(height: TpSpacing.s3),
    if (_d.tripIds != null)
      TpGroupedSurface(
        children: [
          for (final trip in protoTrips)
            CheckboxListTile.adaptive(
              value: _d.tripIds!.contains(trip.id),
              title: Text(trip.name),
              subtitle: Text('你的角色：${protoRoleLabel(trip.role)}'),
              onChanged: (on) => setState(() {
                on == true
                    ? _d.tripIds!.add(trip.id)
                    : _d.tripIds!.remove(trip.id);
              }),
            ),
        ],
      )
    else
      Text(
        '包含之後新建或加入的行程。',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
  ];

  List<Widget> _stepNameExpiry(BuildContext context) => [
    _title(context, '取個名字，設定到期日', '名字只給你自己辨識。'),
    TextField(
      decoration: const InputDecoration(
        labelText: '名稱',
        hintText: '例如「MuseBot 旅遊群組」',
      ),
      onChanged: (v) => setState(() => _d.name = v),
    ),
    const SizedBox(height: TpSpacing.s5),
    Text('多久後失效？', style: Theme.of(context).textTheme.titleMedium),
    const SizedBox(height: TpSpacing.s2),
    TpSegmentedControl<int>(
      value: _d.expiryPresetDays ?? -1,
      options: const {7: '7 天', 30: '30 天', 60: '60 天', 90: '90 天', -1: '自訂'},
      onChanged: (days) async {
        if (days == -1) {
          final picked = await protoPickExpiryDate(context, _d.expiresAt);
          if (picked != null) {
            setState(() {
              _d.customExpiry = picked;
              _d.expiryPresetDays = null;
            });
          }
        } else {
          setState(() {
            _d.expiryPresetDays = days;
            _d.customExpiry = null;
          });
        }
      },
    ),
    const SizedBox(height: TpSpacing.s2),
    Text(
      '到期：${_expiryText(context, _d.expiresAt)}。最長 90 天。',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    const SizedBox(height: TpSpacing.s5),
    TpGroupedSurface(
      children: [
        TpSettingsRow(title: '使用者', value: _d.forGroupBot ? '群組 bot' : '只有我'),
        TpSettingsRow(title: '存取範圍', subtitle: protoScopeSummary(_d.scopes)),
        TpSettingsRow(title: '行程範圍', value: protoTripSummary(_d.tripIds)),
      ],
    ),
  ];

  List<Widget> _stepSecret(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Text('只顯示這一次', style: theme.textTheme.headlineSmall),
      const SizedBox(height: TpSpacing.s1),
      Text(
        '把下面這串貼進「${_created!.name}」的設定。離開後只看得到末四碼。',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: TpSpacing.s4),
      ProtoSecretBox(
        secret: _secret!,
        onCopied: () => setState(() => _copied = true),
      ),
      const SizedBox(height: TpSpacing.s4),
      const ProtoUsageHint(),
    ];
  }
}

class _ChoiceCardB extends StatelessWidget {
  const _ChoiceCardB({
    required this.icon,
    required this.title,
    required this.body,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // ADR-0004：選取是中性底＋tint 前景，不用品牌色鋪底。
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(TpRadius.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(TpRadius.xl),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 28,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: selected ? scheme.primary : null,
                          fontWeight: selected ? FontWeight.w600 : null,
                        ),
                      ),
                      const SizedBox(height: TpSpacing.s1),
                      Text(
                        body,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(CupertinoIcons.checkmark, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
// 變體 C：單頁精簡＋預設組合
// ════════════════════════════════════════════════════════════════════

class AccessTokensVariantC extends StatefulWidget {
  const AccessTokensVariantC({super.key});

  static const label = '單頁精簡＋預設組合';

  @override
  State<AccessTokensVariantC> createState() => _AccessTokensVariantCState();
}

class _AccessTokensVariantCState extends State<AccessTokensVariantC> {
  final _tokens = protoInitialTokens();

  /// 剛建立、明文還在畫面上的那一組；按「我已複製」或離開頁面就清掉。
  ProtoToken? _fresh;
  String? _freshSecret;
  bool _copied = false;

  Future<void> _create() async {
    final result = await Navigator.of(context).push<(ProtoToken, String)>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _CreateSheetC(),
      ),
    );
    if (result == null) return;
    setState(() {
      _tokens.insert(0, result.$1);
      _fresh = result.$1;
      _freshSecret = result.$2;
      _copied = false;
    });
  }

  Future<void> _dismissFresh() async {
    if (!_copied && !await protoConfirmLeaveWithoutCopy(context)) return;
    setState(() {
      _fresh = null;
      _freshSecret = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('存取權杖'),
        actions: [
          TpToolbarIconButton(
            icon: CupertinoIcons.add,
            tooltip: '建立存取權杖',
            onPressed: () => unawaited(_create()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s3,
          TpSpacing.s4,
          120,
        ),
        children: [
          if (_fresh != null) ...[
            Material(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(TpRadius.lg),
              child: Padding(
                padding: const EdgeInsets.all(TpSpacing.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.eye,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: TpSpacing.s2),
                        Expanded(
                          child: Text(
                            '「${_fresh!.name}」只顯示這一次',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TpSpacing.s3),
                    ProtoSecretBox(
                      secret: _freshSecret!,
                      onCopied: () => setState(() => _copied = true),
                    ),
                    const SizedBox(height: TpSpacing.s2),
                    Text(
                      '離開這頁後只看得到末四碼。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: () => unawaited(_dismissFresh()),
                        child: const Text('我已複製'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TpSpacing.s4),
          ],
          TpGroupedSurface(
            children: [
              for (final t in _tokens)
                ListTile(
                  titleAlignment: ListTileTitleAlignment.top,
                  title: Row(
                    children: [
                      Flexible(child: Text(t.name)),
                      if (t.forGroupBot) ...[
                        const SizedBox(width: TpSpacing.s2),
                        const ProtoBadge(label: '群組 bot'),
                      ],
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: TpSpacing.s1),
                    child: Text(
                      '${t.maskedValue}\n'
                      '${protoScopeSummary(t.scopes)} · ${protoTripSummary(t.tripIds)}\n'
                      '${protoExpiryLabel(t)} · 上次使用 ${protoRelative(t.lastUsedAt)}',
                    ),
                  ),
                  trailing: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                      minimumSize: const Size(
                        TpSpacing.tapMin,
                        TpSpacing.tapMin,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => unawaited(
                      _revoke(
                        context,
                        t,
                        () => setState(() {
                          _tokens.remove(t);
                          if (_fresh == t) _fresh = null;
                        }),
                      ),
                    ),
                    child: Text('撤銷', semanticsLabel: '撤銷 ${t.name}'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: TpSpacing.s3),
          Text(
            '存取權杖只能用在公開 MCP。已過期的會保留 30 天後自動移除。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

enum _PresetC { readOnly, edit, custom }

class _CreateSheetC extends StatefulWidget {
  const _CreateSheetC();

  @override
  State<_CreateSheetC> createState() => _CreateSheetCState();
}

class _CreateSheetCState extends State<_CreateSheetC> {
  final _d = _Draft()..expiryPresetDays = null;
  var _preset = _PresetC.readOnly;

  @override
  void initState() {
    super.initState();
    _d.customExpiry = DateTime.now().add(
      const Duration(days: protoDefaultExpiryDays),
    );
  }

  void _applyPreset(_PresetC p) {
    setState(() {
      _preset = p;
      switch (p) {
        case _PresetC.readOnly:
          _d.scopes = {ProtoScope.tripsRead};
        case _PresetC.edit:
          _d.scopes = {
            ProtoScope.tripsRead,
            ProtoScope.tripsWrite,
            ProtoScope.favoritesRead,
            ProtoScope.favoritesWrite,
          };
        case _PresetC.custom:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalForm,
        title: const Text('建立存取權杖'),
        onCancel: () => Navigator.of(context).pop(),
        primaryActionLabel: '建立',
        primaryActionEnabled: _d.isValid,
        onPrimaryAction: () {
          final secret = protoGenerateSecret();
          Navigator.of(context).pop((_d.toToken(secret), secret));
        },
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s3,
          TpSpacing.s4,
          120,
        ),
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: '名稱',
              hintText: '例如「MuseBot 旅遊群組」',
            ),
            onChanged: (v) => setState(() => _d.name = v),
          ),
          const SizedBox(height: TpSpacing.s3),
          TpGroupedSurface(
            children: [
              SwitchListTile.adaptive(
                title: const Text('放進群組 bot 使用'),
                subtitle: const Text('多人共用同一組存取權杖'),
                value: _d.forGroupBot,
                onChanged: (on) {
                  setState(() => _d.forGroupBot = on);
                  if (on) _applyPreset(_PresetC.readOnly);
                },
              ),
            ],
          ),
          if (_d.forGroupBot) ...[
            const SizedBox(height: TpSpacing.s3),
            ProtoGroupBotWarning(hasWriteScope: _d.hasWriteScope),
          ],
          const SizedBox(height: TpSpacing.s5),
          Text('存取範圍', style: theme.textTheme.titleMedium),
          const SizedBox(height: TpSpacing.s2),
          TpSegmentedControl<_PresetC>(
            value: _preset,
            options: const {
              _PresetC.readOnly: '唯讀（建議）',
              _PresetC.edit: '可編輯',
              _PresetC.custom: '自訂',
            },
            onChanged: _applyPreset,
          ),
          const SizedBox(height: TpSpacing.s2),
          if (_preset == _PresetC.custom)
            TpGroupedSurface(
              children: [
                for (final s in ProtoScope.values)
                  CheckboxListTile.adaptive(
                    dense: true,
                    value: _d.scopes.contains(s),
                    title: Text(s.label),
                    onChanged: (on) => setState(() {
                      on == true ? _d.scopes.add(s) : _d.scopes.remove(s);
                    }),
                  ),
              ],
            )
          else
            Text(
              '包含：${protoScopeSummary(_d.scopes)}',
              style: theme.textTheme.bodyMedium,
            ),
          const SizedBox(height: TpSpacing.s2),
          const ProtoScopeFootnote(),
          const SizedBox(height: TpSpacing.s5),
          Text('行程範圍', style: theme.textTheme.titleMedium),
          const SizedBox(height: TpSpacing.s2),
          TpSegmentedControl<bool>(
            value: _d.tripIds == null,
            options: const {true: '全部行程', false: '指定行程'},
            onChanged: (all) =>
                setState(() => _d.tripIds = all ? null : <String>{}),
          ),
          const SizedBox(height: TpSpacing.s2),
          if (_d.tripIds != null)
            Wrap(
              spacing: TpSpacing.s2,
              runSpacing: TpSpacing.s2,
              children: [
                for (final trip in protoTrips)
                  FilterChip(
                    label: Text(trip.name),
                    selected: _d.tripIds!.contains(trip.id),
                    onSelected: (on) => setState(() {
                      on
                          ? _d.tripIds!.add(trip.id)
                          : _d.tripIds!.remove(trip.id);
                    }),
                  ),
              ],
            ),
          const SizedBox(height: TpSpacing.s5),
          TpGroupedSurface(
            children: [
              TpSettingsRow(
                title: '到期日',
                value: _expiryText(context, _d.expiresAt),
                onTap: () async {
                  final picked = await protoPickExpiryDate(
                    context,
                    _d.expiresAt,
                  );
                  if (picked != null) setState(() => _d.customExpiry = picked);
                },
              ),
            ],
          ),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '預設 30 天，最長 90 天。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
