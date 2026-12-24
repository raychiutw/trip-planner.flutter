import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../models/entry.dart';
import '../../../models/poi_type.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_tag.dart';
import 'entry_duration.dart';
import 'note_link_text.dart';
import '../../../models/display_format.dart';

const _kNoTime = '未設定時間';

const double kTimelineRailWidth = 32;

/// 序號圓點的基準直徑,隨 Dynamic Type 等比放大。
const double _kTimelineDotSize = 22;

double _timelineDotSize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_kTimelineDotSize);

/// rail 欄寬:一般字級維持 [kTimelineRailWidth],圓點放大後再留 4 的邊距。
double timelineRailWidth(BuildContext context) =>
    math.max(kTimelineRailWidth, _timelineDotSize(context) + 4);

/// 卡片內距與外框；序號圓點用同一組數字對齊名稱那一列。
const double _kCardInset = TpSpacing.s1;
const double _kCardBorder = 2;

/// 時間軸上的停留點：左邊是序號與直線，右邊是一張卡片。
///
/// 收合時只有名稱與一行重點；展開的地圖鈕、備註、訂位與備選都在同一張卡片裡。
class TimelineEntryTile extends StatelessWidget {
  const TimelineEntryTile({
    super.key,
    required this.entry,
    required this.number,
    this.isFirst = false,
    this.isFocused = false,
    this.compact = false,
    this.expanded = false,
    this.onTap,
    this.onLongPress,
    this.onEditTime,
    this.timeEditor,
    this.onEditNote,
    this.noteEditor,
    this.trailing,
    this.mapLinks,
    this.expandedChild,
  });

  final TimelineEntry entry;
  final int number;
  final bool isFirst;
  final bool isFocused;
  final bool compact;
  final bool expanded;
  final VoidCallback? onTap;

  /// 長按卡片的入口；畫面接的是 `⋯` 那顆選單的 [TpMoreMenuController]。
  final VoidCallback? onLongPress;

  /// 點時間；null 表示不能編輯，時間只是文字。
  final VoidCallback? onEditTime;

  /// 編輯時間時接在重點那一行下方，不需要先展開卡片。
  final Widget? timeEditor;

  /// 點備註；null 表示不能編輯。
  final VoidCallback? onEditNote;

  /// 編輯備註時取代備註文字。
  final Widget? noteEditor;
  final Widget? trailing;

  /// 展開時才顯示。
  final Widget? mapLinks;
  final Widget? expandedChild;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final railWidth = timelineRailWidth(context);
    return KeyedSubtree(
      key: ValueKey('timeline-entry-d1-${entry.id}'),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: railWidth,
            child: _TimelineRail(
              entryId: entry.id,
              number: number,
              isFirst: isFirst,
              color: scheme.onPrimaryContainer,
              lineColor: scheme.primaryContainer,
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              left: railWidth + 10,
              bottom: TpSpacing.s3,
            ),
            child: _card(context),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    final categoryLabel =
        poiCategoryLabel(entry.master?.category) ??
        kPoiTypeLabels[entry.master?.type];
    final timeLabel = _timeLabel(entry);
    final details = _details(entry);
    final note = entry.master?.note?.trim() ?? '';
    final reservation = entry.master?.reservation?.trim() ?? '';
    final hasNote = note.isNotEmpty || onEditNote != null;
    // 沒有東西可展開時，不留下可點但展不開的空殼。
    final expandable =
        onTap != null &&
        (details.isNotEmpty ||
            hasNote ||
            reservation.isNotEmpty ||
            mapLinks != null ||
            entry.alternates.isNotEmpty);
    final onExpandTap = expandable ? onTap : null;

    final header = Semantics(
      key: ValueKey('timeline-entry-content-${entry.id}'),
      container: true,
      explicitChildNodes: true,
      label: [entry.title, timeLabel, categoryLabel ?? '停留點'].join('，'),
      hint: expandable ? (expanded ? '點兩下收合停留點細節' : '點兩下展開停留點細節') : null,
      button: expandable,
      expanded: expandable ? expanded : null,
      onTap: onExpandTap,
      onLongPress: onLongPress,
      child: InkWell(
        excludeFromSemantics: true,
        onTap: onExpandTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: _EntryHeader(
          entry: entry,
          categoryLabel: categoryLabel,
          compact: compact,
          timeLabel: timeLabel,
          onEditTime: onEditTime,
          trailing: trailing,
        ),
      ),
    );

    final expansion = <Widget>[
      if (details.isNotEmpty)
        NoteLinkText(
          details.join('\n'),
          key: ValueKey('entry-details-${entry.id}'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      if (noteEditor case final editor?)
        editor
      else if (hasNote)
        _EntryNote(entryId: entry.id, note: note, onEdit: onEditNote),
      ?mapLinks,
      if (reservation.isNotEmpty)
        _LabeledText(
          key: ValueKey('entry-reservation-${entry.id}'),
          label: '訂位',
          child: NoteLinkText(reservation, style: theme.textTheme.bodyMedium),
        ),
      ?expandedChild,
    ];

    return Container(
      key: ValueKey('entry-card-${entry.id}'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isFocused ? theme.colorScheme.tintFill : Colors.transparent,
          width: _kCardBorder,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            AnimatedSize(
              duration: TpMotion.resolve(context, TpMotion.normal),
              curve: TpMotion.appleEase,
              alignment: Alignment.topCenter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (timeEditor case final editor?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TpSpacing.s4,
                        0,
                        TpSpacing.s4,
                        TpSpacing.s3,
                      ),
                      child: editor,
                    ),
                  if (expanded && expansion.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TpSpacing.s4,
                        TpSpacing.s1,
                        TpSpacing.s4,
                        TpSpacing.s4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TpSpacing.s3,
                        children: expansion,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _timeLabel(TimelineEntry entry) {
  final start = _resolvedStartTime(entry);
  final end = _resolvedEndTime(entry);
  if (start.isEmpty && end.isEmpty) return _kNoTime;
  return formatTimeRange(start, end);
}

String _resolvedStartTime(TimelineEntry entry) =>
    (entry.startTime ?? entry.time ?? '').trim();

String _resolvedEndTime(TimelineEntry entry) => (entry.endTime ?? '').trim();

class _TimelineRail extends StatelessWidget {
  const _TimelineRail({
    required this.entryId,
    required this.number,
    required this.isFirst,
    required this.color,
    required this.lineColor,
  });

  final int entryId;
  final int number;
  final bool isFirst;
  final Color color;
  final Color lineColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dotSize = _timelineDotSize(context);
    const cardTop = _kCardBorder + _kCardInset;
    final dotCenter = cardTop + math.max(TpSpacing.tapMin, dotSize) / 2;
    Widget line(String key) => Center(
      child: Container(key: ValueKey(key), width: 2, color: lineColor),
    );
    return ExcludeSemantics(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: isFirst ? dotCenter : 0,
            bottom: TpSpacing.s3,
            child: line('entry-rail-line-$entryId'),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: TpSpacing.s3,
            child: line('entry-rail-gap-$entryId'),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: dotCenter - dotSize / 2,
            child: Center(
              child: Container(
                key: ValueKey('entry-dot-$entryId'),
                width: dotSize,
                height: dotSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.tintFill, width: 2),
                ),
                child: Text(
                  '$number',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                    height: 1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 收合時看得到的全部：名稱一列、重點一行。整塊可點開，時間另有自己的動作。
class _EntryHeader extends StatelessWidget {
  const _EntryHeader({
    required this.entry,
    required this.categoryLabel,
    required this.compact,
    required this.timeLabel,
    this.onEditTime,
    this.trailing,
  });

  final TimelineEntry entry;
  final String? categoryLabel;
  final bool compact;
  final String timeLabel;
  final VoidCallback? onEditTime;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final master = entry.master;
    final muted = theme.colorScheme.onSurfaceVariant;
    final duration = formatEntryDuration(
      _resolvedStartTime(entry),
      _resolvedEndTime(entry),
    );
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        TpSpacing.s4,
        _kCardInset,
        trailing == null ? TpSpacing.s4 : TpSpacing.s1,
        compact || onEditTime != null ? _kCardInset : TpSpacing.s3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.title,
                    // 排序模式(compact)維持單行;其餘完整換行,不用省略號吃掉名稱。
                    maxLines: compact ? 1 : null,
                    overflow: compact ? TextOverflow.ellipsis : null,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: TpSpacing.s1),
                  trailing!,
                ],
              ],
            ),
          ),
          if (!compact)
            Wrap(
              key: ValueKey('entry-meta-${entry.id}'),
              spacing: TpSpacing.s2,
              runSpacing: TpSpacing.s1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _EntryTime(
                  key: ValueKey('entry-time-${entry.id}'),
                  label: timeLabel,
                  onEdit: onEditTime,
                ),
                if (categoryLabel != null)
                  TpTag(
                    key: ValueKey('entry-category-${entry.id}'),
                    label: categoryLabel!,
                    tone: TpTone.forPoiType(
                      mapGooglePrimaryTypeToPoiType(
                        master?.type ?? master?.category,
                      ),
                    ),
                  ),
                if (duration != null)
                  Text(
                    duration,
                    key: ValueKey('entry-duration-${entry.id}'),
                    style: secondary,
                  ),
                if (master?.rating case final rating?)
                  Row(
                    key: ValueKey('entry-rating-${entry.id}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.star_fill,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 2),
                      Text(rating.toStringAsFixed(1), style: secondary),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 起訖時間。可以編輯時是 44pt 高的按鈕，不能編輯時只是文字、點它等同點卡片。
class _EntryTime extends StatelessWidget {
  const _EntryTime({super.key, required this.label, this.onEdit});

  final String label;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editable = onEdit != null;
    final shown = editable && label == _kNoTime ? '設定時間' : label;
    // 起訖時間維持一行；只有無障礙字級真的撐破卡片寬度時才等比縮小。
    final text = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        shown,
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: editable ? theme.colorScheme.primary : null,
          decoration: editable ? TextDecoration.underline : null,
          decorationStyle: TextDecorationStyle.dotted,
          decorationColor: theme.colorScheme.primary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    if (!editable) return text;
    return Semantics(
      container: true,
      button: true,
      label: label == _kNoTime ? shown : '$shown，修改時間',
      onTap: onEdit,
      excludeSemantics: true,
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(TpRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: TpSpacing.tapMin,
            minHeight: TpSpacing.tapMin,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: text,
          ),
        ),
      ),
    );
  }
}

class _LabeledText extends StatelessWidget {
  const _LabeledText({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        child,
      ],
    );
  }
}

/// 展開區裡的備註（正選景點的備註）。可以編輯時整塊可點，裡面的網址照常外開。
class _EntryNote extends StatelessWidget {
  const _EntryNote({required this.entryId, required this.note, this.onEdit});

  final int entryId;
  final String note;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Container(
      key: ValueKey('entry-note-$entryId'),
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
      padding: const EdgeInsets.all(TpSpacing.s3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.lg),
      ),
      child: note.isEmpty
          ? Text(
              '加上備註',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          : _LabeledText(
              label: '備註',
              child: NoteLinkText(
                note,
                style: theme.textTheme.bodyMedium,
                onTap: onEdit,
              ),
            ),
    );
    if (onEdit == null) return content;
    return Semantics(
      container: true,
      explicitChildNodes: note.isNotEmpty,
      button: true,
      label: note.isEmpty ? null : '編輯備註',
      onTap: onEdit,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onEdit,
        child: content,
      ),
    );
  }
}

List<String> _details(TimelineEntry entry) {
  final master = entry.master;
  final values = [
    entry.description,
    master?.description,
    entry.note == null || entry.note?.trim() == master?.note?.trim()
        ? null
        : '備註：${entry.note}',
    master?.price,
    master?.hours == null ? null : '營業時間：${master?.hours}',
  ];
  final result = <String>[];
  for (final value in values) {
    final clean = value?.trim();
    if (clean != null && clean.isNotEmpty && !result.contains(clean)) {
      result.add(clean);
    }
  }
  return result;
}
