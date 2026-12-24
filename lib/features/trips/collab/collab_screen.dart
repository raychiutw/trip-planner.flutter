/// 共編:成員(改角色/移除)+ 待接受邀請(撤銷)+ 邀請(email + 角色)+ 分享連結入口。
/// 管理限 owner/admin(其他角色只看到自己能做什麼)。owner/admin 列不可改不可移除。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/irreversible_action.dart';
import '../../../app/right_pane.dart';
import '../../../app/trip_pane_link.dart';
import '../../../models/trip_member.dart';
import '../../../models/user.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_activity_indicator.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_picker_field.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../../../ui/tp_tap_target.dart';
import '../../../app/my_trips.dart';
import '../trip_card.dart';
import 'collab_controller.dart';

const _roleLabels = {
  'owner': '擁有者',
  'admin': '管理員',
  'member': '共編成員',
  'viewer': '檢視成員',
};

String _roleLabel(String r) => _roleLabels[r] ?? r;

const _abilities = {
  'owner': '你是擁有者，可以邀請、變更角色與移除成員。',
  'member': '你是共編成員，可以檢視與編輯此行程。只有行程擁有者能管理邀請與成員。',
  'viewer': '你是檢視成員，只能檢視此行程。只有行程擁有者能管理邀請與成員。',
};

enum _MemberAction { member, viewer, remove }

class CollabScreen extends ConsumerStatefulWidget {
  const CollabScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<CollabScreen> createState() => _CollabScreenState();
}

class _CollabScreenState extends ConsumerState<CollabScreen> {
  final _email = TextEditingController();
  String _role = 'member';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  CollabController get _ctrl =>
      ref.read(collabControllerProvider(widget.tripId).notifier);

  Future<void> _invite(CollabState state) async {
    if (state.adding) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final succeeded = await _ctrl.invite(_email.text, _role);
    if (succeeded) _email.clear();
  }

  Future<void> _runMemberAction(_MemberAction action, TripMember member) async {
    switch (action) {
      case _MemberAction.member:
        await _ctrl.changeRole(member.id, 'member');
      case _MemberAction.viewer:
        await _ctrl.changeRole(member.id, 'viewer');
      case _MemberAction.remove:
        await confirmAndRunIrreversibleAction(
          context,
          source: TpDestructiveConfirmSource.menu,
          title: '移除「${member.email}」？',
          message: '這位成員將失去此行程的存取權，且無法復原。',
          actionLabel: '移除',
          progressLabel: '正在移除…',
          successMessage: '已移除共編成員',
          failureMessage: '移除失敗，原權限已保留',
          action: () => _ctrl.removeMember(member.id),
        );
    }
  }

  Future<void> _revokeInvite(TripInvite invite) {
    return confirmAndRunIrreversibleAction(
      context,
      // 邀請列上的撤銷是直接按鈕、不經選單，alert 仍合規。
      source: TpDestructiveConfirmSource.direct,
      title: '撤銷「${invite.invitedEmail}」的邀請？',
      message: '這封邀請將立即失效，且無法復原。',
      actionLabel: '撤銷',
      progressLabel: '正在撤銷…',
      successMessage: '已撤銷邀請',
      failureMessage: '撤銷失敗，原邀請已保留',
      action: () => _ctrl.revokeInvite(invite.invitedEmail),
    );
  }

  void _openShare() {
    if (AppRightPane.isAvailable(context)) {
      context.go(tripPaneLocation(widget.tripId, TripPaneTask.share));
    } else {
      unawaited(context.push<void>('/share-trip/${widget.tripId}'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(collabControllerProvider(widget.tripId));
    final user = ref.watch(authStateProvider).value;
    final trip = ref
        .watch(myTripsProvider)
        .value
        ?.where((trip) => trip.tripId == widget.tripId)
        .firstOrNull;
    final ability = state.canManage
        ? _abilities['owner']!
        : (trip?.role == 'owner' ? null : _abilities[trip?.role]) ??
              '只有行程擁有者能管理邀請與成員。';
    final theme = Theme.of(context);

    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('共編'),
        onBack: () => context.canPop()
            ? context.pop()
            : context.go('/trips/${Uri.encodeComponent(widget.tripId)}'),
      ).withSidebarButton(),
      body: SafeArea(
        child: AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('collab-content'),
          child: state.loading
              ? const AppListLoadingSkeleton(key: ValueKey('collab-loading'))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s8,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TpSpacing.s4,
                        0,
                        TpSpacing.s4,
                        TpSpacing.s5,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: TpSpacing.s1,
                        children: [
                          if (trip != null)
                            Text(
                              trip.displayTitle,
                              style: theme.textTheme.titleMedium,
                            ),
                          if (state.error == null)
                            Text(
                              ability,
                              key: const ValueKey('collab-ability'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (state.error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: TpSpacing.s5),
                        child: TpInlineBanner(
                          key: const ValueKey('collab-page-error'),
                          message: error,
                          action: TextButton(
                            onPressed: _ctrl.retry,
                            child: const Text('重試'),
                          ),
                        ),
                      )
                    else if (state.canManage) ...[
                      _memberSection(state, user),
                      if (state.invites.isNotEmpty)
                        TpFormSection(
                          title: '待接受邀請',
                          children: [
                            for (final invite in state.invites)
                              _inviteRow(invite, state),
                          ],
                        ),
                      _inviteForm(state),
                    ],
                    if (trip?.canEdit ?? state.canManage)
                      TpFormSection(
                        children: [
                          TpFormRow(
                            key: const ValueKey('collab-share'),
                            label: '分享連結',
                            onTap: _openShare,
                          ),
                        ],
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _memberSection(CollabState state, UserInfo? user) => TpFormSection(
    title: '成員',
    footer: '共編成員可以檢視與編輯，檢視成員只能檢視。',
    error: state.actionError == kRoleChangeFailed ? kRoleChangeFailed : null,
    children: [
      if (state.members.isEmpty) const TpFormRow(label: '尚未授權任何成員，可在下方邀請。'),
      for (final member in state.members) _memberRow(member, state, user),
    ],
  );

  Widget _memberRow(TripMember member, CollabState state, UserInfo? user) {
    final named = member.displayName?.trim().isNotEmpty == true;
    final name = named ? member.displayName!.trim() : member.email;
    final isMe =
        user != null &&
        (member.userId == user.id ||
            member.email.toLowerCase() == user.email.toLowerCase());
    final label = isMe ? '$name（你）' : name;
    final key = ValueKey('member-${member.id}');
    if (!member.isManageable) {
      return TpFormRow(
        key: key,
        label: label,
        subtitle: named ? member.email : null,
        value: _roleLabel(member.role),
        emphasized: true,
      );
    }
    final menu = TpMoreMenuButton<_MemberAction>(
      key: ValueKey('member-actions-${member.id}'),
      tooltip: '$name的角色',
      enabled: state.changingId != member.id && state.removingId != member.id,
      triggerBuilder: (context, onPressed) => _RoleTrigger(
        label: '$name的角色',
        value: _roleLabel(member.role),
        onPressed: onPressed,
      ),
      items: [
        TpActionItem(
          key: ValueKey('member-role-member-${member.id}'),
          value: _MemberAction.member,
          label: '共編成員',
          selected: member.role == 'member',
        ),
        TpActionItem(
          key: ValueKey('member-role-viewer-${member.id}'),
          value: _MemberAction.viewer,
          label: '檢視成員',
          selected: member.role == 'viewer',
        ),
        TpActionItem(
          key: ValueKey('member-remove-${member.id}'),
          value: _MemberAction.remove,
          label: '移除成員',
          icon: CupertinoIcons.person_badge_minus,
          dividerBefore: true,
          role: TpActionRole.destructive,
        ),
      ],
      onSelected: (action) => _runMemberAction(action, member),
    );
    final large = isLargeTextScale(context);
    final row = TpFormRow(
      label: label,
      subtitle: named ? member.email : null,
      emphasized: true,
      trailing: large ? null : menu,
    );
    return KeyedSubtree(
      key: key,
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    0,
                    TpSpacing.s4,
                    TpSpacing.s2,
                  ),
                  child: menu,
                ),
              ],
            )
          : row,
    );
  }

  Widget _inviteRow(TripInvite invite, CollabState state) => TpFormRow(
    key: ValueKey('invite-${invite.id}'),
    label: invite.invitedEmail,
    subtitle: invite.isExpired
        ? '已過期'
        : switch (invite.daysRemaining) {
            null => '待接受',
            <= 0 => '今日到期',
            final days => '剩 $days 天',
          },
    emphasized: true,
    trailing: Semantics(
      label: '撤銷 ${invite.invitedEmail} 的邀請',
      excludeSemantics: true,
      button: true,
      enabled: state.revokingEmail != invite.invitedEmail,
      onTap: state.revokingEmail == invite.invitedEmail
          ? null
          : () => _revokeInvite(invite),
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: state.revokingEmail == invite.invitedEmail
            ? null
            : () => _revokeInvite(invite),
        child: const Text('撤銷'),
      ),
    ),
  );

  Widget _inviteForm(CollabState state) => AbsorbPointer(
    key: const ValueKey('collab-invite-form'),
    absorbing: state.adding,
    child: ExcludeFocus(
      excluding: state.adding,
      // Email 有沒有內容決定說明與「送出邀請」，只重建這一組。
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _email,
        builder: (_, value, _) {
          final blank = value.text.trim().isEmpty;
          final failed =
              state.actionError != null &&
              state.actionError != kRoleChangeFailed;
          return TpFormSection(
            title: '邀請',
            error: failed ? state.actionError : null,
            footer: blank ? '請先輸入電子郵件，才能送出邀請。' : '對方下次登入時，會在自己的行程清單看到這個行程。',
            noteKey: failed
                ? const ValueKey('collab-action-error')
                : blank
                ? const ValueKey('collab-email-hint')
                : null,
            children: [
              TpFormTextField(
                fieldKey: const ValueKey('collab-email'),
                controller: _email,
                label: '電子郵件',
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _invite(state),
              ),
              TpPickerField<String>(
                key: const ValueKey('collab-role'),
                label: '角色',
                grouped: true,
                value: _role,
                options: const {'member': '共編成員', 'viewer': '檢視成員'},
                onChanged: (role) => setState(() => _role = role),
              ),
              if (state.adding)
                Semantics(
                  key: const ValueKey('collab-add'),
                  container: true,
                  liveRegion: true,
                  label: '正在新增共編成員',
                  excludeSemantics: true,
                  child: TpFormRowLayout(
                    label: '送出邀請',
                    enabled: false,
                    trailing: TpActivityIndicator(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                TpFormRow(
                  key: const ValueKey('collab-add'),
                  label: '送出邀請',
                  role: TpFormRowRole.action,
                  enabled: !blank,
                  onTap: () => unawaited(_invite(state)),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _RoleTrigger extends StatelessWidget {
  const _RoleTrigger({
    required this.label,
    required this.value,
    required this.onPressed,
  });

  final String label;
  final String value;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TpTapTarget(
      onTap: onPressed,
      button: true,
      label: label,
      value: value,
      minWidth: TpSpacing.tapMin,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: TpSpacing.s1,
        children: [
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          Icon(
            CupertinoIcons.chevron_up_chevron_down,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
