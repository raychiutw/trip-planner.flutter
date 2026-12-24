import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../api/trip_repository.dart' show CustomEntryPoi;
import '../../app/adaptive.dart';
import '../../app/right_pane.dart';
import '../../app/app_feedback.dart';
import '../../app/error_message.dart';
import '../../app/irreversible_action.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/day.dart';
import '../../models/entry.dart';
import '../../models/poi_favorite.dart';
import '../../models/poi_search_result.dart';
import '../../models/poi_type.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_progress_bar.dart';
import '../../ui/tp_picker_field.dart';
import '../../ui/tp_chip.dart';
import '../../ui/swipe_to_delete.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import '../favorites/favorites_providers.dart';
import 'entry_mutations.dart';
import 'trip_providers.dart';
import 'widgets/note_link_text.dart';
import '../../ui/tp_button.dart';

/// 開啟 POI 訂位連結的注入點，讓測試可替換外部瀏覽器呼叫。
typedef ReservationUrlLauncher = Future<void> Function(Uri url);

/// 用系統外部瀏覽器 / app 開啟訂位連結。
Future<void> launchReservationUrl(Uri url) async {
  if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
    throw Exception('Unable to open reservation URL: $url');
  }
}

/// 地點管理全頁：正選切換、備選增刪、per-POI 備註/分類/訂位。
/// OCC = entryPoisVersion（string）;每次操作後重抓 entryDetail 取最新 token。
class EntryPoiScreen extends ConsumerWidget {
  const EntryPoiScreen({
    super.key,
    required this.tripId,
    required this.entryId,
    this.reservationUrlLauncher = launchReservationUrl,
  });

  final String tripId;
  final int entryId;

  /// 訂位連結開啟器；production 用 `url_launcher`，測試可注入 fake。
  final ReservationUrlLauncher reservationUrlLauncher;

  ({String tripId, int entryId}) get _key => (tripId: tripId, entryId: entryId);

  /// 跑一個 POI 操作 → 成功重抓 entryDetail + tripDays;409 重抓 + 提示。
  Future<bool> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() op, {
    required String success,
    bool showFailure = true,
  }) async {
    try {
      // 先拿 notifier:它活在 container 上,await 之後畫面 unmount 也不會擲 StateError。
      final mutations = ref.read(entryMutationsProvider(tripId).notifier);
      await op();
      await mutations.record(EntryMutation.poiUpdated, entryId: entryId);
      if (!context.mounted) return true;
      showAppNotice(context, success);
      return true;
    } on ApiError catch (error) {
      if (!context.mounted) return false;
      ref.read(entryMutationsProvider(tripId).notifier).refreshAfter({
        TripChange.entry,
      }, entryId: entryId);
      if (showFailure) {
        showAppError(
          context,
          error.status == 409 ? '地點已更新，已重新載入' : '操作失敗，請稍後再試',
        );
      }
      return false;
    } on Object {
      if (!context.mounted) return false;
      if (showFailure) showAppError(context, '操作失敗，請稍後再試');
      return false;
    }
  }

  /// 這個停留點在第幾天;days 還沒到手就 null(→ 整趟重算)。
  int? _dayNumOf(WidgetRef ref) {
    final days = ref.read(tripDaysProvider(tripId)).value;
    if (days == null) return null;
    for (final day in days) {
      if (day.timeline.any((e) => e.id == entryId)) return day.dayNum;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryAsync = ref.watch(entryDetailProvider(_key));
    return Scaffold(
      appBar: TpAppBar(
        role: AppRightPane.detailRole(context),
        title: const Text('地點管理'),
      ).withSidebarButton(),
      body: entryAsync.when(
        loading: () =>
            const AppListLoadingSkeleton(key: ValueKey('entry-poi-loading')),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s6),
            child: Semantics(
              key: const ValueKey('entry-poi-load-error'),
              liveRegion: true,
              container: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('無法載入地點，請稍後再試', textAlign: TextAlign.center),
                  const SizedBox(height: TpSpacing.s2),
                  TextButton(
                    onPressed: () => ref.invalidate(entryDetailProvider(_key)),
                    child: const Text('重試'),
                  ),
                ],
              ),
            ),
          ),
        ),
        data: (entry) => _body(context, ref, entry),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, TimelineEntry entry) {
    final theme = Theme.of(context);
    final sameDayEntries = switch (ref.watch(tripDaysProvider(tripId))) {
      AsyncData(:final value) => _sameDayEntries(value, entry.id),
      _ => const <TimelineEntry>[],
    };

    return ListView(
      padding: const EdgeInsets.all(TpSpacing.s4),
      children: [
        Text('正選地點', style: theme.textTheme.titleMedium),
        const SizedBox(height: TpSpacing.s2),
        if (entry.master != null)
          _PoiCard(
            poi: entry.master!,
            isMaster: true,
            reservationUrlLauncher: reservationUrlLauncher,
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey('change-master'),
                  onPressed: () => _changeMaster(context, ref, entry),
                  child: const Text('置換正選'),
                ),
                TextButton(
                  key: const ValueKey('poi-edit-master'),
                  onPressed: () => _editPoiInfo(context, ref, entry.master!),
                  child: const Text('編輯資訊'),
                ),
              ],
            ),
          )
        else
          Text(
            '尚無正選地點',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: TpSpacing.s5),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TpSpacing.s2,
          runSpacing: TpSpacing.s2,
          children: [
            Text('備選地點', style: theme.textTheme.titleMedium),
            TextButton.icon(
              key: const ValueKey('add-alternate'),
              onPressed: () => _addAlternate(context, ref, entry),
              icon: const Icon(CupertinoIcons.add),
              label: const Text('加入備選'),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s2),
        if (entry.alternates.isEmpty)
          Text(
            '尚無備選地點',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (final (index, alt) in entry.alternates.indexed)
            SwipeToDelete(
              key: ValueKey(alt.poiId),
              dismissKey: ValueKey('alt-swipe-${alt.poiId}'),
              backgroundMargin: const EdgeInsets.only(bottom: TpSpacing.s2),
              onDelete: () => _confirmRemoveAlternate(context, ref, entry, alt),
              child: _PoiCard(
                poi: alt,
                isMaster: false,
                reservationUrlLauncher: reservationUrlLauncher,
                trailing: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('alt-move-up-${alt.poiId}'),
                          tooltip: '上移${alt.name ?? '備選地點'}',
                          icon: const Icon(CupertinoIcons.chevron_up),
                          onPressed: index == 0
                              ? null
                              : () => _moveAlternate(
                                  context,
                                  ref,
                                  entry,
                                  index,
                                  -1,
                                ),
                        ),
                        IconButton(
                          key: ValueKey('alt-move-down-${alt.poiId}'),
                          tooltip: '下移${alt.name ?? '備選地點'}',
                          icon: const Icon(CupertinoIcons.chevron_down),
                          onPressed: index == entry.alternates.length - 1
                              ? null
                              : () => _moveAlternate(
                                  context,
                                  ref,
                                  entry,
                                  index,
                                  1,
                                ),
                        ),
                      ],
                    ),
                    TextButton(
                      key: ValueKey('alt-setmaster-${alt.poiId}'),
                      onPressed: () => _confirmSetMaster(
                        context,
                        ref,
                        entry,
                        alt,
                        sameDayEntries,
                      ),
                      child: Text(
                        '設為正選',
                        semanticsLabel: '將${alt.name ?? '備選地點'}設為正選',
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Future<void> _confirmRemoveAlternate(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    EntryPoiInfo alternate,
  ) {
    return confirmAndDelete(
      context,
      // 備選景點只有左滑移除這條路徑，不是選單來源，alert 仍合規。
      source: TpDestructiveConfirmSource.direct,
      title: '移除備選景點？',
      message: '移除「${alternate.name ?? '未命名地點'}」後無法復原。',
      delete: () => ref
          .read(tripRepositoryProvider)
          .removeEntryAlternate(
            tripId: tripId,
            entryId: entryId,
            poiId: alternate.poiId,
            entryPoisVersion: entry.entryPoisVersion,
          ),
      onSuccess: () => unawaited(
        ref
            .read(entryMutationsProvider(tripId).notifier)
            .record(EntryMutation.poiUpdated, entryId: entryId),
      ),
    );
  }

  Future<void> _confirmSetMaster(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    EntryPoiInfo alternate,
    List<TimelineEntry> sameDayEntries,
  ) => ref
      .read(entryMutationsProvider(tripId).notifier)
      .setMaster(
        context,
        entry: entry,
        alternate: alternate,
        sameDayEntries: sameDayEntries,
        dayNum: _dayNumOf(ref),
      );

  Future<void> _editPoiInfo(
    BuildContext context,
    WidgetRef ref,
    EntryPoiInfo poi,
  ) async {
    final controller = AppSheetFormController();
    try {
      await showAppFormSheet(
        context,
        title: '編輯地點資訊',
        submitLabel: '儲存',
        submitKey: const ValueKey('poi-save'),
        cancelKey: const ValueKey('poi-cancel'),
        controller: controller,
        builder: (_) => _PoiInfoForm(
          poi: poi,
          formController: controller,
          onSubmit: (result) => _run(
            context,
            ref,
            () => ref
                .read(tripRepositoryProvider)
                .updateEntryPoi(
                  tripId: tripId,
                  entryId: entryId,
                  poiId: poi.poiId,
                  note: result.note,
                  poiType: result.type,
                  reservation: result.reservation,
                ),
            success: '已儲存',
            showFailure: false,
          ),
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _moveAlternate(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    int fromIndex,
    int delta,
  ) async {
    final toIndex = fromIndex + delta;
    if (toIndex < 0 || toIndex >= entry.alternates.length) return;
    final alternates = entry.alternates.toList();
    final moved = alternates.removeAt(fromIndex);
    alternates.insert(toIndex, moved);
    await _run(
      context,
      ref,
      () => ref
          .read(tripRepositoryProvider)
          .reorderEntryAlternates(
            tripId: tripId,
            entryId: entryId,
            order: [for (final alternate in alternates) alternate.poiId],
            entryPoisVersion: entry.entryPoisVersion,
          ),
      success: '已更新備選順序',
    );
  }

  Future<void> _addAlternate(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
  ) async {
    final dismissalLocked = ValueNotifier(false);
    final hasUnsavedChanges = ValueNotifier(false);
    try {
      await _openPoiPicker(
        context,
        title: '選擇地點',
        dismissalLocked: dismissalLocked,
        hasUnsavedChanges: hasUnsavedChanges,
        builder: (sheetContext, select) => _AlternateSearchSheet(
          onCustomDirtyChanged: (dirty) => hasUnsavedChanges.value = dirty,
          onSelected: (selected) async {
            dismissalLocked.value = true;
            try {
              final succeeded = await _run(
                context,
                ref,
                () => ref
                    .read(tripRepositoryProvider)
                    .addEntryAlternate(
                      tripId: tripId,
                      entryId: entryId,
                      poiId: selected.poiId,
                      poi: selected.poi,
                      customPoi: selected.customPoi,
                      entryPoisVersion: entry.entryPoisVersion,
                    ),
                success: '已加入備選',
                showFailure: false,
              );
              if (succeeded) {
                dismissalLocked.value = false;
                hasUnsavedChanges.value = false;
                if (sheetContext.mounted) select(selected);
              }
              return succeeded;
            } finally {
              dismissalLocked.value = false;
            }
          },
        ),
      );
    } finally {
      dismissalLocked.dispose();
      hasUnsavedChanges.dispose();
    }
  }

  Future<void> _changeMaster(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
  ) async {
    final dismissalLocked = ValueNotifier(false);
    final hasUnsavedChanges = ValueNotifier(false);
    try {
      await _openPoiPicker(
        context,
        title: '選擇地點',
        dismissalLocked: dismissalLocked,
        hasUnsavedChanges: hasUnsavedChanges,
        builder: (sheetContext, select) => _AlternateSearchSheet(
          hintText: '搜尋地點置換正選',
          onCustomDirtyChanged: (dirty) => hasUnsavedChanges.value = dirty,
          onSelected: (selected) async {
            dismissalLocked.value = true;
            try {
              final succeeded = await _run(
                context,
                ref,
                () => ref
                    .read(tripRepositoryProvider)
                    .changeEntryPoi(
                      tripId: tripId,
                      entryId: entryId,
                      poiId: selected.poiId,
                      poi: selected.poi,
                      customPoi: selected.customPoi,
                      entryPoisVersion: entry.entryPoisVersion,
                    ),
                success: '已置換正選',
                showFailure: false,
              );
              if (succeeded) {
                dismissalLocked.value = false;
                hasUnsavedChanges.value = false;
                if (sheetContext.mounted) select(selected);
              }
              return succeeded;
            } finally {
              dismissalLocked.value = false;
            }
          },
        ),
      );
    } finally {
      dismissalLocked.dispose();
      hasUnsavedChanges.dispose();
    }
  }
}

Future<_EntryPoiPick?> _openPoiPicker(
  BuildContext context, {
  required String title,
  required ValueNotifier<bool> dismissalLocked,
  required ValueNotifier<bool> hasUnsavedChanges,
  required Widget Function(BuildContext, ValueChanged<_EntryPoiPick>) builder,
}) => AppRightPane.contentOf(context) == null
    ? showAppSelectionSheet<_EntryPoiPick>(
        context,
        title: title,
        dismissalLocked: dismissalLocked,
        hasUnsavedChanges: hasUnsavedChanges,
        builder: builder,
      )
    : AppRightPane.push<_EntryPoiPick>(
        context,
        (_) => _PoiPickerPane(
          title: title,
          dismissalLocked: dismissalLocked,
          hasUnsavedChanges: hasUnsavedChanges,
          builder: builder,
        ),
      );

class _PoiPickerPane extends StatefulWidget {
  const _PoiPickerPane({
    required this.title,
    required this.dismissalLocked,
    required this.hasUnsavedChanges,
    required this.builder,
  });

  final String title;
  final ValueNotifier<bool> dismissalLocked;
  final ValueNotifier<bool> hasUnsavedChanges;
  final Widget Function(BuildContext, ValueChanged<_EntryPoiPick>) builder;

  @override
  State<_PoiPickerPane> createState() => _PoiPickerPaneState();
}

class _PoiPickerPaneState extends State<_PoiPickerPane> {
  final _dismissController = AppUnsavedChangesController();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.dismissalLocked,
      widget.hasUnsavedChanges,
    ]),
    builder: (context, child) => AppUnsavedChangesGuard(
      controller: _dismissController,
      hasChanges: widget.hasUnsavedChanges.value,
      dismissalEnabled: !widget.dismissalLocked.value,
      child: child!,
    ),
    child: Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(widget.title)),
      body: widget.builder(context, Navigator.of(context).pop),
    ),
  );
}

class _EntryPoiPick {
  const _EntryPoiPick.search(this.poi) : poiId = null, customPoi = null;

  const _EntryPoiPick.favorite(this.poiId) : poi = null, customPoi = null;

  const _EntryPoiPick.custom(this.customPoi) : poi = null, poiId = null;

  final PoiSearchResult? poi;
  final int? poiId;
  final CustomEntryPoi? customPoi;
}

/// 正選/備選共用卡：名稱 + 分類 label + 評分 + 備註/訂位 + 尾端操作。
class _PoiCard extends StatelessWidget {
  const _PoiCard({
    required this.poi,
    required this.isMaster,
    required this.reservationUrlLauncher,
    required this.trailing,
  });

  final EntryPoiInfo poi;
  final bool isMaster;
  final ReservationUrlLauncher reservationUrlLauncher;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final reservationUri = _safeReservationUri(poi.reservationUrl);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          poi.name ?? '未命名地點',
          semanticsLabel:
              '${isMaster ? '正選地點' : '備選地點'}，${poi.name ?? '未命名地點'}',
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          [
            kPoiTypeLabels[poi.type] ?? 'POI',
            if (poi.rating != null) '★ ${poi.rating!.toStringAsFixed(1)}',
          ].join('  ·  '),
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        if (poi.note != null && poi.note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: TpSpacing.s1),
            child: NoteLinkText(
              poi.note!,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
        if (poi.reservation != null && poi.reservation!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: TpSpacing.s1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    '訂位:${poi.reservation!}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
                if (reservationUri != null) ...[
                  const SizedBox(width: TpSpacing.s1),
                  IconButton(
                    key: ValueKey('poi-reservation-link-${poi.poiId}'),
                    tooltip: '開啟訂位連結',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: TpSpacing.tapMin,
                      height: TpSpacing.tapMin,
                    ),
                    iconSize: 18,
                    icon: const Icon(CupertinoIcons.arrow_up_right_square),
                    onPressed: () => _openReservationUrl(
                      context,
                      reservationUrlLauncher,
                      reservationUri,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 24;
    return Container(
      key: ValueKey('poi-card-${poi.poiId}'),
      margin: const EdgeInsets.only(bottom: TpSpacing.s2),
      padding: const EdgeInsets.all(TpSpacing.s3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(TpRadius.md),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                details,
                Align(alignment: Alignment.centerRight, child: trailing),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: details),
                trailing,
              ],
            ),
    );
  }
}

List<TimelineEntry> _sameDayEntries(List<TripDay> days, int entryId) {
  for (final day in days) {
    for (final entry in day.timeline) {
      if (entry.id == entryId) return day.timeline;
    }
  }
  return const <TimelineEntry>[];
}

Uri? _safeReservationUri(String? rawUrl) {
  final value = rawUrl?.trim();
  if (value == null || value.isEmpty) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme) return null;
  return switch (uri.scheme.toLowerCase()) {
    'http' || 'https' => uri,
    _ => null,
  };
}

Future<void> _openReservationUrl(
  BuildContext context,
  ReservationUrlLauncher launcher,
  Uri url,
) async {
  try {
    await launcher(url);
  } on Exception {
    if (!context.mounted) return;
    showAppError(context, '無法開啟訂位連結');
  }
}

typedef _PoiInfoValue = ({String? note, String type, String? reservation});

/// per-POI 短任務表單；失敗保留輸入，成功後由共用 form sheet 關閉。
class _PoiInfoForm extends StatefulWidget {
  const _PoiInfoForm({
    required this.poi,
    required this.formController,
    required this.onSubmit,
  });

  final EntryPoiInfo poi;
  final AppSheetFormController formController;
  final Future<bool> Function(_PoiInfoValue) onSubmit;

  @override
  State<_PoiInfoForm> createState() => _PoiInfoFormState();
}

class _PoiInfoFormState extends State<_PoiInfoForm> {
  late final TextEditingController _note;
  late final TextEditingController _resv;
  late String _type;
  late final String _baseNote;
  late final String _baseReservation;
  late final String _baseType;
  bool _dirty = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: widget.poi.note ?? '');
    _resv = TextEditingController(text: widget.poi.reservation ?? '');
    _type = widget.poi.type ?? 'attraction';
    _baseNote = _note.text;
    _baseReservation = _resv.text;
    _baseType = _type;
    _note.addListener(_markChanged);
    _resv.addListener(_markChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController.attach(_submit);
      _syncFormState();
    });
  }

  @override
  void dispose() {
    _note.removeListener(_markChanged);
    _resv.removeListener(_markChanged);
    _note.dispose();
    _resv.dispose();
    super.dispose();
  }

  void _markChanged() {
    final dirty =
        _note.text != _baseNote ||
        _resv.text != _baseReservation ||
        _type != _baseType;
    setState(() {
      _dirty = dirty;
      _error = null;
    });
    _syncFormState();
  }

  void _syncFormState() {
    widget.formController.update(
      dirty: _dirty,
      canSubmit: _dirty && !_submitting,
      submitting: _submitting,
    );
  }

  Future<bool> _submit() async {
    if (_submitting || !_dirty) return false;
    setState(() {
      _submitting = true;
      _error = null;
    });
    _syncFormState();
    final note = _note.text.trim();
    final reservation = _resv.text.trim();
    final succeeded = await widget.onSubmit((
      note: note.isEmpty ? null : note,
      type: _type,
      reservation: reservation.isEmpty ? null : reservation,
    ));
    if (!mounted) return succeeded;
    setState(() {
      _submitting = false;
      if (!succeeded) {
        _error = '儲存失敗，輸入內容已保留，請重試';
      }
    });
    _syncFormState();
    return succeeded;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TpSpacing.s4),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('poi-note'),
              controller: _note,
              enabled: !_submitting,
              decoration: const InputDecoration(labelText: '備註'),
              maxLines: 2,
            ),
            const SizedBox(height: TpSpacing.s3),
            const Text('分類'),
            const SizedBox(height: TpSpacing.s1),
            Wrap(
              spacing: TpSpacing.s2,
              children: [
                for (final e in kPoiTypeLabels.entries)
                  TpChip(
                    key: ValueKey('poi-type-${e.key}'),
                    label: e.value,
                    selected: _type == e.key,
                    onPressed: _submitting
                        ? null
                        : () {
                            setState(() {
                              _type = e.key;
                            });
                            _markChanged();
                          },
                  ),
              ],
            ),
            const SizedBox(height: TpSpacing.s3),
            TextField(
              key: const ValueKey('poi-reservation'),
              controller: _resv,
              enabled: !_submitting,
              decoration: const InputDecoration(labelText: '訂位資訊'),
            ),
            if (_submitting) ...[
              const SizedBox(height: TpSpacing.s3),
              Semantics(
                liveRegion: true,
                label: '正在儲存地點資訊',
                child: const TpProgressBar(
                  key: ValueKey('poi-info-progress'),
                  semanticLabel: null,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: TpSpacing.s3),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const ValueKey('poi-info-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Entry POI 操作共用搜尋 sheet（複用探索的 poiRepositoryProvider.searchPois）。
class _AlternateSearchSheet extends ConsumerStatefulWidget {
  const _AlternateSearchSheet({
    required this.onSelected,
    this.onCustomDirtyChanged,
    this.hintText = '搜尋地點加入備選',
  });

  final Future<bool> Function(_EntryPoiPick) onSelected;
  final ValueChanged<bool>? onCustomDirtyChanged;
  final String hintText;

  @override
  ConsumerState<_AlternateSearchSheet> createState() =>
      _AlternateSearchSheetState();
}

enum _PoiPickerTab { search, favorites, custom }

class _AlternateSearchSheetState extends ConsumerState<_AlternateSearchSheet> {
  final _ctrl = TextEditingController();
  final _customNameCtrl = TextEditingController();
  final _customLatCtrl = TextEditingController();
  final _customLngCtrl = TextEditingController();
  _PoiPickerTab _tab = _PoiPickerTab.search;
  List<PoiSearchResult> _results = const [];
  List<PoiFavorite> _favorites = const [];
  bool _searching = false;
  int _searchRequest = 0;
  String? _searchError;
  bool _searchedEmpty = false;
  bool _favoritesLoaded = false;
  bool _favoritesLoading = false;
  String? _favoritesError;
  String _customPoiType = 'attraction';
  String? _customError;
  String? _latError;
  String? _lngError;
  bool _submitting = false;
  String? _submitError;
  bool _customDirty = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _customNameCtrl.dispose();
    _customLatCtrl.dispose();
    _customLngCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _ctrl.text.trim();
    final request = ++_searchRequest;
    if (q.length < 2) {
      if (mounted) {
        setState(() {
          _results = const [];
          _searching = false;
          _searchError = null;
          _searchedEmpty = false;
        });
      }
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await ref.read(poiRepositoryProvider).searchPois(q: q);
      if (mounted && request == _searchRequest) {
        setState(() {
          _results = results;
          _searching = false;
          _searchedEmpty = results.isEmpty;
        });
      }
    } on Exception catch (error) {
      if (mounted && request == _searchRequest) {
        setState(() {
          _searching = false;
          _searchError = mapsQuotaMessage(error) ?? '搜尋失敗，請稍後再試';
          _searchedEmpty = false;
          _results = const [];
        });
      }
    }
  }

  Future<void> _selectTab(_PoiPickerTab tab) async {
    if (_tab != tab) {
      setState(() => _tab = tab);
    }
    if (tab == _PoiPickerTab.favorites &&
        !_favoritesLoaded &&
        !_favoritesLoading) {
      await _loadFavorites();
    }
  }

  Future<void> _loadFavorites() async {
    setState(() {
      _favoritesLoading = true;
      _favoritesError = null;
    });
    try {
      final favorites = await ref
          .read(favoritesRepositoryProvider)
          .fetchFavorites();
      if (!mounted) return;
      setState(() {
        _favorites = favorites;
        _favoritesLoaded = true;
        _favoritesLoading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _favoritesLoading = false;
        _favoritesError = '載入收藏失敗，請稍後再試';
      });
    }
  }

  Widget _tabButton({
    required _PoiPickerTab tab,
    required String label,
    required Key key,
  }) {
    final selected = _tab == tab;
    return Expanded(
      // 自製分段以填色區分選取，語意要同步帶 selected。
      child: MergeSemantics(
        child: Semantics(
          selected: selected,
          child: selected
              ? FilledButton(
                  key: key,
                  onPressed: () => _selectTab(tab),
                  child: Text(label),
                )
              : OutlinedButton(
                  key: key,
                  onPressed: () => _selectTab(tab),
                  child: Text(label),
                ),
        ),
      ),
    );
  }

  Future<void> _submitPick(_EntryPoiPick pick) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    final succeeded = await widget.onSelected(pick);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (!succeeded) {
        _submitError = '操作失敗，選取內容已保留，請重試';
      }
    });
  }

  void _syncCustomDirty() {
    final dirty =
        _customNameCtrl.text.isNotEmpty ||
        _customLatCtrl.text.isNotEmpty ||
        _customLngCtrl.text.isNotEmpty ||
        _customPoiType != 'attraction';
    if (_customDirty == dirty) return;
    _customDirty = dirty;
    widget.onCustomDirtyChanged?.call(dirty);
  }

  void _submitCustom() {
    final name = _customNameCtrl.text.trim();
    final lat = double.tryParse(_customLatCtrl.text.trim());
    final lng = double.tryParse(_customLngCtrl.text.trim());
    final latOk = lat != null && lat >= -90 && lat <= 90;
    final lngOk = lng != null && lng >= -180 && lng <= 180;
    if (name.isEmpty || !latOk || !lngOk) {
      setState(() {
        _customError = name.isEmpty ? '請輸入名稱' : null;
        _latError = latOk ? null : (lat == null ? '請輸入有效緯度' : '緯度需介於 -90 到 90');
        _lngError = lngOk
            ? null
            : (lng == null ? '請輸入有效經度' : '經度需介於 -180 到 180');
      });
      return;
    }
    _submitPick(
      _EntryPoiPick.custom(
        CustomEntryPoi(name: name, lat: lat, lng: lng, poiType: _customPoiType),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: IgnorePointer(
        ignoring: _submitting,
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _tabButton(
                    tab: _PoiPickerTab.search,
                    label: '搜尋',
                    key: const ValueKey('poi-picker-tab-search'),
                  ),
                  const SizedBox(width: TpSpacing.s2),
                  _tabButton(
                    tab: _PoiPickerTab.favorites,
                    label: '收藏',
                    key: const ValueKey('poi-picker-tab-favorites'),
                  ),
                  const SizedBox(width: TpSpacing.s2),
                  _tabButton(
                    tab: _PoiPickerTab.custom,
                    label: '自訂',
                    key: const ValueKey('poi-picker-tab-custom'),
                  ),
                ],
              ),
              const SizedBox(height: TpSpacing.s3),
              if (_submitting) ...[
                Semantics(
                  liveRegion: true,
                  label: '正在儲存地點',
                  child: const TpProgressBar(
                    key: ValueKey('poi-picker-submit-progress'),
                    height: 2,
                    semanticLabel: null,
                  ),
                ),
                const SizedBox(height: TpSpacing.s2),
              ],
              if (_submitError != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _submitError!,
                    key: const ValueKey('poi-picker-submit-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                const SizedBox(height: TpSpacing.s2),
              ],
              if (_tab == _PoiPickerTab.search) ...[
                AppSearchField(
                  fieldKey: const ValueKey('alt-search-field'),
                  controller: _ctrl,
                  placeholder: widget.hintText,
                  debounce: const Duration(milliseconds: 300),
                  onChanged: (_) => _search(),
                  onSubmitted: (_) => _search(),
                ),
                if (_searching) ...[
                  const SizedBox(height: TpSpacing.s1),
                  const TpProgressBar(height: 2, semanticLabel: '搜尋中'),
                ],
                const SizedBox(height: TpSpacing.s3),
                if (_searchError != null || (_searchedEmpty && !_searching))
                  Semantics(
                    key: const ValueKey('poi-picker-search-status'),
                    liveRegion: true,
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.all(TpSpacing.s3),
                      child: Column(
                        children: [
                          Text(
                            _searchError ?? '找不到符合的地點',
                            textAlign: TextAlign.center,
                          ),
                          if (_searchError != null)
                            TextButton(
                              key: const ValueKey('poi-picker-search-retry'),
                              onPressed: () => unawaited(_search()),
                              child: const Text('重試'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    shrinkWrap: true,
                    children: [
                      for (final poi in _results)
                        ListTile(
                          key: ValueKey('alt-result-${poi.placeId}'),
                          title: Text(poi.name),
                          subtitle: poi.address == null
                              ? null
                              : Text(poi.address!),
                          onTap: _submitting
                              ? null
                              : () => _submitPick(_EntryPoiPick.search(poi)),
                        ),
                    ],
                  ),
                ),
              ] else if (_tab == _PoiPickerTab.favorites) ...[
                if (_favoritesLoading)
                  const SizedBox(
                    height: 180,
                    child: AppListLoadingSkeleton(
                      key: ValueKey('entry-poi-favorites-loading'),
                      itemCount: 1,
                    ),
                  )
                else if (_favoritesError != null)
                  Semantics(
                    key: const ValueKey('poi-picker-favorites-error'),
                    liveRegion: true,
                    container: true,
                    child: Padding(
                      padding: const EdgeInsets.all(TpSpacing.s4),
                      child: Column(
                        children: [
                          Text(_favoritesError!),
                          TextButton(
                            key: const ValueKey('poi-picker-favorites-retry'),
                            onPressed: () => unawaited(_loadFavorites()),
                            child: const Text('重試'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_favoritesLoaded && _favorites.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(TpSpacing.s4),
                    child: Text('還沒有收藏景點'),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      shrinkWrap: true,
                      children: [
                        for (final favorite in _favorites)
                          ListTile(
                            key: ValueKey('poi-picker-favorite-${favorite.id}'),
                            title: Text(favorite.displayName),
                            subtitle: favorite.poiAddress == null
                                ? null
                                : Text(favorite.poiAddress!),
                            onTap: _submitting
                                ? null
                                : () => _submitPick(
                                    _EntryPoiPick.favorite(favorite.poiId),
                                  ),
                          ),
                      ],
                    ),
                  ),
              ] else ...[
                TextField(
                  key: const ValueKey('poi-picker-custom-name'),
                  controller: _customNameCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '名稱',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    _syncCustomDirty();
                    if (_customError != null) {
                      setState(() => _customError = null);
                    }
                  },
                ),
                const SizedBox(height: TpSpacing.s2),
                TpPickerField<String>(
                  key: const ValueKey('poi-picker-custom-type'),
                  label: '類型',
                  value: _customPoiType,
                  options: kPoiTypeLabels,
                  onChanged: (value) {
                    setState(() => _customPoiType = value);
                    _syncCustomDirty();
                  },
                ),
                const SizedBox(height: TpSpacing.s2),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('poi-picker-custom-lat'),
                        controller: _customLatCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: '緯度',
                          border: const OutlineInputBorder(),
                          errorText: _latError,
                        ),
                        onChanged: (_) {
                          _syncCustomDirty();
                          if (_customError != null || _latError != null) {
                            setState(() {
                              _customError = null;
                              _latError = null;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: TpSpacing.s2),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('poi-picker-custom-lng'),
                        controller: _customLngCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: '經度',
                          border: const OutlineInputBorder(),
                          errorText: _lngError,
                        ),
                        onChanged: (_) {
                          _syncCustomDirty();
                          if (_customError != null || _lngError != null) {
                            setState(() {
                              _customError = null;
                              _lngError = null;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                if (_customError != null) ...[
                  const SizedBox(height: TpSpacing.s2),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _customError!,
                      key: const ValueKey('poi-custom-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: TpSpacing.s3),
                SizedBox(
                  width: double.infinity,
                  child: TpButton(
                    key: const ValueKey('poi-picker-custom-submit'),
                    label: _submitting ? '處理中…' : '使用自訂地點',
                    onPressed: _submitting ? null : _submitCustom,
                    size: TpButtonSize.wide,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
