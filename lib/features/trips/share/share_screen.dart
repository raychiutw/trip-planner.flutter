/// 分享連結管理:列出/建立/編輯/重產生/撤銷/刪除公開唯讀連結。建立或重產生後的視窗
/// 顯示完整 URL、QR code + 複製(raw token 只回一次)。管理限有 write 權限者(否則提示)。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api/api_client.dart' show kTriplineWebOrigin;
import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_feedback.dart';
import '../../../app/app_form_page.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/irreversible_action.dart';
import '../../../app/right_pane.dart';
import '../../../models/display_format.dart';
import '../../../models/trip_share.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_compact_date_field.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../../../ui/tp_state_view.dart';
import 'share_controller.dart';

const _shareSectionLabels = {
  'flights': '航班',
  'lodgings': '住宿',
  'reservations': '預訂',
  'pretrip': '行前須知',
  'emergency': '緊急聯絡',
};

const _expiries = <String, (String, Duration?)>{
  '24h': ('24 小時', Duration(hours: 24)),
  '7d': ('7 天', Duration(days: 7)),
  '30d': ('30 天', Duration(days: 30)),
  'never': ('永久', null),
  'custom': ('自訂', null),
};

/// 伺服器只收一年內的到期時間，超過會變成永久。
const _maxExpiryDays = 364;

/// 分享公開行程連結的 callback；[origin] 是按鈕位置，iPad 的分享面板從那裡展開。
typedef ShareLinkInvoker = Future<void> Function(String url, Rect origin);

enum _ShareRowAction { edit, rotate, revoke, delete }

/// 呼叫系統分享面板分享公開行程連結。
Future<void> shareTripLink(String url, Rect origin) async {
  final uri = Uri.tryParse(url);
  await SharePlus.instance.share(
    uri != null && uri.hasScheme
        ? ShareParams(title: '行程分享', uri: uri, sharePositionOrigin: origin)
        : ShareParams(title: '行程分享', text: url, sharePositionOrigin: origin),
  );
}

String _nameOf(TripShare share) => share.label.isEmpty ? '無標籤連結' : share.label;

String _monthDay(DateTime date) => '${date.month}/${date.day}';

String _describe(TripShare share) {
  if (share.revokedAt case final revokedAt?) {
    final at = parseUtcTimestamp(revokedAt)?.toLocal();
    return at == null ? '已撤銷' : '${_monthDay(at)} 撤銷';
  }
  final sections = [
    for (final MapEntry(:key, :value) in _shareSectionLabels.entries)
      if (share.visibleSections.contains(key)) value,
  ];
  return [
    sections.isEmpty ? '只看時間軸' : '可看時間軸、${sections.join('、')}',
    share.expiresAt == null
        ? '不會到期'
        : '${_monthDay(DateTime.fromMillisecondsSinceEpoch(share.expiresAt!))} 到期',
    if (share.anonymous) '匿名',
  ].join(' · ');
}

/// 管理單一行程的公開分享連結。
class ShareScreen extends ConsumerStatefulWidget {
  const ShareScreen({super.key, required this.tripId, this.shareLink});

  /// 目標行程 ID。
  final String tripId;

  /// 分享新建立/重產生連結的 handler；預設呼叫系統分享面板。
  final ShareLinkInvoker? shareLink;

  @override
  ConsumerState<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends ConsumerState<ShareScreen> {
  ShareController get _ctrl =>
      ref.read(shareControllerProvider(widget.tripId).notifier);

  Future<void> _openForm([TripShare? share]) => showAppTaskSheet<void>(
    context,
    builder: (_) => _ShareFormPage(
      tripId: widget.tripId,
      share: share,
      shareLink: widget.shareLink ?? shareTripLink,
    ),
  );

  Future<void> _showRotated() async {
    final link = ref.read(shareControllerProvider(widget.tripId)).lastCreated;
    if (link == null || !mounted) return;
    await showAppTaskSheet<void>(
      context,
      builder: (_) => _ShareLinkReadyPage(
        title: '連結已重新產生',
        url: link.fullUrl(kTriplineWebOrigin),
        shareLink: widget.shareLink ?? shareTripLink,
      ),
    );
  }

  Future<void> _retryRotate(int shareId) async {
    if (await _ctrl.rotate(shareId)) await _showRotated();
  }

  Future<void> _runShareAction(_ShareRowAction action, TripShare share) async {
    switch (action) {
      case _ShareRowAction.edit:
        await _openForm(share);
      case _ShareRowAction.rotate:
        await confirmAndRunIrreversibleAction(
          context,
          source: TpDestructiveConfirmSource.menu,
          title: '重新產生「${_nameOf(share)}」？',
          message: '重新產生後，舊連結會立即失效，已拿到舊連結的人將無法再開啟。',
          actionLabel: '重新產生',
          progressLabel: '正在重新產生…',
          successMessage: '已重新產生分享連結',
          failureMessage: '重新產生失敗，舊連結仍有效',
          action: () => _ctrl.rotate(share.id),
          onSuccess: () => unawaited(_showRotated()),
        );
      case _ShareRowAction.revoke:
        await confirmAndRunIrreversibleAction(
          context,
          source: TpDestructiveConfirmSource.menu,
          title: '撤銷「${_nameOf(share)}」？',
          message: '這個分享連結將立即失效，且無法復原。',
          actionLabel: '撤銷',
          progressLabel: '正在撤銷…',
          successMessage: '已撤銷分享連結',
          failureMessage: '撤銷失敗，原連結已保留',
          action: () => _ctrl.revoke(share.id),
        );
      case _ShareRowAction.delete:
        await confirmAndRunIrreversibleAction(
          context,
          source: TpDestructiveConfirmSource.menu,
          title: '刪除「${_nameOf(share)}」？',
          message: '這個分享連結與瀏覽統計會永久刪除，且無法復原。',
          actionLabel: '刪除',
          progressLabel: '正在刪除…',
          successMessage: '已刪除分享連結',
          failureMessage: '刪除失敗，原連結已保留',
          action: () => _ctrl.delete(share.id),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shareControllerProvider(widget.tripId));
    // 載入失敗時清單內容未知，不顯示空狀態。
    final ready = !state.loading && state.canManage && !state.loadFailed;
    final inPane = AppRightPane.contentOf(context) != null;

    return Scaffold(
      appBar: TpAppBar(
        role: AppRightPane.detailRole(context),
        title: const Text('分享連結'),
        onBack: inPane
            ? null
            : () => context.canPop()
                  ? context.pop()
                  : context.go('/trips/${Uri.encodeComponent(widget.tripId)}'),
        actions: [
          if (state.loading || state.canManage)
            TpToolbarIconButton(
              key: const ValueKey('share-new'),
              icon: CupertinoIcons.add,
              tooltip: '建立分享連結',
              onPressed: state.loading ? null : () => unawaited(_openForm()),
            ),
        ],
      ).withSidebarButton(),
      body: SafeArea(
        child: AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('share-content'),
          child: state.loading
              ? const AppListLoadingSkeleton(key: ValueKey('share-loading'))
              : !state.canManage
              ? const TpStateView(
                  kind: TpStateKind.permission,
                  title: '只有可編輯此行程的人能管理分享連結。',
                )
              : ready && state.shares.isEmpty
              ? TpStateView(
                  key: const ValueKey('share-empty'),
                  kind: TpStateKind.empty,
                  title: '還沒有分享連結',
                  message: '建立連結後，沒有帳號的人也能看行程。',
                  actionLabel: '建立連結',
                  onAction: () => unawaited(_openForm()),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s8,
                  ),
                  children: [
                    if (state.loadFailed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: TpSpacing.s5),
                        child: TpInlineBanner(
                          key: const ValueKey('share-error'),
                          message: '載入失敗，請稍後再試',
                          action: TextButton(
                            onPressed: _ctrl.retry,
                            child: const Text('重試'),
                          ),
                        ),
                      ),
                    for (final (title, shares) in [
                      ('使用中', state.shares.where((s) => s.isActive)),
                      (
                        '已過期',
                        state.shares.where((s) => !s.isRevoked && s.isExpired),
                      ),
                      ('已撤銷', state.shares.where((s) => s.isRevoked)),
                    ])
                      if (shares.isNotEmpty)
                        TpFormSection(
                          title: title,
                          children: [
                            for (final share in shares) _shareRow(share, state),
                          ],
                        ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _shareRow(TripShare s, ShareState state) {
    final busy =
        state.rotatingId == s.id ||
        state.revokingId == s.id ||
        state.deletingId == s.id;
    final row = TpFormRow(
      label: _nameOf(s),
      subtitle: [
        _describe(s),
        if (s.viewCount > 0) '已被檢視 ${s.viewCount} 次',
      ].join('\n'),
      emphasized: true,
      trailing: TpMoreMenuButton<_ShareRowAction>(
        key: ValueKey('share-actions-${s.id}'),
        tooltip: '分享連結動作',
        plain: true,
        enabled: !busy,
        items: [
          if (s.isActive) ...[
            TpActionItem(
              key: ValueKey('share-edit-btn-${s.id}'),
              value: _ShareRowAction.edit,
              label: '編輯',
              icon: CupertinoIcons.pencil,
            ),
            TpActionItem(
              key: ValueKey('share-rotate-${s.id}'),
              value: _ShareRowAction.rotate,
              label: '重新產生',
              icon: CupertinoIcons.refresh,
            ),
            TpActionItem(
              key: ValueKey('share-revoke-${s.id}'),
              value: _ShareRowAction.revoke,
              label: '撤銷',
              icon: Icons.link_off_outlined,
              dividerBefore: true,
              role: TpActionRole.destructive,
            ),
          ],
          TpActionItem(
            key: ValueKey('share-delete-${s.id}'),
            value: _ShareRowAction.delete,
            label: '刪除',
            icon: CupertinoIcons.delete,
            dividerBefore: !s.isActive,
            role: TpActionRole.destructive,
          ),
        ],
        onSelected: (action) => unawaited(_runShareAction(action, s)),
      ),
    );
    return Column(
      key: ValueKey('share-${s.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (state.rotateFailedId == s.id)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              0,
              TpSpacing.s4,
              TpSpacing.s2,
            ),
            child: _RowError(
              key: ValueKey('share-row-error-${s.id}'),
              message: '重新產生失敗，請重試',
              retryKey: ValueKey('share-row-retry-${s.id}'),
              onRetry: () => unawaited(_retryRotate(s.id)),
            ),
          ),
      ],
    );
  }
}

/// 列內就地錯誤:訊息 + 重做該動作的重試鈕。
class _RowError extends StatelessWidget {
  const _RowError({
    super.key,
    required this.message,
    required this.retryKey,
    required this.onRetry,
  });

  final String message;
  final Key retryKey;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
          TextButton(
            key: retryKey,
            onPressed: onRetry,
            child: const Text('重試'),
          ),
        ],
      ),
    );
  }
}

typedef _ShareDraft = ({
  String label,
  List<String> sections,
  String expiry,
  DateTime? date,
  bool anonymous,
});

/// 建立與編輯分享連結；建立成功後同一個視窗換成只顯示一次的完整連結。
class _ShareFormPage extends ConsumerStatefulWidget {
  const _ShareFormPage({
    required this.tripId,
    required this.share,
    required this.shareLink,
  });

  final String tripId;
  final TripShare? share;
  final ShareLinkInvoker shareLink;

  @override
  ConsumerState<_ShareFormPage> createState() => _ShareFormPageState();
}

class _ShareFormPageState extends ConsumerState<_ShareFormPage> {
  late final _label = TextEditingController(text: widget.share?.label ?? '');
  // 新連結預設不公開任何區塊：航班、住宿（含地址電話）、行前須知都屬個資，由使用者勾選。
  late final Set<String> _sections = {...?widget.share?.visibleSections};
  late String _expiry = widget.share?.expiresAt == null ? 'never' : 'custom';
  late DateTime? _date = switch (widget.share?.expiresAt) {
    final ms? => DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(ms)),
    null => null,
  };
  late bool _anonymous = widget.share?.anonymous ?? false;
  late final _ShareDraft _initial = _draft;
  bool _busy = false;
  bool _saved = false;
  String? _error;
  ShareLink? _created;

  @override
  void initState() {
    super.initState();
    _initial;
    _label.addListener(_labelChanged);
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _labelChanged() => setState(() => _error = null);

  _ShareDraft get _draft => (
    label: _label.text,
    sections: [
      for (final key in _shareSectionLabels.keys)
        if (_sections.contains(key)) key,
    ],
    expiry: _expiry,
    date: _expiry == 'custom' ? _date : null,
    anonymous: _anonymous,
  );

  bool get _dirty {
    final now = _draft;
    return now.label != _initial.label ||
        !listEquals(now.sections, _initial.sections) ||
        now.expiry != _initial.expiry ||
        now.date != _initial.date ||
        now.anonymous != _initial.anonymous;
  }

  /// 選「自訂」卻沒選日期 → 不可送出(否則會送出永不過期的公開連結)。
  bool get _dateMissing => _expiry == 'custom' && _date == null;

  int? get _expiresAt {
    if (_expiry == 'custom') {
      final date = _date!;
      if (widget.share != null && date == _initial.date) {
        return widget.share!.expiresAt;
      }
      return DateTime(
        date.year,
        date.month,
        date.day,
        23,
        59,
        59,
      ).millisecondsSinceEpoch;
    }
    final duration = _expiries[_expiry]!.$2;
    return duration == null
        ? null
        : DateTime.now().add(duration).millisecondsSinceEpoch;
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _error = null;
  });

  Future<void> _submit() async {
    if (_busy || _dateMissing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final share = widget.share;
    final ctrl = ref.read(shareControllerProvider(widget.tripId).notifier);
    final draft = _draft;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = share == null
        ? await ctrl.create(
            draft.label,
            visibleSections: draft.sections,
            expiresAt: _expiresAt,
            anonymous: draft.anonymous,
          )
        : await ctrl.update(
            share.id,
            label: draft.label,
            visibleSections: draft.sections,
            expiresAt: _expiresAt,
            clearExpiresAt: draft.expiry == 'never' && share.expiresAt != null,
            anonymous: draft.anonymous,
          );
    if (!mounted) return;
    final state = ref.read(shareControllerProvider(widget.tripId));
    setState(() {
      _busy = false;
      _saved = ok;
      if (ok && share == null) _created = state.lastCreated;
      if (!ok) {
        _error = share == null
            ? state.error ?? '建立失敗，請稍後再試'
            : '儲存失敗，輸入內容已保留，請重試。';
      }
    });
    if (!ok || share == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) unawaited(closeAppRouteOrSheet(context));
  }

  @override
  Widget build(BuildContext context) {
    // 視窗開著時保留清單狀態，送出後的結果才讀得到。
    ref.watch(shareControllerProvider(widget.tripId));
    if (_created case final link?) {
      return _ShareLinkReadyPage(
        title: '連結已建立',
        url: link.fullUrl(kTriplineWebOrigin),
        shareLink: widget.shareLink,
      );
    }
    final editing = widget.share != null;
    final prefix = editing ? 'share-edit' : 'share';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return AppFormPage(
      title: editing ? '編輯分享連結' : '建立分享連結',
      hasChanges: _dirty && !_saved,
      busy: _busy,
      error: _error,
      onRetry: () => unawaited(_submit()),
      action: AppFormAction(
        key: ValueKey(editing ? 'share-edit-submit' : 'share-create'),
        label: editing ? '儲存' : '建立',
        busyLabel: editing ? '正在儲存分享連結' : '正在建立分享連結',
        onPressed: _dateMissing || (editing && !_dirty)
            ? null
            : () => unawaited(_submit()),
      ),
      children: [
        AbsorbPointer(
          key: ValueKey('$prefix-form'),
          absorbing: _busy,
          child: ExcludeFocus(
            excluding: _busy,
            child: Column(
              children: [
                TpFormSection(
                  children: [
                    TpFormTextField(
                      fieldKey: ValueKey('$prefix-label'),
                      controller: _label,
                      label: '名稱',
                      hint: '名稱，例如 給爸媽（選填）',
                      maxLength: 80,
                    ),
                  ],
                ),
                TpFormSection(
                  title: '公開區塊',
                  children: [
                    const TpFormRow(label: '時間軸', value: '一定會公開'),
                    for (final MapEntry(:key, :value)
                        in _shareSectionLabels.entries)
                      TpFormCheckRow(
                        key: ValueKey('$prefix-section-$key'),
                        label: value,
                        checked: _sections.contains(key),
                        onChanged: (on) => _change(
                          () => on ? _sections.add(key) : _sections.remove(key),
                        ),
                      ),
                  ],
                ),
                TpFormSection(
                  title: '有效期限',
                  footer: _dateMissing ? '請選擇到期日' : null,
                  noteKey: const ValueKey('share-expiry-required'),
                  children: [
                    for (final MapEntry(:key, :value) in _expiries.entries)
                      TpFormChoiceRow(
                        key: ValueKey('$prefix-expiry-$key'),
                        label: value.$1,
                        selected: _expiry == key,
                        onSelected: () => _change(() => _expiry = key),
                      ),
                    if (_expiry == 'custom')
                      TpCompactDateField(
                        buttonKey: ValueKey('$prefix-custom-expiry-date'),
                        label: '到期日',
                        value: _date,
                        initialMonth: _date ?? today,
                        firstDate: today,
                        lastDate: today.add(
                          const Duration(days: _maxExpiryDays),
                        ),
                        onChanged: (date) => _change(() => _date = date),
                      ),
                  ],
                ),
                TpFormSection(
                  footer: '不顯示你的名字，對方只會看到「有人分享了一份行程給你」',
                  children: [
                    SwitchListTile.adaptive(
                      key: ValueKey('$prefix-anonymous'),
                      title: const Text('匿名分享'),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      value: _anonymous,
                      onChanged: (on) => _change(() => _anonymous = on),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 完整連結只顯示這一次。
class _ShareLinkReadyPage extends StatefulWidget {
  const _ShareLinkReadyPage({
    required this.title,
    required this.url,
    required this.shareLink,
  });

  final String title;
  final String url;
  final ShareLinkInvoker shareLink;

  @override
  State<_ShareLinkReadyPage> createState() => _ShareLinkReadyPageState();
}

class _ShareLinkReadyPageState extends State<_ShareLinkReadyPage> {
  bool _copied = false;
  bool _showQr = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (!mounted) return;
    setState(() => _copied = true);
    showAppNotice(context, '已複製連結');
  }

  Future<void> _share(BuildContext button) async {
    final box = button.findRenderObject()! as RenderBox;
    try {
      await widget.shareLink(
        widget.url,
        box.localToGlobal(Offset.zero) & box.size,
      );
    } on Exception {
      if (!mounted) return;
      showAppError(context, '分享失敗，請改用複製連結');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppFormPage.autoSave(
      title: widget.title,
      doneKey: const ValueKey('share-done'),
      onDone: () => unawaited(closeAppRouteOrSheet(context)),
      children: [
        Semantics(
          key: const ValueKey('share-created-card'),
          liveRegion: true,
          container: true,
          label: '${widget.title}，連結只顯示這一次，請先複製。',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: TpSpacing.s6),
            child: Column(
              spacing: TpSpacing.s2,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(TpRadius.xl),
                  ),
                  child: Icon(
                    CupertinoIcons.link,
                    size: 28,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '連結只顯示這一次，請先複製。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        TpFormSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s4,
                vertical: TpSpacing.s2,
              ),
              child: Row(
                spacing: TpSpacing.s3,
                children: [
                  Expanded(
                    child: SelectableText(
                      widget.url,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  TpButton(
                    key: const ValueKey('share-copy'),
                    label: _copied ? '已複製' : '複製',
                    onPressed: () => unawaited(_copy()),
                    size: TpButtonSize.inline,
                    role: TpButtonRole.secondary,
                  ),
                ],
              ),
            ),
          ],
        ),
        Builder(
          builder: (button) => TpButton(
            key: const ValueKey('share-native'),
            label: '分享',
            onPressed: () => unawaited(_share(button)),
            icon: CupertinoIcons.share,
            size: TpButtonSize.wide,
          ),
        ),
        const SizedBox(height: TpSpacing.s3),
        TpButton(
          key: const ValueKey('share-qr-toggle'),
          label: _showQr ? '隱藏 QR code' : '顯示 QR code',
          onPressed: () => setState(() => _showQr = !_showQr),
          size: TpButtonSize.wide,
          role: TpButtonRole.secondary,
        ),
        if (_showQr) ...[
          const SizedBox(height: TpSpacing.s5),
          Center(child: _ShareQrCode(url: widget.url)),
        ],
      ],
    );
  }
}

class _ShareQrCode extends StatelessWidget {
  const _ShareQrCode({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final qrImage = QrImage(
      QrCode.fromData(data: url, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
    return Semantics(
      label: '分享連結 QR code',
      child: DecoratedBox(
        key: const ValueKey('share-qr-code'),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s2),
          child: CustomPaint(
            size: const Size.square(220),
            painter: _ShareQrPainter(
              image: qrImage,
              url: url,
              foreground: const Color(0xFF1D1813),
              background: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareQrPainter extends CustomPainter {
  const _ShareQrPainter({
    required this.image,
    required this.url,
    required this.foreground,
    required this.background,
  });

  static const _quietZoneModules = 1;

  final QrImage image;
  final String url;
  final Color foreground;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final fullModuleCount = image.moduleCount + (_quietZoneModules * 2);
    final moduleSize = side / fullModuleCount;
    final qrSide = moduleSize * fullModuleCount;
    final left = (size.width - qrSide) / 2;
    final top = (size.height - qrSide) / 2;

    canvas.drawRect(
      Rect.fromLTWH(left, top, qrSide, qrSide),
      Paint()..color = background,
    );

    final darkPaint = Paint()..color = foreground;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            left + (col + _quietZoneModules) * moduleSize,
            top + (row + _quietZoneModules) * moduleSize,
            moduleSize,
            moduleSize,
          ),
          darkPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShareQrPainter oldDelegate) {
    return oldDelegate.url != url ||
        oldDelegate.foreground != foreground ||
        oldDelegate.background != background;
  }
}
