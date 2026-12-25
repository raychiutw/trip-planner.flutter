/// 同步衝突視窗：先逐筆選擇保留版本，按「完成」一次套用；沒選的留到下次。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/cache/cache_store.dart';
import '../../api/cache/flush_policy.dart' show autoMergedFields;
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../models/field_merge.dart';
import '../../models/note_section.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../ui/tp_form.dart';
import '../../ui/tp_inline_banner.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import '../expense/expense_conflict_view.dart';
import '../expense/expense_form_sheet.dart';
import '../expense/expense_members_screen.dart' show showMemberFormSheet;
import '../expense/expense_providers.dart';
import '../expense/repayment_form_sheet.dart';
import '../trip_detail/entry_mutations.dart';
import '../trip_detail/notes/note_field_spec.dart';
import '../trip_detail/trip_providers.dart';
import 'offline_sync.dart';

enum _ConflictChoice { ours, theirs, discard }

Future<void> showConflictResolveSheet(BuildContext context, WidgetRef ref) =>
    showAppTaskSheet<void>(
      context,
      builder: (_) => const _ConflictResolveForm(),
    );

String _fieldLabel(ConflictRecord conflict, String field) {
  if (_noteSection(conflict) case final section?) {
    return noteSectionSpecs(
          section,
        ).where((spec) => _camel(spec.key) == field).firstOrNull?.fullName ??
        field;
  }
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

final _stopPath = RegExp(r'^/trips/([^/]+)/entries/(\d+)$');

String _camel(String key) =>
    key.replaceAllMapped(RegExp(r'_([a-z])'), (m) => m[1]!.toUpperCase());

NoteSection? _noteSection(ConflictRecord conflict) {
  final name = RegExp(r'/notes/([^/]+)/').firstMatch(conflict.path)?.group(1);
  return NoteSection.values.where((s) => s.name == name).firstOrNull;
}

String? _tripRejectionMessage(ConflictRecord conflict) {
  final target = switch (conflict.type) {
    'entry.update' => '這個停留點',
    'note.update' => '這則筆記',
    _ => null,
  };
  if (target == null) return null;
  return conflict.errorCode == 'DATA_NOT_FOUND'
      ? '$target已被刪除，這次的修改沒有存進去。'
      : '伺服器不接受這次修改，沒有存進去。';
}

String? _changedSummary(ConflictRecord conflict) {
  final changed = dirtyFields(conflict.base, conflict.ours);
  if (changed.isEmpty) return null;
  return [
    for (final field in changed)
      '${_fieldLabel(conflict, field)}：${_displayValue(conflict.ours[field])}',
  ].join('，');
}

String _conflictTitle(ConflictRecord conflict, String? stopName) {
  final argTitle = conflict.args['title'];
  if (argTitle is String && argTitle.isNotEmpty) return argTitle;
  final oursTitle = conflict.ours['title'];
  if (oursTitle is String && oursTitle.isNotEmpty) return oursTitle;
  if (_noteSection(conflict) case final section?) {
    return noteSectionTitles[section]!;
  }
  return conflict.type == 'entry.update'
      ? stopName ?? '停留點'
      : '${conflict.type} · ${conflict.path}';
}

String _displayValue(Object? value) {
  if (value == null) return '(空)';
  final text = value.toString();
  return text.isEmpty ? '(空)' : text;
}

class _ConflictResolveForm extends ConsumerStatefulWidget {
  const _ConflictResolveForm();

  @override
  ConsumerState<_ConflictResolveForm> createState() =>
      _ConflictResolveFormState();
}

class _ConflictResolveFormState extends ConsumerState<_ConflictResolveForm> {
  final Map<String, ({ConflictRecord seen, _ConflictChoice choice})> _choices =
      {};
  bool _busy = false;
  bool _failed = false;
  bool _hasNew = false;

  List<ConflictRecord> get _records =>
      ref.read(syncConflictRecordsProvider).value ?? const [];

  bool _isCurrent(ConflictRecord seen, List<ConflictRecord> records) =>
      records.any((c) => c.id == seen.id && c.sameContent(seen));

  void _choose(ConflictRecord conflict, _ConflictChoice choice) => setState(() {
    _failed = false;
    _hasNew = false;
    final records = _records;
    _choices.removeWhere((_, pick) => !_isCurrent(pick.seen, records));
    if (_choices[conflict.id]?.choice == choice) {
      _choices.remove(conflict.id);
    } else {
      _choices[conflict.id] = (seen: conflict, choice: choice);
    }
  });

  Future<void> _done() async {
    if (_choices.isEmpty) {
      await closeAppRouteOrSheet(context);
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
      _hasNew = false;
    });
    final client = ref.read(apiClientProvider);
    final store = ref.read(cacheStoreProvider);
    final before = _records;
    try {
      for (final (:seen, :choice) in [..._choices.values]) {
        final applied = switch (choice) {
          _ConflictChoice.ours => await client.resolveConflictKeepOurs(seen),
          _ConflictChoice.theirs => await client.resolveConflictMergeTheirs(
            seen,
          ),
          _ConflictChoice.discard => await client.resolveConflictKeepTheirs(
            seen,
          ),
        };
        if (applied) _choices.remove(seen.id);
      }
    } on Exception {
      if (!mounted) return;
      invalidateTripFamilies(ref);
      ref.invalidate(expenseLedgerProvider);
      setState(() {
        _busy = false;
        _failed = true;
      });
      return;
    }
    final after = await store.readConflicts();
    if (!mounted) return;
    invalidateTripFamilies(ref);
    ref.invalidate(expenseLedgerProvider);
    setState(() {
      _busy = false;
      _hasNew = after.any((c) => !_isCurrent(c, before));
    });
    if (_choices.isNotEmpty || _hasNew) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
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
      await ref.read(apiClientProvider).resolveConflictFixed(conflict);
      if (mounted) setState(() => _choices.remove(conflict.id));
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
          repayment: ledger.repayments
              .where((r) => r.id == view.entityId)
              .firstOrNull,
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
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    final conflicts = ref.watch(syncConflictRecordsProvider).value ?? const [];
    final currencies = ref.watch(expenseCurrenciesProvider);
    LedgerConflictView? viewOf(ConflictRecord c) {
      final tripId = ledgerConflictTripId(c);
      if (tripId == null) return null;
      final ledger = ref.watch(expenseLedgerProvider(tripId)).value;
      return describeLedgerConflict(c, ledger, currencies);
    }

    String? stopNameOf(ConflictRecord c) {
      final stop = _stopPath.firstMatch(c.path);
      if (stop == null || c.args['title'] is String) return null;
      final entryId = int.parse(stop.group(2)!);
      final days = ref
          .watch(tripDaysProvider(Uri.decodeComponent(stop.group(1)!)))
          .value;
      final entry = days
          ?.expand((day) => day.timeline)
          .where((e) => e.id == entryId)
          .firstOrNull;
      return entry?.master?.name ?? entry?.title;
    }

    final current = {
      for (final pick in _choices.values)
        if (_isCurrent(pick.seen, conflicts)) pick.seen.id: pick.choice,
    };
    final picked = current.length;
    final outdated = !_busy && !_failed && picked < _choices.length;
    return AppFormPage.autoSave(
      title: '同步衝突',
      doneKey: const ValueKey('conflict-apply'),
      onDone: () => unawaited(_done()),
      hasChanges: picked > 0 && !_failed,
      busy: _busy,
      children: [
        if (_failed)
          const Padding(
            padding: EdgeInsets.only(bottom: TpSpacing.s4),
            child: TpInlineBanner(message: '有變更沒處理成功，請再試一次。'),
          ),
        if (_hasNew && !outdated)
          const Padding(
            padding: EdgeInsets.only(bottom: TpSpacing.s4),
            child: TpInlineBanner(message: '處理完又有新的衝突，請再選一次。'),
          ),
        if (outdated)
          const Padding(
            padding: EdgeInsets.only(bottom: TpSpacing.s4),
            child: TpInlineBanner(message: '內容剛有更新，請重新選擇。'),
          ),
        if (conflicts.isEmpty)
          const TpStateView(
            key: ValueKey('conflict-empty'),
            kind: TpStateKind.empty,
            title: '沒有待處理的衝突',
            message: '所有變更都已同步。',
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              0,
              TpSpacing.s4,
              TpSpacing.s4,
            ),
            child: Text(
              '這些變更和雲端版本不同，請逐筆選要保留哪一邊。還沒選的會留到下次。',
              style: theme.textTheme.bodyMedium?.copyWith(color: secondary),
            ),
          ),
          for (final conflict in conflicts)
            _ConflictSection(
              key: ValueKey('conflict-card-${conflict.id}'),
              conflict: conflict,
              view: viewOf(conflict),
              stopName: stopNameOf(conflict),
              choice: current[conflict.id],
              onChoose: (choice) => _choose(conflict, choice),
              onFix: (view) => unawaited(_fix(conflict, view)),
            ),
          Semantics(
            liveRegion: true,
            child: Text(
              '已選 $picked / ${conflicts.length} 筆',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: secondary),
            ),
          ),
        ],
      ],
    );
  }
}

class _ConflictSection extends StatelessWidget {
  const _ConflictSection({
    super.key,
    required this.conflict,
    required this.view,
    required this.stopName,
    required this.choice,
    required this.onChoose,
    required this.onFix,
  });

  final ConflictRecord conflict;
  final LedgerConflictView? view;
  final String? stopName;
  final _ConflictChoice? choice;
  final ValueChanged<_ConflictChoice> onChoose;
  final ValueChanged<LedgerConflictView> onFix;

  @override
  Widget build(BuildContext context) {
    final title = view?.title ?? _conflictTitle(conflict, stopName);
    return conflict.kind == ConflictKind.rejected
        ? _rejected(title)
        : _choiceOfTwo(title);
  }

  Widget _rejected(String title) => TpFormSection(
    title: '$title · 被拒絕、請修正',
    footer: view == null ? _tripRejectionMessage(conflict) : view?.message,
    children: [
      if (view == null ? _changedSummary(conflict) : view?.summary
          case final summary?)
        TpFormRow(label: summary, subtitle: view == null ? '你離線時改的' : '你離線時記的'),
      if (view case final view? when view.fixable)
        TpFormRow(
          key: ValueKey('conflict-fix-${conflict.id}'),
          label: '修正…',
          role: TpFormRowRole.action,
          onTap: () => onFix(view),
        ),
      TpFormCheckRow(
        key: ValueKey('conflict-discard-${conflict.id}'),
        label: '捨棄這筆',
        checked: choice == _ConflictChoice.discard,
        onChanged: (_) => onChoose(_ConflictChoice.discard),
      ),
    ],
  );

  Widget _choiceOfTwo(String title) {
    final groups =
        view?.groups ??
        [
          for (final field in conflict.conflictFields)
            LedgerConflictGroup(
              _fieldLabel(conflict, field),
              [_displayValue(conflict.ours[field])],
              [_displayValue(conflict.theirs[field])],
            ),
        ];
    final first = groups.firstOrNull;
    final theirsLabel = view?.theirsLabel ?? '對方的';
    final merged = autoMergedFields(conflict);
    final autoMerged = view == null && merged.isNotEmpty
        ? '${merged.map((f) => _fieldLabel(conflict, f)).join('、')}只有你改到，會自動合併。'
        : view?.autoMerged;
    if (conflict.kind == ConflictKind.deleteStale) {
      return TpFormSection(
        title: '$title · 刪除與修改衝突',
        children: [
          _option(_ConflictChoice.ours, '仍要刪除'),
          _option(
            _ConflictChoice.theirs,
            '保留$theirsLabel',
            first?.theirs.join('，'),
          ),
        ],
      );
    }
    String? others(List<String> Function(LedgerConflictGroup) side) =>
        groups.length < 2
        ? null
        : [
            for (final g in groups.skip(1)) '${g.label}：${side(g).join('，')}',
          ].join('；');
    String main(List<String>? lines, String fallback) =>
        lines == null || lines.isEmpty ? fallback : lines.join('，');
    return TpFormSection(
      title: '$title · ${first?.label ?? '雙方都改到'}',
      footer: autoMerged,
      children: [
        _option(
          _ConflictChoice.ours,
          '你的：${main(first?.mine, '覆蓋雲端版本')}',
          others((g) => g.mine),
        ),
        _option(
          _ConflictChoice.theirs,
          '$theirsLabel：${main(first?.theirs, '用雲端的版本')}',
          others((g) => g.theirs),
        ),
        if (autoMerged != null)
          _option(_ConflictChoice.discard, '放棄這次修改', '保留雲端版本，你的變更都不送出'),
      ],
    );
  }

  Widget _option(_ConflictChoice value, String label, [String? detail]) =>
      TpSettingsRow(
        key: ValueKey(switch (value) {
          _ConflictChoice.ours => 'conflict-keep-ours-${conflict.id}',
          _ConflictChoice.theirs => 'conflict-keep-theirs-${conflict.id}',
          _ConflictChoice.discard => 'conflict-discard-${conflict.id}',
        }),
        title: label,
        subtitle: detail,
        selected: choice == value,
        inMutuallyExclusiveGroup: true,
        onTap: () => onChoose(value),
      );
}
