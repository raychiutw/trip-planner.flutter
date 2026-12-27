import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/adaptive_content.dart';
import '../../app/app_feedback.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/irreversible_action.dart';
import '../../app/my_trips.dart';
import '../../models/note_content.dart' show noteTelUri;
import '../../models/note_section.dart';
import '../../models/notes.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/swipe_to_delete.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_button.dart';
import '../../ui/tp_settings_group.dart' show TpGroupedSurface;
import '../../ui/tp_sidebar_app_bar.dart';
import '../../ui/tp_tag.dart';
import '../bot/ask_your_bot_card.dart';
import '../bot/bot_source_label.dart';
import 'note_content_field.dart' show openNoteLink;
import 'notes/note_edit_sheet.dart';
import 'notes/note_field_spec.dart';
import 'reorder_helpers.dart';
import 'trip_providers.dart';
import 'widgets/reorderable_row.dart';

class TripNotesScreen extends ConsumerStatefulWidget {
  const TripNotesScreen({super.key, required this.tripId, this.section});

  final String tripId;
  final NoteSection? section;

  @override
  ConsumerState<TripNotesScreen> createState() => _TripNotesScreenState();
}

class _TripNotesScreenState extends ConsumerState<TripNotesScreen> {
  void _openSheet([NoteRow? row]) {
    final start = ref.read(tripDetailProvider(widget.tripId)).value?.startDate;
    unawaited(
      showNoteEditSheet(
        context,
        tripId: widget.tripId,
        section: widget.section!,
        row: row,
        month: start == null ? null : DateTime.tryParse(start),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notesAsync = ref.watch(tripNotesProvider(widget.tripId));
    ref.watch(tripDetailProvider(widget.tripId));
    final canEdit =
        ref
            .watch(myTripsProvider)
            .value
            ?.where((trip) => trip.tripId == widget.tripId)
            .firstOrNull
            ?.canEdit ??
        true;
    final section = widget.section;
    final title = noteSectionTitles[section];
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: Text(title ?? '行程筆記'),
        actions: [
          if (section != null && canEdit && notesAsync.hasValue)
            TpToolbarIconButton(
              key: const ValueKey('note-add'),
              icon: CupertinoIcons.add,
              tooltip: '新增$title',
              onPressed: _openSheet,
            ),
        ],
      ).withSidebarButton(),
      body: AppAdaptiveContent(
        maxWidth: AppContentWidth.feed,
        contentKey: const ValueKey('trip-notes-content'),
        child: notesAsync.when(
          skipError: true,
          loading: () =>
              const AppListLoadingSkeleton(key: ValueKey('trip-notes-loading')),
          error: (error, _) => Center(child: _buildLoadError()),
          data: (notes) => Column(
            children: [
              if (notesAsync.hasError)
                _buildLoadError(showingPreviousNotes: true)
              else
                const SizedBox.shrink(),
              Expanded(
                child: ListView(
                  key: const ValueKey('trip-notes-list'),
                  padding: const EdgeInsets.all(TpSpacing.s4).add(
                    EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                  children: section == null
                      ? [
                          _Overview(tripId: widget.tripId, notes: notes),
                          if (canEdit) ...[
                            const SizedBox(height: TpSpacing.s5),
                            _buildAskBot(),
                          ],
                        ]
                      : [
                          _SectionList(
                            tripId: widget.tripId,
                            section: section,
                            rows: notes.rows(section),
                            canEdit: canEdit,
                            onOpen: _openSheet,
                          ),
                        ],
                ),
              ),
            ],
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
          command: '幫我整理『${trip.title ?? trip.name}』的行程筆記',
          description: '把這句話貼給你的 Bot',
        ),
      );
}

typedef _SectionLook = ({IconData icon, Color fill, Color onFill, Color text});

_SectionLook _lookOf(BuildContext context, NoteSection section) {
  final scheme = Theme.of(context).colorScheme;
  _SectionLook toned(IconData icon, TpTone tone) {
    final colors = scheme.tone(tone);
    return (
      icon: icon,
      fill: colors.fill,
      onFill: colors.onFill,
      text: colors.foreground,
    );
  }

  return switch (section) {
    NoteSection.flights => toned(CupertinoIcons.airplane, TpTone.caramel),
    NoteSection.lodgings => toned(CupertinoIcons.bed_double, TpTone.caramel),
    NoteSection.reservations => toned(CupertinoIcons.ticket, TpTone.cocoa),
    NoteSection.pretrip => toned(CupertinoIcons.doc_text, TpTone.brown),
    NoteSection.emergency => (
      icon: CupertinoIcons.phone_fill,
      fill: scheme.error,
      onFill: scheme.onError,
      text: scheme.error,
    ),
  };
}

class _Overview extends StatelessWidget {
  const _Overview({required this.tripId, required this.notes});

  final String tripId;
  final TripNotes notes;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = isLargeTextScale(context)
          ? 1
          : constraints.maxWidth >= 560
          ? 3
          : 2;
      const sections = NoteSection.values;
      return Column(
        children: [
          for (var start = 0; start < sections.length; start += columns) ...[
            if (start > 0) const SizedBox(height: TpSpacing.s3),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) const SizedBox(width: TpSpacing.s3),
                    Expanded(
                      child: i < sections.length
                          ? _Tile(
                              tripId: tripId,
                              section: sections[i],
                              rows: notes.rows(sections[i]),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.tripId,
    required this.section,
    required this.rows,
  });

  final String tripId;
  final NoteSection section;
  final List<NoteRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = _lookOf(context, section);
    final title = noteSectionTitles[section]!;
    final first = rows.isEmpty ? '還沒有資料' : noteRowName(section, rows.first);
    void open() => unawaited(
      context.push(
        '/trips/${Uri.encodeComponent(tripId)}/notes/${section.name}',
      ),
    );
    return Semantics(
      key: ValueKey('notes-tile-${section.name}'),
      container: true,
      button: true,
      label: '$title，${rows.length} 筆，$first',
      onTap: open,
      excludeSemantics: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(TpRadius.grouped),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: look.fill,
                        borderRadius: BorderRadius.circular(TpRadius.lg),
                      ),
                      child: Icon(look.icon, size: 22, color: look.onFill),
                    ),
                    Text(
                      '${rows.length}',
                      key: ValueKey('notes-count-${section.name}'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: look.text,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TpSpacing.s3),
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionList extends ConsumerWidget {
  const _SectionList({
    required this.tripId,
    required this.section,
    required this.rows,
    required this.canEdit,
    required this.onOpen,
  });

  final String tripId;
  final NoteSection section;
  final List<NoteRow> rows;
  final bool canEdit;
  final void Function([NoteRow? row]) onOpen;

  String get _title => noteSectionTitles[section]!;

  Future<void> _delete(BuildContext context, WidgetRef ref, NoteRow row) =>
      confirmAndDelete(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '刪除$_title？',
        message: '「${noteRowName(section, row)}」會永久刪除，無法復原。',
        actionLabel: '刪除$_title',
        delete: () => ref
            .read(tripRepositoryProvider)
            .deleteNote(
              section,
              tripId: tripId,
              rowId: row.id,
              expectedVersion: row.version,
              seen: row.fields,
            ),
        refusalReason: (error) {
          if (error is! ApiError || error.code != staleEntry) return null;
          ref.invalidate(tripNotesProvider(tripId));
          return '沒有刪除。協作者剛改過這一則，請看過最新內容再刪一次。';
        },
        onSuccess: () => ref.invalidate(tripNotesProvider(tripId)),
      );

  Future<void> _reorder(
    BuildContext context,
    WidgetRef ref,
    int oldIndex,
    int newIndex,
  ) async {
    final items = reorderedSortOrders(
      [for (final row in rows) row.id],
      oldIndex,
      newIndex,
    );
    try {
      await ref
          .read(tripRepositoryProvider)
          .reorderNotes(section, tripId: tripId, items: items);
    } on Exception {
      if (context.mounted) showAppError(context, '排序失敗，請稍後再試');
    } finally {
      ref.invalidate(tripNotesProvider(tripId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (rows.isEmpty) return _buildEmpty(context);
    final sortable = canEdit && rows.length > 1;
    return TpGroupedSurface(
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: rows.length,
          onReorderItem: (oldIndex, newIndex) =>
              _reorder(context, ref, oldIndex, newIndex),
          itemBuilder: (context, i) {
            final row = rows[i];
            final content = _Row(
              section: section,
              row: row,
              onOpen: canEdit ? () => onOpen(row) : null,
              handle: !sortable
                  ? null
                  : ReorderDragHandle(
                      index: i,
                      iconKey: ValueKey('note-drag-${section.name}-${row.id}'),
                      onMoveUp: i == 0
                          ? null
                          : () => _reorder(context, ref, i, i - 1),
                      onMoveDown: i == rows.length - 1
                          ? null
                          : () => _reorder(context, ref, i, i + 1),
                    ),
            );
            return Column(
              key: ValueKey('note-row-${section.name}-${row.id}'),
              children: [
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: TpSpacing.s4,
                    endIndent: TpSpacing.s4,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                if (canEdit)
                  SwipeToDelete(
                    dismissKey: ValueKey(
                      'note-dismiss-${section.name}-${row.id}',
                    ),
                    onDelete: () => _delete(context, ref, row),
                    child: content,
                  )
                else
                  content,
              ],
            );
          },
        ),
        if (canEdit) _buildAddRow(context),
      ],
    );
  }

  Widget _buildAddRow(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return InkWell(
      key: ValueKey('note-add-${section.name}'),
      onTap: onOpen,
      child: Semantics(
        button: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TpSpacing.s4,
              vertical: TpSpacing.s2,
            ),
            child: Row(
              children: [
                Icon(CupertinoIcons.add, size: 20, color: color),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Text(
                    '新增$_title',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      key: const ValueKey('trip-notes-empty'),
      padding: const EdgeInsets.symmetric(vertical: TpSpacing.s8),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              _lookOf(context, section).icon,
              size: 28,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: TpSpacing.s4),
          Text(
            '還沒有資料',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: TpSpacing.s2),
          Text(
            '訂位、訂房與聯絡方式都可以記在這裡。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (canEdit) ...[
            const SizedBox(height: TpSpacing.s4),
            TpButton(
              key: ValueKey('note-add-${section.name}'),
              label: '新增$_title',
              onPressed: onOpen,
            ),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.section,
    required this.row,
    this.onOpen,
    this.handle,
  });

  final NoteSection section;
  final NoteRow row;
  final VoidCallback? onOpen;
  final Widget? handle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = noteRowName(section, row);
    final viewing = onOpen == null;
    final detail = viewing
        ? noteFilledLines(section, row).join('\n')
        : noteRowDetail(section, row);
    final tel = section == NoteSection.emergency
        ? noteTelUri(row.fields['phone']?.toString() ?? '')
        : null;
    final muted = scheme.onSurfaceVariant;
    final text = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: TpSpacing.s3,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: viewing || isLargeTextScale(context) ? null : 2,
                    overflow: viewing || isLargeTextScale(context)
                        ? null
                        : TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (row.managedByAi)
                  Padding(
                    key: ValueKey('note-ai-badge-${section.name}-${row.id}'),
                    padding: const EdgeInsets.only(top: TpSpacing.s1),
                    child: const TpTag(label: 'Bot 維護', emphasized: true),
                  ),
                if (row.botSource case final source?)
                  Padding(
                    padding: const EdgeInsets.only(top: TpSpacing.s1),
                    child: Text(
                      botSourceLabel(
                        botName: source.name,
                        at: source.writtenAt,
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
              ],
            ),
          ),
          if (!viewing && tel == null) ...[
            const SizedBox(width: TpSpacing.s2),
            Icon(CupertinoIcons.chevron_forward, size: 16, color: muted),
          ],
        ],
      ),
    );
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: viewing
                ? text
                : Semantics(
                    button: true,
                    child: InkWell(onTap: onOpen, child: text),
                  ),
          ),
        ),
        if (tel != null)
          IconButton(
            key: ValueKey('note-call-${row.id}'),
            tooltip: '撥打 $name',
            icon: const Icon(CupertinoIcons.phone_fill, size: 20),
            color: scheme.error,
            onPressed: () => unawaited(openNoteLink(context, tel)),
          ),
        ?handle,
        if (tel != null || handle != null) const SizedBox(width: TpSpacing.s1),
      ],
    );
  }
}
