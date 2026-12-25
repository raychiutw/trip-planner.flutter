/// 分帳成員：列出帳本成員；可寫時新增只用名字的成員、修改名稱與預設值、刪除成員。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_state_view.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';
import 'ledger_form.dart';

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
            TpToolbarIconButton(
              key: const ValueKey('expense-member-add'),
              icon: CupertinoIcons.add,
              tooltip: '新增分帳成員',
              onPressed: () =>
                  unawaited(showMemberFormSheet(context, ledger: ledger!)),
            ),
        ],
      ).withSidebarButton(),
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
    final canWrite = canWriteLedger(ledger);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        MediaQuery.paddingOf(context).bottom + TpSpacing.s8,
      ),
      children: [
        AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('expense-members-content'),
          child: TpFormSection(
            footer: '擁有者與旅伴會自動加入。沒有帳號的同行者，例如長輩或小孩，可以只用名字新增。',
            children: [
              for (final m in visibleMembers(ledger))
                TpFormRow(
                  key: ValueKey('expense-member-${m.id}'),
                  label: memberNameWithMe(ledger, m.id),
                  subtitle: [
                    m.userId == null ? '沒有帳號' : '行程成員',
                    if (!m.defaultIncluded) '新支出預設不包含',
                  ].join(' · '),
                  value: '${m.defaultShares} 份',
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
  LedgerCorrection? correction,
  Future<void> Function()? onSubmitted,
}) => showAppTaskSheet<void>(
  context,
  builder: (_) => _MemberForm(
    ledger: ledger,
    member: member,
    correction: correction,
    onSubmitted: onSubmitted,
  ),
);

class _MemberForm extends ConsumerStatefulWidget {
  const _MemberForm({
    required this.ledger,
    this.member,
    this.correction,
    this.onSubmitted,
  });

  final ExpenseLedger ledger;
  final LedgerMember? member;
  final LedgerCorrection? correction;
  final Future<void> Function()? onSubmitted;

  @override
  ConsumerState<_MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends ConsumerState<_MemberForm> with LedgerFormState {
  late final TextEditingController _name;
  late bool _included;
  late int _shares;
  late String? _userId;
  final _newId = newClientId();
  String? _deleteError;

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

  bool get _valid {
    final name = _name.text.trim();
    return name.isNotEmpty && name.length <= 50;
  }

  @override
  bool get changed =>
      widget.correction != null ||
      _changes.isNotEmpty && (member != null || _name.text.trim().isNotEmpty);

  Future<void> _submit() async {
    final changes = _changes;
    if (!await confirmClashes(widget.correction, changes)) return;
    await save(() => _send(changes));
  }

  Future<void> _send(Map<String, Object?> changes) async {
    final m = member;
    if (m == null || changes.isNotEmpty) {
      await submitLedgerOp(
        ref,
        widget.ledger.tripId,
        m == null
            ? LedgerOp.put(
                LedgerCollection.members,
                widget.correction?.id ?? _newId,
                _body,
              )
            : LedgerOp.patch(
                LedgerCollection.members,
                m.id,
                m.version,
                changes,
              ),
      );
    }
    await widget.onSubmitted?.call();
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
    setState(() => _deleteError = null);
    try {
      await submitLedgerOp(
        ref,
        widget.ledger.tripId,
        LedgerOp.delete(LedgerCollection.members, m.id, m.version),
      );
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _deleteError = ledgerWriteErrorMessage(error));
      }
      return;
    }
    if (mounted) await save(() async {});
  }

  @override
  Widget build(BuildContext context) {
    final inUse = member != null && memberInUse(widget.ledger, member!.id);
    final adding = member == null && widget.correction == null;
    return AppFormPage(
      title: widget.correction != null
          ? '修正分帳成員'
          : adding
          ? '新增分帳成員'
          : '編輯分帳成員',
      action: AppFormAction(
        key: const ValueKey('expense-member-submit'),
        label: adding ? '加入' : '儲存',
        busyLabel: '儲存中',
        onPressed: _valid ? () => unawaited(_submit()) : null,
      ),
      hasChanges: hasChanges,
      busy: busy,
      error: formError ?? _deleteError,
      children: [
        TpFormSection(
          footer: member == null
              ? null
              : '對應後，這位成員記的帳會算在那位旅伴身上；行程自動帶入的同一人會合併成這一位。',
          children: [
            TpFormInputRow(
              fieldKey: const ValueKey('expense-member-name-field'),
              controller: _name,
              label: '名稱',
              hint: '例如：奶奶',
              maxLength: 50,
              onChanged: (_) => setState(() {}),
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
                  onChanged: (v) => setState(() => _userId = v),
                ),
              ),
          ],
        ),
        TpFormSection(
          title: '新支出',
          footer: '用「份數」分攤時的起始值，例如一家三口設 3。',
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey('expense-member-included'),
              title: const Text('預設包含'),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              value: _included,
              onChanged: (v) => setState(() => _included = v),
            ),
            TpFormRow(
              label: '預設份數',
              trailing: ExpenseSharesStepper(
                value: _shares,
                onChanged: (n) => setState(() => _shares = n),
              ),
            ),
          ],
        ),
        if (member != null)
          TpFormSection(
            footer: inUse ? '已出現在支出或還款裡的成員不能刪除。$kMemberInUseAlternative' : null,
            children: [
              TpFormRow(
                key: const ValueKey('expense-member-delete'),
                label: '刪除這位成員',
                role: TpFormRowRole.destructive,
                enabled: !inUse,
                onTap: () => unawaited(_delete()),
              ),
            ],
          ),
      ],
    );
  }
}
