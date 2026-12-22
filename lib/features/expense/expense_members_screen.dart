/// 分帳成員：列出帳本成員；可寫時新增只用名字的成員、修改名稱與預設值、刪除成員。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_feedback.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

class ExpenseMembersScreen extends ConsumerWidget {
  const ExpenseMembersScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(expenseLedgerProvider(tripId));
    final ledger = loadedLedger(state);
    final canWrite = canWriteLedger(ledger);
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('分帳成員'),
        actions: [
          if (canWrite)
            TpToolbarTextButton(
              key: const ValueKey('expense-member-add'),
              label: '新增',
              onPressed: () =>
                  unawaited(showMemberFormSheet(context, ledger: ledger!)),
            ),
        ],
      ),
      body: state.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const AppListLoadingSkeleton(),
        error: (error, _) => TpStateView(
          kind: TpStateKind.error,
          title: '帳本載入失敗',
          actionLabel: '重試',
          onAction: () => ref.invalidate(expenseLedgerProvider(tripId)),
        ),
        data: (ledger) => _MembersBody(ledger: ledger),
      ),
    );
  }
}

class _MembersBody extends StatelessWidget {
  const _MembersBody({required this.ledger});

  final ExpenseLedger ledger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canWrite = canWriteLedger(ledger);
    return ListView(
      padding: const EdgeInsets.only(bottom: TpSpacing.s8),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-members-content'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TpSettingsGroup(
                children: [
                  TpGroupedSurface(
                    children: [
                      for (final m in visibleMembers(ledger))
                        TpSettingsRow(
                          key: ValueKey('expense-member-${m.id}'),
                          leading: Icon(
                            m.userId == null
                                ? CupertinoIcons.person
                                : CupertinoIcons.person_crop_circle_fill,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          title: m.id == ledger.myMemberId
                              ? '${m.name}（你）'
                              : m.name,
                          subtitle: [
                            m.userId == null ? '沒有帳號' : '行程成員',
                            if (!m.defaultIncluded) '新支出預設不包含',
                            if (m.defaultShares != 1) '預設 ${m.defaultShares} 份',
                          ].join(' · '),
                          onTap: canWrite
                              ? () => unawaited(
                                  showMemberFormSheet(
                                    context,
                                    ledger: ledger,
                                    member: m,
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                child: Text(
                  '行程的 owner 與旅伴會自動加入。沒有帳號的同行者（長輩、小孩）可以只用名字新增。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// [member] 有值是編輯；[correction] 是被拒絕的成員（id 與送出內容），套在 [member]
/// （沒有就是新增）上修正，成功後呼叫 [onSubmitted]。
Future<void> showMemberFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  LedgerMember? member,
  ({String id, Map<String, dynamic> body})? correction,
  Future<void> Function()? onSubmitted,
}) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: correction != null
          ? '修正分帳成員'
          : member == null
          ? '新增分帳成員'
          : '編輯分帳成員',
      submitLabel: correction != null
          ? '送出'
          : member == null
          ? '加入'
          : '完成',
      submitKey: const ValueKey('expense-member-submit'),
      controller: controller,
      builder: (_) => _MemberForm(
        ledger: ledger,
        member: member,
        correction: correction,
        onSubmitted: onSubmitted,
        formController: controller,
      ),
    );
  } finally {
    controller.dispose();
  }
}

class _MemberForm extends ConsumerStatefulWidget {
  const _MemberForm({
    required this.ledger,
    required this.formController,
    this.member,
    this.correction,
    this.onSubmitted,
  });

  final ExpenseLedger ledger;
  final LedgerMember? member;
  final ({String id, Map<String, dynamic> body})? correction;
  final Future<void> Function()? onSubmitted;
  final AppSheetFormController formController;

  @override
  ConsumerState<_MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends ConsumerState<_MemberForm> {
  late final TextEditingController _name;
  late bool _included;
  late int _shares;
  late String? _userId;

  LedgerMember? get member => widget.member;

  @override
  void initState() {
    super.initState();
    final body = widget.correction?.body ?? const <String, dynamic>{};
    _name = TextEditingController(
      text: body['name'] as String? ?? member?.name ?? '',
    );
    _included = body.containsKey('defaultIncluded')
        ? body['defaultIncluded'] == true || body['defaultIncluded'] == 1
        : member?.defaultIncluded ?? true;
    _shares =
        (body['defaultShares'] as num?)?.toInt() ?? member?.defaultShares ?? 1;
    _userId = body.containsKey('userId')
        ? body['userId'] as String?
        : member?.userId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController.attach(_submit);
      _sync();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Map<String, Object?> get _body => {
    'name': _name.text.trim(),
    'defaultIncluded': _included,
    'defaultShares': _shares,
  };

  Map<String, Object?> get _changes {
    final m = member;
    if (m == null) return _body;
    return changedFields(
      {
        'name': m.name,
        'userId': m.userId,
        'defaultIncluded': m.defaultIncluded,
        'defaultShares': m.defaultShares,
      },
      {..._body, 'userId': _userId},
    );
  }

  void _sync() {
    final name = _name.text.trim();
    widget.formController.update(
      dirty:
          widget.correction != null ||
          _changes.isNotEmpty && (member != null || name.isNotEmpty),
      canSubmit: name.isNotEmpty && name.length <= 50,
    );
  }

  void _set(VoidCallback change) {
    setState(change);
    _sync();
  }

  Future<bool> _submit() async {
    final m = member;
    final changes = _changes;
    if (m != null && changes.isEmpty) {
      await widget.onSubmitted?.call();
      return true;
    }
    final op = m == null
        ? LedgerOp.put(
            LedgerCollection.members,
            widget.correction?.id ?? newClientId(),
            _body,
          )
        : LedgerOp.patch(LedgerCollection.members, m.id, m.version, changes);
    try {
      await submitLedgerOp(ref, widget.ledger.tripId, op);
      await widget.onSubmitted?.call();
      return true;
    } on Exception catch (error) {
      if (mounted) showAppError(context, ledgerWriteErrorMessage(error));
      return false;
    }
  }

  Future<void> _delete() async {
    final m = member!;
    final confirmed = await showAppDestructiveConfirm(
      context,
      source: TpDestructiveConfirmSource.direct,
      title: '刪除「${m.name}」？',
      message: '已出現在支出或還款裡的成員不能刪除。$kMemberInUseAlternative',
      confirmLabel: '刪除',
    );
    if (!confirmed || !mounted) return;
    try {
      await submitLedgerOp(
        ref,
        widget.ledger.tripId,
        LedgerOp.delete(LedgerCollection.members, m.id, m.version),
      );
      widget.formController.update(dirty: false);
      if (mounted) await Navigator.of(context).maybePop();
    } on Exception catch (error) {
      if (mounted) showAppError(context, ledgerWriteErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inUse = member != null && memberInUse(widget.ledger, member!.id);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s8,
      ),
      children: [
        TpGroupedSurface(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                TpSpacing.s4,
                MediaQuery.textScalerOf(context).scale(TpSpacing.s3),
                TpSpacing.s4,
                TpSpacing.s3,
              ),
              child: TextField(
                key: const ValueKey('expense-member-name-field'),
                controller: _name,
                maxLength: 50,
                decoration: const InputDecoration(
                  labelText: '名稱',
                  border: InputBorder.none,
                  counterText: '',
                ),
                onChanged: (_) => _sync(),
              ),
            ),
            if (member != null)
              ExpensePopRow(
                title: '對應帳號',
                child: ExpensePopUpButton<String?>(
                  key: const ValueKey('expense-member-account-button'),
                  tooltip: '對應帳號',
                  value: _userId,
                  options: {
                    null: '不對應',
                    for (final a in linkableAccounts(widget.ledger, member))
                      a.userId: a.name,
                  },
                  onChanged: (v) => _set(() => _userId = v),
                ),
              ),
          ],
        ),
        if (member != null) ...[
          const SizedBox(height: TpSpacing.s2),
          Text(
            '對應到旅伴的帳號後，這位成員記的帳會算在那位旅伴身上；行程自動帶入的同一人會合併成這一位。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey('expense-member-included'),
              title: const Text('新支出預設包含'),
              value: _included,
              onChanged: (v) => _set(() => _included = v),
            ),
            TpSettingsRow(
              title: '預設份數',
              subtitle: '用「份數」分攤時的起始值，例如一家三口設 3',
              trailing: ExpenseSharesStepper(
                value: _shares,
                onChanged: (n) => _set(() => _shares = n),
              ),
            ),
          ],
        ),
        if (member != null) ...[
          const SizedBox(height: TpSpacing.s5),
          TpGroupedSurface(
            children: [
              TpSettingsRow(
                key: const ValueKey('expense-member-delete'),
                title: '刪除這位成員',
                destructive: true,
                onTap: inUse ? null : () => unawaited(_delete()),
              ),
            ],
          ),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '已出現在支出或還款裡的成員不能刪除。$kMemberInUseAlternative',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
