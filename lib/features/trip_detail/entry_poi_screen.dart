import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../api/trip_repository.dart';
import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/irreversible_action.dart';
import '../../models/day.dart';
import '../../models/entry.dart';
import '../../models/field_merge.dart';
import '../../models/poi_type.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/swipe_to_delete.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart' show TpMoreMenuButton, closeAppRouteOrSheet;
import '../../ui/tp_button.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_picker_field.dart';
import 'entry_mutations.dart';
import 'entry_place_picker_screen.dart';
import 'trip_providers.dart';
import 'widgets/keep_my_version_confirm.dart';
import 'widgets/note_link_text.dart';

enum _AlternateAction { edit, moveUp, moveDown, remove }

/// 開啟 POI 訂位連結的注入點，讓測試可替換外部瀏覽器呼叫。
typedef ReservationUrlLauncher = Future<void> Function(Uri url);

/// 用系統外部瀏覽器 / app 開啟訂位連結。
Future<void> launchReservationUrl(Uri url) async {
  if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
    throw Exception('Unable to open reservation URL: $url');
  }
}

/// 管理地點：正選切換、備選增刪、per-POI 備註/分類/訂位。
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
    final body = entryAsync.when<Widget?>(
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
      data: (_) => null,
    );
    return AppFormPage.step(
      title: '管理地點',
      action: AppFormAction.icon(
        key: const ValueKey('add-alternate'),
        label: '新增備選',
        icon: CupertinoIcons.add,
        onPressed: body == null
            ? () => _openPicker(context, EntryPlacePurpose.addAlternate)
            : null,
      ),
      body: body == null ? null : SafeArea(child: body),
      children: body == null
          ? _sections(context, ref, entryAsync.requireValue)
          : const [],
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
  ) {
    final sameDayEntries = switch (ref.watch(tripDaysProvider(tripId))) {
      AsyncData(:final value) => _sameDayEntries(value, entry.id),
      _ => const <TimelineEntry>[],
    };
    final master = entry.master;
    final alternates = entry.alternates;
    return [
      TpFormSection(
        title: '正選',
        children: [
          if (master == null)
            const TpFormRow(label: '還沒有選地點')
          else ...[
            _PlaceTile(
              poi: master,
              isMaster: true,
              reservationUrlLauncher: reservationUrlLauncher,
              trailing: ExcludeSemantics(
                child: Icon(
                  CupertinoIcons.check_mark,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            TpFormRow(
              key: const ValueKey('poi-edit-master'),
              label: '編輯地點資訊',
              onTap: () => _editPoiInfo(context, ref, entry, master),
            ),
          ],
          TpFormRow(
            key: const ValueKey('change-master'),
            label: master == null ? '選擇地點' : '換成別的地點',
            onTap: () => _openPicker(context, EntryPlacePurpose.changeMaster),
          ),
        ],
      ),
      TpFormSection(
        title: '備選',
        footer: alternates.isEmpty
            ? '按右上角的 ＋ 加入，之後可以設為正選。備選不會算進交通時間。'
            : '備選不會算進交通時間。',
        children: [
          if (alternates.isEmpty) const TpFormRow(label: '還沒有備選'),
          for (final (index, alt) in alternates.indexed)
            SwipeToDelete(
              key: ValueKey(alt.poiId),
              dismissKey: ValueKey('alt-swipe-${alt.poiId}'),
              onDelete: () => _confirmRemoveAlternate(
                context,
                ref,
                entry,
                alt,
                source: TpDestructiveConfirmSource.direct,
              ),
              child: _PlaceTile(
                poi: alt,
                isMaster: false,
                reservationUrlLauncher: reservationUrlLauncher,
                trailing: _alternateActions(
                  context,
                  ref,
                  entry,
                  index,
                  sameDayEntries,
                ),
              ),
            ),
        ],
      ),
    ];
  }

  Widget _alternateActions(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    int index,
    List<TimelineEntry> sameDayEntries,
  ) {
    final alt = entry.alternates[index];
    final name = alt.name ?? '備選地點';
    void setMaster() =>
        unawaited(_confirmSetMaster(context, ref, entry, alt, sameDayEntries));
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          container: true,
          button: true,
          label: '將$name設為正選',
          onTap: setMaster,
          excludeSemantics: true,
          child: TpButton(
            key: ValueKey('alt-setmaster-${alt.poiId}'),
            label: '設為正選',
            onPressed: setMaster,
            size: TpButtonSize.inline,
            role: TpButtonRole.secondary,
          ),
        ),
        TpMoreMenuButton<_AlternateAction>(
          key: ValueKey('alt-more-${alt.poiId}'),
          tooltip: '$name的更多動作',
          plain: true,
          items: joinActionGroups([
            [
              TpActionItem(
                key: ValueKey('poi-edit-${alt.poiId}'),
                value: _AlternateAction.edit,
                label: '編輯地點資訊',
              ),
            ],
            [
              TpActionItem(
                key: ValueKey('alt-move-up-${alt.poiId}'),
                value: _AlternateAction.moveUp,
                label: '上移一格',
                enabled: index > 0,
              ),
              TpActionItem(
                key: ValueKey('alt-move-down-${alt.poiId}'),
                value: _AlternateAction.moveDown,
                label: '下移一格',
                enabled: index < entry.alternates.length - 1,
              ),
            ],
            [
              TpActionItem(
                key: ValueKey('alt-remove-${alt.poiId}'),
                value: _AlternateAction.remove,
                label: '移除備選',
                role: TpActionRole.destructive,
              ),
            ],
          ]),
          onSelected: (action) => unawaited(switch (action) {
            _AlternateAction.edit => _editPoiInfo(context, ref, entry, alt),
            _AlternateAction.moveUp => _moveAlternate(
              context,
              ref,
              entry,
              index,
              -1,
            ),
            _AlternateAction.moveDown => _moveAlternate(
              context,
              ref,
              entry,
              index,
              1,
            ),
            _AlternateAction.remove => _confirmRemoveAlternate(
              context,
              ref,
              entry,
              alt,
              source: TpDestructiveConfirmSource.menu,
            ),
          }),
        ),
      ],
    );
  }

  void _openPicker(BuildContext context, EntryPlacePurpose purpose) =>
      unawaited(
        pushAppFormStep<void>(
          context,
          (_) => EntryPlacePickerScreen(
            tripId: tripId,
            entryId: entryId,
            purpose: purpose,
          ),
        ),
      );

  Future<void> _confirmRemoveAlternate(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    EntryPoiInfo alternate, {
    required TpDestructiveConfirmSource source,
  }) {
    return confirmAndDelete(
      context,
      source: source,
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
    TimelineEntry entry,
    EntryPoiInfo poi,
  ) => pushAppFormStep<void>(
    context,
    (_) => _PoiInfoPage(
      poi: poi,
      onSubmit: (formContext, result) => _run(
        context,
        ref,
        () => _savePoiInfo(
          formContext,
          ref.read(tripRepositoryProvider),
          entry,
          poi,
          result,
        ),
        success: '已儲存',
        showFailure: false,
      ),
    ),
  );

  /// 帶看過的版本送出；旅伴改過時合併，改到同一項先問。[opened] 是打開表單時的停留點。
  Future<void> _savePoiInfo(
    BuildContext context,
    TripRepository repository,
    TimelineEntry opened,
    EntryPoiInfo seen,
    _PoiInfoValue mine,
  ) async {
    Future<void> send(int poiId, Map<String, dynamic> fields, int? version) =>
        repository.updateEntryPoi(
          tripId: tripId,
          entryId: entryId,
          poiId: poiId,
          note: fields['note'] as String,
          poiType: fields['type'] as String,
          reservation: fields['reservation'] as String,
          expectedVersion: version,
        );
    final ours = {
      'note': mine.note,
      'type': mine.type,
      'reservation': mine.reservation,
    };
    try {
      await send(seen.poiId, ours, seen.version);
    } on ApiError catch (error) {
      final isStale = error.status == 409 && error.code == staleEntry;
      if (!isStale && error.status != 404) rethrow;
      final entry = await repository.fetchEntry(
        tripId: tripId,
        entryId: entryId,
      );
      final latest = entry.samePlace(opened, seen);
      if (latest == null) rethrow;
      final theirs = _poiInfoFields(latest);
      final (mine: changes, :clashes) = reapplyFields(
        base: _poiInfoFields(seen),
        ours: ours,
        current: theirs,
      );
      if (clashes.isNotEmpty) {
        if (!context.mounted) rethrow;
        final keep = await confirmKeepMyVersion(
          context,
          what: [
            for (final MapEntry(:key, :value) in _poiInfoLabels.entries)
              if (clashes.contains(key)) value,
          ].join('、'),
        );
        if (!keep) rethrow;
      }
      final next = {...theirs, ...changes};
      if (dirtyFields(theirs, next).isEmpty) return;
      await send(latest.poiId, next, latest.version);
    }
  }

  static const _poiInfoLabels = {
    'type': '分類',
    'reservation': '訂位資訊',
    'note': '備註',
  };

  static Map<String, dynamic> _poiInfoFields(EntryPoiInfo poi) => {
    'note': poi.note?.trim() ?? '',
    'type': poi.type ?? 'attraction',
    'reservation': poi.reservation?.trim() ?? '',
  };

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
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.poi,
    required this.isMaster,
    required this.reservationUrlLauncher,
    required this.trailing,
  });

  final EntryPoiInfo poi;
  final bool isMaster;
  final ReservationUrlLauncher reservationUrlLauncher;
  final Widget trailing;

  String get _summary => isMaster
      ? '時間軸與地圖會顯示這個地點'
      : [
          kPoiTypeLabels[poi.type] ?? '地點',
          if (poi.rating case final rating?) '★ ${rating.toStringAsFixed(1)}',
          if (poi.price?.trim() case final price? when price.isNotEmpty) price,
          if (poi.hours?.trim() case final hours? when hours.isNotEmpty) hours,
        ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final note = poi.note?.trim() ?? '';
    final reservation = poi.reservation?.trim() ?? '';
    final reservationUri = _safeReservationUri(poi.reservationUrl);
    final name = poi.name ?? '未命名地點';
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          semanticsLabel: '${isMaster ? '正選地點' : '備選地點'}，$name',
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          _summary,
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: TpSpacing.s1),
            child: NoteLinkText(
              note,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
        if (reservation.isNotEmpty || reservationUri != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  reservation.isEmpty ? '訂位連結' : '訂位：$reservation',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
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
      ],
    );
    return Semantics(
      key: ValueKey('poi-card-${poi.poiId}'),
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: TpSpacing.s2,
        ),
        child: isLargeTextScale(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  details,
                  Align(alignment: Alignment.centerRight, child: trailing),
                ],
              )
            : Row(
                children: [
                  Expanded(child: details),
                  const SizedBox(width: TpSpacing.s2),
                  trailing,
                ],
              ),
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

typedef _PoiInfoValue = ({String note, String type, String reservation});

class _PoiInfoPage extends StatefulWidget {
  const _PoiInfoPage({required this.poi, required this.onSubmit});

  final EntryPoiInfo poi;
  final Future<bool> Function(BuildContext, _PoiInfoValue) onSubmit;

  @override
  State<_PoiInfoPage> createState() => _PoiInfoPageState();
}

class _PoiInfoPageState extends State<_PoiInfoPage> {
  late final _note = TextEditingController(text: widget.poi.note);
  late final _reservation = TextEditingController(text: widget.poi.reservation);
  late final String _baseType = widget.poi.type ?? 'attraction';
  late String _type = _baseType;
  bool _submitting = false;
  bool _saved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _note.addListener(_changed);
    _reservation.addListener(_changed);
  }

  @override
  void dispose() {
    _note.dispose();
    _reservation.dispose();
    super.dispose();
  }

  void _changed() => setState(() => _error = null);

  bool get _dirty =>
      _note.text != (widget.poi.note ?? '') ||
      _reservation.text != (widget.poi.reservation ?? '') ||
      _type != _baseType;

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    final saved = await widget.onSubmit(context, (
      note: _note.text.trim(),
      type: _type,
      reservation: _reservation.text.trim(),
    ));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _saved = saved;
      if (!saved) _error = '儲存失敗，輸入內容已保留，請重試';
    });
    if (!saved) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await closeAppRouteOrSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final submit = _dirty && !_submitting && !_saved
        ? () => unawaited(_submit())
        : null;
    return AppFormPage(
      title: '編輯地點資訊',
      action: AppFormAction(
        key: const ValueKey('poi-save'),
        label: '儲存',
        busyLabel: '儲存中',
        onPressed: submit,
      ),
      hasChanges: _dirty && !_saved,
      busy: _submitting,
      error: _error,
      onRetry: submit,
      children: [
        TpFormSection(
          children: [
            TpFormRow(label: widget.poi.name ?? '未命名地點', emphasized: true),
            TpPickerField<String>(
              key: const ValueKey('poi-type'),
              label: '分類',
              grouped: true,
              value: _type,
              options: kPoiTypeLabels,
              onChanged: _submitting
                  ? null
                  : (value) => setState(() {
                      _type = value;
                      _error = null;
                    }),
            ),
          ],
        ),
        TpFormSection(
          title: '訂位資訊',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('poi-reservation'),
              controller: _reservation,
              label: '訂位資訊',
              hint: '例如 已訂 11:30，4 位',
              enabled: !_submitting,
            ),
          ],
        ),
        TpFormSection(
          title: '備註',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('poi-note'),
              controller: _note,
              label: '備註',
              hint: '想記下的事',
              enabled: !_submitting,
              minLines: 3,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
            ),
          ],
        ),
      ],
    );
  }
}
