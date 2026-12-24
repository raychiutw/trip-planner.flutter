/// 衝突解決表單：先逐筆選擇保留版本，再一次套用。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/cache/cache_store.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_button.dart';
import '../../ui/tp_settings_group.dart';
import '../expense/expense_conflict_view.dart';
import '../expense/expense_form_sheet.dart';
import '../expense/expense_members_screen.dart' show showMemberFormSheet;
import '../expense/expense_providers.dart';
import '../expense/repayment_form_sheet.dart';
import '../trip_detail/entry_mutations.dart';
import 'offline_sync.dart';

enum _ConflictChoice { ours, theirs }

Future<void> showConflictResolveSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: '同步衝突',
      submitLabel: '完成',
      submitKey: const ValueKey('conflict-apply'),
      controller: controller,
      builder: (_) => _ConflictResolveForm(controller: controller),
    );
  } finally {
    controller.dispose();
  }
}

String _fieldLabel(String field) {
  switch (field) {
    case 'title':
      return '標題';
    case 'description':
      return '說明';
    case 'startTime':
      return '開始時間';
    case 'endTime':
      return '結束時間';
    default:
      return field;
  }
}

String _conflictTitle(ConflictRecord conflict) {
  final argTitle = conflict.args['title'];
  if (argTitle is String && argTitle.isNotEmpty) return argTitle;
  final oursTitle = conflict.ours['title'];
  if (oursTitle is String && oursTitle.isNotEmpty) return oursTitle;
  return '${conflict.type} · ${conflict.path}';
}

String _displayValue(Object? value) {
  if (value == null) return '(空)';
  final text = value.toString();
  return text.isEmpty ? '(空)' : text;
}

class _ConflictResolveForm extends ConsumerStatefulWidget {
  const _ConflictResolveForm({required this.controller});

  final AppSheetFormController controller;

  @override
  ConsumerState<_ConflictResolveForm> createState() =>
      _ConflictResolveFormState();
}

class _ConflictResolveFormState extends ConsumerState<_ConflictResolveForm> {
  final Map<String, _ConflictChoice> _choices = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.attach(_apply);
      _syncFormState();
    });
  }

  void _syncFormState() {
    widget.controller.update(dirty: _choices.isNotEmpty, canSubmit: true);
  }

  void _select(String id, _ConflictChoice choice) {
    setState(() => _choices[id] = choice);
    _syncFormState();
  }

  Future<bool> _apply() async {
    if (_choices.isEmpty) return true;
    final conflicts = ref.read(syncConflictRecordsProvider).value ?? const [];
    try {
      for (final conflict in conflicts) {
        switch (_choices[conflict.id]) {
          case _ConflictChoice.ours:
            await ref.read(apiClientProvider).resolveConflictKeepOurs(conflict);
          case _ConflictChoice.theirs:
            await ref
                .read(apiClientProvider)
                .resolveConflictKeepTheirs(conflict);
          case null:
            continue;
        }
      }
      invalidateTripFamilies(ref);
      ref.invalidate(expenseLedgerProvider);
      return true;
    } on Exception {
      if (mounted) showAppNotice(context, '仍離線，稍後重試');
      return false;
    }
  }

  Future<void> _fix(ConflictRecord conflict, LedgerConflictView view) async {
    final ledger = ref.read(expenseLedgerProvider(view.tripId)).value;
    if (ledger == null) return;
    final body = <String, dynamic>{
      for (final e in (conflict.body as Map? ?? const {}).entries)
        if (e.key != 'expectedVersion') e.key as String: e.value,
    };
    final correction = (id: view.entityId, body: body);
    Future<void> resolved() async {
      await ref.read(apiClientProvider).resolveConflictKeepTheirs(conflict);
      setState(() => _choices.remove(conflict.id));
      _syncFormState();
    }

    switch (view.entity) {
      case LedgerConflictEntity.expense:
        await showExpenseFormSheet(
          context,
          ledger: ledger,
          expense: ledger.expenses
              .where((e) => e.id == view.entityId)
              .firstOrNull,
          correction: correction,
          onSubmitted: resolved,
        );
      case LedgerConflictEntity.repayment:
        await showRepaymentFormSheet(
          context,
          ledger: ledger,
          correction: correction,
          onSubmitted: resolved,
        );
      case LedgerConflictEntity.member:
        final member = ledger.members
            .where((m) => m.id == view.entityId)
            .firstOrNull;
        if (member == null && conflict.method != 'PUT') return;
        await showMemberFormSheet(
          context,
          ledger: ledger,
          member: member,
          correction: correction,
          onSubmitted: resolved,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final conflicts = ref.watch(syncConflictRecordsProvider).value ?? const [];
    final currencies = ref.watch(expenseCurrenciesProvider);
    LedgerConflictView? viewOf(ConflictRecord c) {
      final tripId = ledgerConflictTripId(c);
      if (tripId == null) return null;
      final ledger = ref.watch(expenseLedgerProvider(tripId)).value;
      return describeLedgerConflict(c, ledger, currencies);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      children: [
        Text(
          '這些變更與雲端版本不一致，請逐筆選擇要保留的版本。',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: TpSpacing.s4),
        if (conflicts.isEmpty)
          Text(
            '沒有待解決衝突',
            key: const ValueKey('conflict-empty'),
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else
          for (var index = 0; index < conflicts.length; index++) ...[
            if (index > 0) const SizedBox(height: TpSpacing.s3),
            _ConflictCard(
              conflict: conflicts[index],
              view: viewOf(conflicts[index]),
              choice: _choices[conflicts[index].id],
              onSelected: (choice) => _select(conflicts[index].id, choice),
              onFix: (view) => unawaited(_fix(conflicts[index], view)),
            ),
          ],
      ],
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({
    required this.conflict,
    required this.view,
    required this.choice,
    required this.onSelected,
    required this.onFix,
  });

  final ConflictRecord conflict;
  final LedgerConflictView? view;
  final _ConflictChoice? choice;
  final ValueChanged<_ConflictChoice> onSelected;
  final ValueChanged<LedgerConflictView> onFix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final conflict = this.conflict;
    final view = this.view;
    final rejected = conflict.kind == ConflictKind.rejected;
    final chosenLabel = rejected
        ? '已選：捨棄'
        : choice == _ConflictChoice.ours
        ? (conflict.kind == ConflictKind.deleteStale ? '已選：仍要刪除' : '已選：你的')
        : '已選：對方的';
    final sub = theme.textTheme.labelMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final groups = view != null
        ? view.groups
        : [
            for (final field in conflict.conflictFields)
              LedgerConflictGroup(
                _fieldLabel(field),
                [_displayValue(conflict.ours[field])],
                [_displayValue(conflict.theirs[field])],
              ),
          ];
    Widget choiceButton(_ConflictChoice value, String label) => MergeSemantics(
      child: Semantics(
        selected: choice == value,
        child: TpButton(
          key: ValueKey(
            value == _ConflictChoice.ours
                ? 'conflict-keep-ours-${conflict.id}'
                : 'conflict-keep-theirs-${conflict.id}',
          ),
          role: choice == value ? TpButtonRole.primary : TpButtonRole.secondary,
          onPressed: () => onSelected(value),
          label: label,
        ),
      ),
    );
    return TpGroupedSurface(
      key: ValueKey('conflict-card-${conflict.id}'),
      children: [
        Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (view != null) ...[
                Text(
                  view.kindLabel,
                  style: view.danger
                      ? sub?.copyWith(color: colorScheme.error)
                      : sub,
                ),
                const SizedBox(height: TpSpacing.s1),
              ],
              Text(
                view?.title ?? _conflictTitle(conflict),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: TpSpacing.s3),
              if (view?.summary != null) ...[
                _SideValue(label: '你離線時記的', value: view!.summary!),
                const SizedBox(height: TpSpacing.s2),
              ],
              if (view?.message != null) ...[
                Text(view!.message!, style: theme.textTheme.bodyMedium),
                const SizedBox(height: TpSpacing.s3),
              ],
              for (final group in groups) ...[
                if (group.label.isNotEmpty) ...[
                  Text(group.label, style: sub),
                  const SizedBox(height: TpSpacing.s1),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _SideValue(
                        label: '你的',
                        value: group.mine.join('\n'),
                      ),
                    ),
                    const SizedBox(width: TpSpacing.s2),
                    Expanded(
                      child: _SideValue(
                        label: '對方',
                        value: group.theirs.join('\n'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TpSpacing.s3),
              ],
              if (view?.autoMerged != null) ...[
                Text(
                  view!.autoMerged!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TpSpacing.s3),
              ],
              // 已選項只靠按鈕填色看不出來（色覺、對比不足），另以勾選記號加文字標示。
              if (choice != null) ...[
                // 整列一個語意節點（label 即文字），勾選圖示是裝飾、不另念。
                Semantics(
                  key: ValueKey('conflict-chosen-${conflict.id}'),
                  container: true,
                  label: chosenLabel,
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.checkmark_circle_fill,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: TpSpacing.s1),
                        Text(
                          chosenLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: TpSpacing.s2),
              ],
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: TpSpacing.s2,
                  runSpacing: TpSpacing.s2,
                  children: rejected
                      ? [
                          choiceButton(_ConflictChoice.theirs, '捨棄'),
                          if (view != null && view.fixable)
                            TpButton(
                              key: ValueKey('conflict-fix-${conflict.id}'),
                              role: TpButtonRole.secondary,
                              onPressed: () => onFix(view),
                              label: '修正…',
                            ),
                        ]
                      : conflict.kind == ConflictKind.deleteStale
                      ? [
                          choiceButton(_ConflictChoice.theirs, '保留對方的'),
                          choiceButton(_ConflictChoice.ours, '仍要刪除'),
                        ]
                      : [
                          choiceButton(_ConflictChoice.theirs, '用對方的'),
                          choiceButton(_ConflictChoice.ours, '保留你的'),
                        ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SideValue extends StatelessWidget {
  const _SideValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: TpSpacing.s1),
        Text(value, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}
