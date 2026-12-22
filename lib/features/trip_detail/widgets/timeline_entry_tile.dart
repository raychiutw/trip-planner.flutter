import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../models/entry.dart';
import '../../../models/poi_type.dart';
import '../../../theme/tokens.dart';
import 'entry_duration.dart';
import 'note_link_text.dart';
import '../../../models/display_format.dart';

const double kTimelineRailWidth = 32;

/// 序號圓點的基準直徑,隨 Dynamic Type 等比放大。
const double _kTimelineDotSize = 22;

double _timelineDotSize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_kTimelineDotSize);

/// rail 欄寬:一般字級維持 [kTimelineRailWidth],圓點放大後再留 4 的邊距。
double timelineRailWidth(BuildContext context) =>
    math.max(kTimelineRailWidth, _timelineDotSize(context) + 4);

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
  final Widget? trailing;
  final Widget? mapLinks;
  final Widget? expandedChild;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categoryLabel =
        poiCategoryLabel(entry.master?.category) ??
        kPoiTypeLabels[entry.master?.type];
    final timeLabel = _timeLabel(entry);
    final semanticsLabel = [
      entry.title,
      timeLabel,
      categoryLabel ?? '停留點',
    ].join('，');
    final details = _details(entry);
    // 展開區裝的是「這個停留點的細節」—— 七個欄位與備選景點。兩者都沒有時展開區是
    // 空的,此時不該留下可點但展不開的空殼。
    final expandable =
        onTap != null && (details.isNotEmpty || entry.alternates.isNotEmpty);
    final onExpandTap = expandable ? onTap : null;

    final card = Semantics(
      key: ValueKey('timeline-entry-content-${entry.id}'),
      container: true,
      explicitChildNodes: true,
      label: semanticsLabel,
      hint: expandable ? (expanded ? '點兩下收合停留點細節' : '點兩下展開停留點細節') : null,
      button: expandable,
      expanded: expandable ? expanded : null,
      onTap: onExpandTap,
      onLongPress: onLongPress,
      child: InkWell(
        excludeFromSemantics: true,
        onTap: onExpandTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(18),
        child: _EntryCard(
          entry: entry,
          isFocused: isFocused,
          categoryLabel: categoryLabel,
          compact: compact,
          timeLabel: timeLabel,
          trailing: trailing,
          mapLinks: mapLinks,
        ),
      ),
    );

    final expansionChildren = <Widget>[
      if (expanded && details.isNotEmpty)
        _EntryDetailsPanel(entryId: entry.id, details: details),
      ?expandedChild,
    ];

    return KeyedSubtree(
      key: ValueKey('timeline-entry-d1-${entry.id}'),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TimelineRail(
                  entryId: entry.id,
                  number: number,
                  isFirst: isFirst,
                  color: theme.colorScheme.onPrimaryContainer,
                  lineColor: theme.colorScheme.primaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(child: card),
              ],
            ),
          ),
          SizedBox(
            height: TpSpacing.s3,
            child: Row(
              children: [
                SizedBox(
                  width: timelineRailWidth(context),
                  child: Center(
                    child: Container(
                      key: ValueKey('entry-rail-gap-${entry.id}'),
                      width: 2,
                      color: theme.colorScheme.primaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
          AnimatedSize(
            duration: TpMotion.resolve(context, TpMotion.normal),
            curve: TpMotion.appleEase,
            alignment: Alignment.topCenter,
            child: expansionChildren.isEmpty
                ? const SizedBox.shrink()
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: timelineRailWidth(context),
                          child: Center(
                            child: Container(
                              width: 2,
                              color: theme.colorScheme.primaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(
                              bottom: TpSpacing.s3,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: TpSpacing.s2,
                              children: expansionChildren,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

String _timeLabel(TimelineEntry entry) {
  final start = _resolvedStartTime(entry);
  final end = _resolvedEndTime(entry);
  if (start.isEmpty && end.isEmpty) return '未設定時間';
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
    return ExcludeSemantics(
      child: SizedBox(
        width: timelineRailWidth(context),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: isFirst ? 0.5 : 1,
                  child: Container(
                    key: ValueKey('entry-rail-line-$entryId'),
                    width: 2,
                    color: lineColor,
                  ),
                ),
              ),
            ),
            Container(
              key: ValueKey('entry-dot-$entryId'),
              width: _timelineDotSize(context),
              height: _timelineDotSize(context),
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
          ],
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.isFocused,
    required this.categoryLabel,
    required this.compact,
    required this.timeLabel,
    this.trailing,
    this.mapLinks,
  });

  final TimelineEntry entry;
  final bool isFocused;
  final String? categoryLabel;
  final bool compact;
  final String timeLabel;
  final Widget? trailing;
  final Widget? mapLinks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final master = entry.master;
    final muted = theme.colorScheme.onSurfaceVariant;
    final duration = formatEntryDuration(
      _resolvedStartTime(entry),
      _resolvedEndTime(entry),
    );
    final accessibilityText = MediaQuery.textScalerOf(context).scale(1) >= 2;

    return Container(
      key: ValueKey('entry-card-${entry.id}'),
      width: double.infinity,
      padding: compact
          ? const EdgeInsets.symmetric(
              horizontal: TpSpacing.s4,
              vertical: TpSpacing.s2,
            )
          : const EdgeInsets.all(TpSpacing.s4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isFocused
              ? theme.colorScheme.tintFill
              : theme.colorScheme.outlineVariant,
          width: isFocused ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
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
          if (!compact) ...[
            const SizedBox(height: TpSpacing.s1),
            Column(
              key: ValueKey('entry-meta-${entry.id}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: TpSpacing.s2,
                  runSpacing: TpSpacing.s1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // 時間是純顯示:不是 chip、不是按鈕。點它與點卡片其他地方
                    // 一樣會展開 —— 整張卡片行為一致,不留死區(使用者拍板)。
                    KeyedSubtree(
                      key: ValueKey('entry-time-${entry.id}'),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!accessibilityText) ...[
                            Icon(CupertinoIcons.clock, size: 14, color: muted),
                            const SizedBox(width: 4),
                          ],
                          // 定版版面要求完整起訖時間維持一行。先拿掉裝飾性圖示,
                          // 只有無障礙字級真的撐破卡片寬度時才等比縮小。
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                timeLabel,
                                maxLines: 1,
                                softWrap: false,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (duration != null)
                      Text(
                        duration,
                        key: ValueKey('entry-duration-${entry.id}'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                if (categoryLabel != null || master?.rating != null) ...[
                  const SizedBox(height: TpSpacing.s1),
                  Wrap(
                    spacing: TpSpacing.s2,
                    runSpacing: TpSpacing.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (categoryLabel != null)
                        Text(
                          categoryLabel!,
                          key: ValueKey('entry-category-${entry.id}'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      if (master?.rating != null)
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
                            Text(
                              master!.rating!.toStringAsFixed(1),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
            if (mapLinks != null) ...[
              const SizedBox(height: TpSpacing.s1),
              mapLinks!,
            ],
          ],
        ],
      ),
    );
  }
}

/// 展開區裡的七個欄位。與備選景點並排在同一個展開區,因此沿用同一套卡片樣式。
class _EntryDetailsPanel extends StatelessWidget {
  const _EntryDetailsPanel({required this.entryId, required this.details});

  final int entryId;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(TpSpacing.s4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: NoteLinkText(
        details.join('\n'),
        key: ValueKey('entry-details-$entryId'),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

List<String> _details(TimelineEntry entry) {
  final master = entry.master;
  final values = [
    entry.description,
    master?.description,
    entry.note == null ? null : '備註：${entry.note}',
    master?.note == null ? null : '備註：${master?.note}',
    master?.price,
    master?.hours,
    master?.reservation,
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
