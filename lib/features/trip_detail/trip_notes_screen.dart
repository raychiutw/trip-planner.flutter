import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_feedback.dart';
import '../../app/error_message.dart';
import '../../app/irreversible_action.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/note_section.dart';
import '../../models/notes.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/swipe_to_delete.dart';
import 'notes/note_edit_sheet.dart';
import 'notes/note_field_spec.dart';
import '../bot/ask_your_bot_card.dart';
import '../bot/bot_source_label.dart';
import 'reorder_helpers.dart';
import 'trip_providers.dart';
import 'widgets/reorderable_row.dart';

/// 行程筆記：5-section accordion（航班/住宿/預訂/行前須知/緊急聯絡）。
class TripNotesScreen extends ConsumerStatefulWidget {
  const TripNotesScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripNotesScreen> createState() => _TripNotesScreenState();
}

class _TripNotesScreenState extends ConsumerState<TripNotesScreen> {
  @override
  Widget build(BuildContext context) {
    final notesAsync = ref.watch(tripNotesProvider(widget.tripId));
    return Scaffold(
      appBar: const TpAppBar(
        role: TpAppBarRole.detail,
        title: Text('行程筆記'),
      ).withSidebarButton(),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.feed,
        contentKey: const ValueKey('trip-notes-content'),
        child: notesAsync.when(
          skipError: true,
          loading: () =>
              const AppListLoadingSkeleton(key: ValueKey('trip-notes-loading')),
          error: (error, _) => Center(child: _buildLoadError()),
          data: (notes) => _buildSections(
            context,
            notes,
            showRefreshError: notesAsync.hasError,
          ),
        ),
      ),
    );
  }

  Widget _buildLoadError({bool showingPreviousNotes = false}) => Semantics(
    key: const ValueKey('trip-notes-error'),
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.all(TpSpacing.s6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            showingPreviousNotes ? '無法更新行程筆記，顯示先前內容。' : '無法載入行程筆記，請重試。',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: TpSpacing.s2),
          TextButton(
            onPressed: () => ref.invalidate(tripNotesProvider(widget.tripId)),
            child: const Text('重試'),
          ),
        ],
      ),
    ),
  );

  Widget _buildSections(
    BuildContext context,
    TripNotes notes, {
    bool showRefreshError = false,
  }) {
    return Column(
      children: [
        if (showRefreshError)
          _buildLoadError(showingPreviousNotes: true)
        else
          const SizedBox.shrink(),
        Expanded(
          child: ListView(
            key: const ValueKey('trip-notes-list'),
            padding: const EdgeInsets.all(TpSpacing.s4),
            children: [
              for (final section in NoteSection.values)
                _NotesSection(
                  tripId: widget.tripId,
                  section: section,
                  // mobile 預設展開航班(對齊 web TripNotesPage 行為)
                  initiallyExpanded: section == NoteSection.flights,
                  rows: _rowsFor(section, notes),
                ),
              _buildAskBot(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAskBot() => ref
      .watch(tripDetailProvider(widget.tripId))
      .when(
        loading: () => const SizedBox(
          height: 160,
          child: AppListLoadingSkeleton(
            key: ValueKey('ask-bot-loading'),
            itemCount: 1,
          ),
        ),
        error: (error, _) => Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: Column(
              children: [
                const Text('無法載入行程，請重試。', textAlign: TextAlign.center),
                const SizedBox(height: TpSpacing.s2),
                TextButton(
                  key: const ValueKey('ask-bot-retry'),
                  onPressed: () =>
                      ref.invalidate(tripDetailProvider(widget.tripId)),
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        ),
        data: (trip) => AskYourBotCard(
          command: '幫我整理『${trip.title ?? trip.name}』的行前筆記',
          description: '把這句話貼給你的 Bot，它會讀取行程，把航班、住宿、預訂、行前須知與緊急聯絡寫進筆記。',
        ),
      );

  List<_NoteRowData> _rowsFor(NoteSection section, TripNotes notes) =>
      switch (section) {
        NoteSection.flights => [
          for (final f in notes.flights)
            _NoteRowData(
              id: f.id,
              version: f.version,
              editFields: f.toEditFields(),
              display: _FlightRow(f),
              name: '${f.airline} ${f.flightNo}'.trim(),
            ),
        ],
        NoteSection.lodgings => [
          for (final l in notes.lodgings)
            _NoteRowData(
              id: l.id,
              version: l.version,
              editFields: l.toEditFields(),
              display: _LodgingRow(l),
              name: l.name,
            ),
        ],
        NoteSection.reservations => [
          for (final r in notes.reservations)
            _NoteRowData(
              id: r.id,
              version: r.version,
              editFields: r.toEditFields(),
              display: _ReservationRow(r),
              name: r.title,
            ),
        ],
        NoteSection.pretrip => [
          for (final p in notes.pretripNotes)
            _NoteRowData(
              id: p.id,
              version: p.version,
              editFields: p.toEditFields(),
              display: _PretripNoteRow(p),
              name: p.title,
              canReassignToAi: p.canReassignToAi,
            ),
        ],
        NoteSection.emergency => [
          for (final c in notes.emergencyContacts)
            _NoteRowData(
              id: c.id,
              version: c.version,
              editFields: c.toEditFields(),
              display: _EmergencyContactRow(c),
              name: c.name,
              canReassignToAi: c.canReassignToAi,
            ),
        ],
      };
}

/// 單一筆記 row 的資料：id/version（OCC）、editFields（編輯預填）、display（唯讀卡片）。
class _NoteRowData {
  const _NoteRowData({
    required this.id,
    required this.version,
    required this.editFields,
    required this.display,
    this.name = '',
    this.canReassignToAi = false,
  });

  final int id;
  final int version;
  final Map<String, dynamic> editFields;
  final Widget display;

  /// 這筆資料的辨識名稱(航班、住宿名、標題…);刪除確認拿來具名,空字串退回區名。
  final String name;

  /// 原本 AI 產生、目前人工維護 —— 只有這種才給「交還 Bot 維護」。
  final bool canReassignToAi;
}

const _sectionIcons = <NoteSection, IconData>{
  NoteSection.flights: CupertinoIcons.airplane,
  NoteSection.lodgings: CupertinoIcons.bed_double,
  NoteSection.reservations: CupertinoIcons.ticket,
  NoteSection.pretrip: CupertinoIcons.list_bullet,
  NoteSection.emergency: CupertinoIcons.phone,
};

/// 單一 accordion section：hairline 卡片 + ExpansionTile header（icon/標題/count badge）。
/// 區內 rows 可拖曳排序、點擊編輯、左滑刪除;底部「+ 新增」。
class _NotesSection extends ConsumerWidget {
  const _NotesSection({
    required this.tripId,
    required this.section,
    required this.rows,
    this.initiallyExpanded = false,
  });

  final String tripId;
  final NoteSection section;
  IconData get icon => _sectionIcons[section]!;
  String get title => noteSectionTitles[section]!;
  final List<_NoteRowData> rows;
  final bool initiallyExpanded;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    int rowId,
    String name,
  ) {
    return confirmAndDelete(
      context,
      // 筆記列只有左滑刪除這條路徑，不是選單來源，alert 仍合規。
      source: TpDestructiveConfirmSource.direct,
      title: '刪除筆記',
      message: name.trim().isEmpty
          ? '「$title」中的這筆資料會永久刪除，且無法復原。'
          : '「${name.trim()}」會永久刪除，且無法復原。',
      delete: () => ref
          .read(tripRepositoryProvider)
          .deleteNote(section, tripId: tripId, rowId: rowId),
      onSuccess: () => ref.invalidate(tripNotesProvider(tripId)),
    );
  }

  Future<void> _reorder(
    BuildContext context,
    WidgetRef ref,
    int oldIndex,
    int newIndex,
  ) async {
    final items = reorderedSortOrders(
      [for (final r in rows) r.id],
      oldIndex,
      newIndex,
    );
    try {
      await ref
          .read(tripRepositoryProvider)
          .reorderNotes(section, tripId: tripId, items: items);
    } on Exception {
      if (context.mounted) {
        showAppError(context, '排序失敗，請稍後再試');
      }
    } finally {
      ref.invalidate(tripNotesProvider(tripId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      key: ValueKey('notes-section-${section.name}'),
      margin: const EdgeInsets.only(bottom: TpSpacing.s3),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          expansionAnimationStyle: AnimationStyle(
            duration: TpMotion.resolve(
              context,
              const Duration(milliseconds: 200),
            ),
          ),
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: colors.onSurfaceVariant,
          collapsedIconColor: colors.onSurfaceVariant,
          leading: Icon(icon, size: 20, color: colors.onSurfaceVariant),
          title: Row(
            children: [
              Flexible(child: Text(title, style: theme.textTheme.titleMedium)),
              const SizedBox(width: TpSpacing.s2),
              Container(
                key: ValueKey('notes-count-${section.name}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s2,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: const BorderRadius.all(Radius.circular(999)),
                ),
                child: Text(
                  '${rows.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            0,
            TpSpacing.s4,
            TpSpacing.s4,
          ),
          children: [
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: TpSpacing.s2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '尚無資料',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: rows.length,
                onReorderItem: (oldIndex, newIndex) =>
                    _reorder(context, ref, oldIndex, newIndex),
                itemBuilder: (context, i) => _NoteRowTile(
                  key: ValueKey('note-row-${section.name}-${rows[i].id}'),
                  section: section,
                  tripId: tripId,
                  row: rows[i],
                  index: i,
                  onDelete: () =>
                      _delete(context, ref, rows[i].id, rows[i].name),
                  onMoveUp: i == 0
                      ? null
                      : () => _reorder(context, ref, i, i - 1),
                  onMoveDown: i == rows.length - 1
                      ? null
                      : () => _reorder(context, ref, i, i + 1),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('note-add-${section.name}'),
                onPressed: () => showNoteEditSheet(
                  context,
                  tripId: tripId,
                  section: section,
                ),
                icon: const Icon(CupertinoIcons.add),
                label: Text('新增$title'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 可拖曳/點擊/左滑的筆記 row：唯讀 display 卡 + drag handle + 左滑刪除。
/// 可交還 AI 的列另有「⋯」，與長按開同一份錨定選單。
class _NoteRowTile extends ConsumerStatefulWidget {
  const _NoteRowTile({
    super.key,
    required this.section,
    required this.tripId,
    required this.row,
    required this.index,
    required this.onDelete,
    this.onMoveUp,
    this.onMoveDown,
  });

  final NoteSection section;
  final String tripId;
  final _NoteRowData row;
  final int index;
  final Future<void> Function() onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  ConsumerState<_NoteRowTile> createState() => _NoteRowTileState();
}

class _NoteRowTileState extends ConsumerState<_NoteRowTile> {
  /// 「⋯」與長按共用，讓兩個入口開同一份選單。
  final _menuController = TpMoreMenuController();

  NoteSection get section => widget.section;
  String get tripId => widget.tripId;
  _NoteRowData get row => widget.row;

  /// 交還 Bot 維護。**兩個入口並存** —— 這是列上的捷徑,編輯 sheet 內另有一列
  /// 主介面入口。Apple HIG「Context menus」明文:context menu 的動作在主介面
  /// 也必須拿得到。
  Future<void> _reassign() async {
    try {
      await ref
          .read(tripRepositoryProvider)
          .setNoteMaintainer(
            section,
            tripId: tripId,
            rowId: row.id,
            managedBy: NoteMaintainer.ai,
            expectedVersion: row.version,
          );
      if (!mounted) return;
      ref.invalidate(tripNotesProvider(tripId));
      showAppNotice(context, '已交還 Bot 維護');
    } on ApiError catch (error) {
      if (!mounted) return;
      showAppError(context, _maintenanceErrorMessage(error));
    }
  }

  static String _maintenanceErrorMessage(ApiError error) =>
      switch (error.code) {
        'NOTES_AI_NOT_REASSIGNABLE' => '這一則不是 Bot 寫入的，不能交還 Bot 維護。',
        'NOTES_AI_JOB_STALE' => '這一則已經被更新過，請重新整理後再試。',
        _ => hasCjk(error.message) ? error.message : '目前無法變更維護方式。',
      };

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // 長按必須掛在 SwipeToDelete **外面** —— flutter_slidable 會先攔下
      // 手勢,掛在內層的 InkWell.onLongPress 永遠不會觸發。
      onLongPress: row.canReassignToAi ? _menuController.open : null,
      child: _buildRow(context),
    );
  }

  /// 只有可交還的列才有選單；純人工的列不留可聚焦的空按鈕。
  Widget _reassignMenu() {
    return TpMoreMenuButton<int>(
      key: ValueKey('note-more-${section.name}-${row.id}'),
      controller: _menuController,
      tooltip: '筆記選項',
      plain: true,
      items: [
        TpActionItem(
          key: ValueKey('note-menu-reassign-${section.name}-${row.id}'),
          value: 0,
          label: '交還 Bot 維護',
          icon: Icons.smart_toy_outlined,
        ),
      ],
      onSelected: (_) => unawaited(_reassign()),
    );
  }

  Widget _buildRow(BuildContext context) {
    return SwipeToDelete(
      dismissKey: ValueKey('note-dismiss-${section.name}-${row.id}'),
      onDelete: widget.onDelete,
      backgroundMargin: const EdgeInsets.only(bottom: TpSpacing.s3),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => showNoteEditSheet(
                context,
                tripId: tripId,
                section: section,
                initialFields: row.editFields,
                rowId: row.id,
                version: row.version,
              ),
              // 長按掛在這裡沒用 —— 外層 SwipeToDelete(flutter_slidable)
              // 會先攔下手勢。改掛在 SwipeToDelete 之外(見 build 開頭)。
              borderRadius: const BorderRadius.all(
                Radius.circular(TpRadius.md),
              ),
              child: row.display,
            ),
          ),
          if (row.canReassignToAi) _reassignMenu(),
          ReorderDragHandle(
            index: widget.index,
            iconKey: ValueKey('note-drag-${section.name}-${row.id}'),
            onMoveUp: widget.onMoveUp,
            onMoveDown: widget.onMoveDown,
          ),
        ],
      ),
    );
  }
}

/// section 內的唯讀 row 卡片（hairline、radius md）。
class _NoteRowCard extends StatelessWidget {
  const _NoteRowCard({required this.children, this.botSource});

  final List<Widget> children;
  final NoteBotSource? botSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: TpSpacing.s2),
      padding: const EdgeInsets.all(TpSpacing.s3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.all(Radius.circular(TpRadius.md)),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...children,
          if (botSource case final source?) ...[
            const SizedBox(height: TpSpacing.s1),
            Text(
              botSourceLabel(botName: source.name, at: source.writtenAt),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 時間/日期文字（tabular figures）。
class _TimeText extends StatelessWidget {
  const _TimeText(this.values) : formatAsDateTime = true;

  /// 不是日期時間的短文字（如電話）：照原字串顯示，不嘗試解析。
  _TimeText.plain(String text) : values = [text], formatAsDateTime = false;

  final bool formatAsDateTime;

  /// 後端原字串（如 `2026-04-01 08:30`）；多個值以「 ~ 」連接（區間）。
  final List<String> values;

  /// 能解析就走裝置 locale 與 12/24 小時偏好，解析不了才退回原字串。
  static String _format(BuildContext context, String raw) {
    final parsed = DateTime.tryParse(raw);
    return parsed == null ? raw : formatAppDateTime(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stacked = isLargeTextScale(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (stacked && formatAsDateTime && values.length == 1) {
      final parsed = DateTime.tryParse(values.single);
      if (parsed != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(formatAppFullDate(context, parsed), style: style),
            Text(TimeOfDay.fromDateTime(parsed).format(context), style: style),
          ],
        );
      }
    }
    return Text(
      values.map((v) => formatAsDateTime ? _format(context, v) : v).join(' ~ '),
      style: style,
    );
  }
}

/// kind 小 chip；舊 tone API 目前映射為中性色。
class _KindChip extends StatelessWidget {
  const _KindChip({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(999)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg),
      ),
    );
  }
}

class _FlightRow extends StatelessWidget {
  const _FlightRow(this.flight);

  final TripFlight flight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flightTitle = '${flight.airline} ${flight.flightNo}'.trim();
    return _NoteRowCard(
      botSource: flight.botSource,
      children: [
        if (flightTitle.isNotEmpty)
          Text(flightTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: TpSpacing.s1),
        Text(
          '${flight.departAirport} → ${flight.arriveAirport}',
          style: theme.textTheme.bodyMedium,
        ),
        if (flight.departAt.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          _TimeText([flight.departAt]),
        ],
      ],
    );
  }
}

class _LodgingRow extends StatelessWidget {
  const _LodgingRow(this.lodging);

  final TripLodging lodging;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _NoteRowCard(
      botSource: lodging.botSource,
      children: [
        Text(lodging.name, style: theme.textTheme.titleMedium),
        if (lodging.checkInAt.isNotEmpty || lodging.checkOutAt.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          _TimeText([lodging.checkInAt, lodging.checkOutAt]),
        ],
        if (lodging.address.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          Text(
            lodging.address,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _ReservationRow extends StatelessWidget {
  const _ReservationRow(this.reservation);

  final TripReservation reservation;

  static const _kindLabels = {
    'restaurant': '餐廳',
    'experience': '體驗',
    'ticket': '票券',
    'transport': '交通',
    'other': '其他',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _NoteRowCard(
      botSource: reservation.botSource,
      children: [
        Row(
          children: [
            _KindChip(
              label: _kindLabels[reservation.kind] ?? reservation.kind,
              bg: colors.surfaceContainerHighest,
              fg: colors.onSurfaceVariant,
            ),
            const SizedBox(width: TpSpacing.s2),
            Expanded(
              child: Text(
                reservation.title,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (reservation.reservedAt.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          _TimeText([reservation.reservedAt]),
        ],
      ],
    );
  }
}

/// 「Bot 維護」標記。走中性語意層 —— 不另外調色、無 gradient、無 emoji。
class _NoteAiBadge extends StatelessWidget {
  const _NoteAiBadge({required this.rowKey});

  final String rowKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      label: 'Bot 維護',
      container: true,
      excludeSemantics: true,
      child: Padding(
        key: ValueKey('note-ai-badge-$rowKey'),
        padding: const EdgeInsets.only(top: TpSpacing.s1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.smart_toy_outlined, size: 13, color: muted),
            const SizedBox(width: 4),
            Text(
              'Bot 維護',
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PretripNoteRow extends StatelessWidget {
  const _PretripNoteRow(this.pretripNote);

  final TripPretripNote pretripNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _NoteRowCard(
      botSource: pretripNote.botSource,
      children: [
        if (pretripNote.showsAiBadge && pretripNote.botSource == null)
          _NoteAiBadge(rowKey: 'pretrip-${pretripNote.id}'),
        if (pretripNote.section.isNotEmpty)
          Text(
            pretripNote.section,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (pretripNote.title.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          Text(pretripNote.title, style: theme.textTheme.titleMedium),
        ],
        if (pretripNote.content.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          Text(pretripNote.content, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class _EmergencyContactRow extends StatelessWidget {
  const _EmergencyContactRow(this.contact);

  final TripEmergencyContact contact;

  static const _kindLabels = {
    'personal': '個人',
    'embassy': '大使館',
    'police': '警察',
    'medical': '醫療',
    'insurance': '保險',
    'hotel': '飯店',
    'other': '其他',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _NoteRowCard(
      botSource: contact.botSource,
      children: [
        if (contact.showsAiBadge && contact.botSource == null)
          _NoteAiBadge(rowKey: 'emergency-${contact.id}'),
        Row(
          children: [
            Expanded(
              child: Text(contact.name, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(width: TpSpacing.s2),
            _KindChip(
              label: _kindLabels[contact.kind] ?? contact.kind,
              bg: colors.surfaceContainerHighest,
              fg: colors.onSurfaceVariant,
            ),
          ],
        ),
        if (contact.phone.isNotEmpty) ...[
          const SizedBox(height: TpSpacing.s1),
          _TimeText.plain(contact.phone),
        ],
      ],
    );
  }
}
