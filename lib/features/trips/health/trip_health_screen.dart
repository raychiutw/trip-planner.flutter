/// Trip health-check screen.
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/trip_pane_link.dart';
import '../../../app/right_pane.dart';
import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/error_message.dart';
import '../../../models/day.dart';
import '../../../models/display_format.dart';
import '../../../models/trip.dart';
import '../../../models/trip_health.dart';
import '../../../models/trip_poi_health.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_brand_hero.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_settings_group.dart';
import '../../../ui/tp_state_view.dart';
import '../../../ui/tp_tag.dart';
import '../../bot/ask_your_bot_card.dart';
import '../../bot/bot_source_label.dart';
import '../../../app/my_trips.dart';

/// Shows the latest health report written by the user's Bot.
class TripHealthScreen extends ConsumerStatefulWidget {
  const TripHealthScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripHealthScreen> createState() => _TripHealthScreenState();
}

class _TripHealthScreenState extends ConsumerState<TripHealthScreen> {
  bool _loading = true;
  String? _error;
  Trip? _trip;
  List<TripDay> _days = const [];
  TripHealthReport? _report;
  TripPoiHealthReport? _poiHealth;
  TripHealthSeverity? _only;
  var _generation = 0;

  int get _entryCount =>
      _days.fold<int>(0, (count, day) => count + day.timeline.length);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  @override
  void didUpdateWidget(covariant TripHealthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      _trip = null;
      _days = const [];
      _report = null;
      _poiHealth = null;
      _only = null;
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    final tripId = widget.tripId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repository = ref.read(tripRepositoryProvider);
      final results = await Future.wait<Object?>([
        repository.fetchTrip(tripId),
        repository.fetchDays(tripId),
        repository.fetchHealthReport(tripId),
        repository
            .fetchPoiHealth(tripId)
            .then<TripPoiHealthReport?>(
              (report) => report,
              onError: (Object _) => null,
            ),
      ]);
      if (!_isCurrent(generation, tripId)) return;
      setState(() {
        _trip = results[0] as Trip;
        _days = results[1] as List<TripDay>;
        _report = results[2] as TripHealthReport?;
        _poiHealth = results[3] as TripPoiHealthReport?;
      });
    } on Exception catch (error) {
      if (!_isCurrent(generation, tripId)) return;
      setState(() => _error = _healthErrorMessage(error, '載入健檢資料失敗，請稍後重試'));
    } finally {
      if (_isCurrent(generation, tripId)) {
        setState(() => _loading = false);
      }
    }
  }

  bool _isCurrent(int generation, String tripId) =>
      mounted && generation == _generation && widget.tripId == tripId;

  String _summary(TripHealthReport report) => [
    botCheckedLabel(
      botName: report.sourceBotName,
      at: report.generatedAt ?? report.completedAt ?? report.createdAt,
    ),
    '${_days.length} 天、$_entryCount 個停留點',
  ].join(' · ');

  void _open(TripHealthActionTarget target, bool canEdit) {
    final entryId = target.entryId;
    if (entryId != null && canEdit) {
      if (AppPaneLayout.forWidth(MediaQuery.sizeOf(context).width) !=
          AppPaneLayout.compact) {
        final router = GoRouter.of(context);
        TpLargeSheetNavigationScope.maybeOf(context)?.onClose();
        router.go(
          tripPaneLocation(widget.tripId, TripPaneTask.edit, entryId: entryId),
        );
        return;
      }
      context.push(
        '/trips/${Uri.encodeComponent(widget.tripId)}/entries/$entryId/edit',
      );
      return;
    }
    final hasEntry = _days.any(
      (day) => day.timeline.any((entry) => entry.id == entryId),
    );
    context.go(
      Uri(
        path: '/trips/${Uri.encodeComponent(widget.tripId)}',
        queryParameters: switch (target.day) {
          _ when hasEntry => {'entry': '$entryId'},
          final day? => {'day': '$day'},
          null => null,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripTitle = _trip?.title ?? _trip?.name ?? '行程';
    final report = _report?.status == TripHealthStatus.completed
        ? _report
        : null;
    final role = ref
        .watch(myTripsProvider)
        .value
        ?.where((trip) => trip.tripId == widget.tripId)
        .firstOrNull
        ?.role;
    final canEdit = role != null && role != 'viewer';
    final askBot = AskYourBotCard(
      command: '幫我健檢『$tripTitle』',
      description: '把這句話貼給你的 Bot，它會讀取行程、檢查時間衝突、距離與餐飲空窗，再把報告寫回這裡。',
    );
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('行程健檢'),
      ).withSidebarButton(),
      body: SafeArea(
        child: _loading && _trip == null
            ? Semantics(
                key: ValueKey('trip-health-loading-live'),
                liveRegion: true,
                label: '正在載入健檢資料',
                child: const ExcludeSemantics(
                  child: AppListLoadingSkeleton(
                    key: ValueKey('trip-health-loading'),
                  ),
                ),
              )
            : _trip == null
            ? _ErrorState(message: _error ?? '載入健檢資料失敗，請稍後重試', onRetry: _load)
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s4,
                    TpSpacing.s8,
                  ),
                  children: [
                    AppAdaptiveContent(
                      maxWidth: AppContentWidth.form,
                      contentKey: const ValueKey('trip-health-content'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_loading) ...[
                            Semantics(
                              key: const ValueKey('trip-health-refreshing'),
                              liveRegion: true,
                              label: '正在更新健檢資料',
                              child: const TpProgressBar(semanticLabel: null),
                            ),
                            const SizedBox(height: TpSpacing.s3),
                          ],
                          if (_error != null) ...[
                            TpInlineBanner(
                              key: const ValueKey('trip-health-error'),
                              message: _error!,
                              action: TpButton(
                                key: const ValueKey('trip-health-retry'),
                                label: '重試',
                                onPressed: _loading ? null : _load,
                                size: TpButtonSize.inline,
                                role: TpButtonRole.secondary,
                              ),
                            ),
                            const SizedBox(height: TpSpacing.s5),
                          ],
                          if (report != null)
                            if (report.findings.isEmpty)
                              _NoFindings(
                                summary: _summary(report),
                                poiHealth: _poiHealth,
                              )
                            else
                              _Findings(
                                report: report,
                                summary: _summary(report),
                                only: _only,
                                onOnlyChanged: (severity) =>
                                    setState(() => _only = severity),
                                onOpen: (target) => _open(target, canEdit),
                              )
                          else if (_entryCount > 0) ...[
                            _EmptyReport(canAskBot: canEdit),
                            if (_poiHealth case final poiHealth?
                                when poiHealth.hasIssues)
                              Center(child: _PoiCounts(report: poiHealth)),
                            const SizedBox(height: TpSpacing.s6),
                          ],
                          if (_entryCount == 0 && report == null)
                            const TpStateView(
                              key: ValueKey('trip-health-empty-trip'),
                              kind: TpStateKind.empty,
                              title: '此行程尚無停留點',
                              message: '先加入停留點，再請你的 Bot 健檢。',
                            )
                          else ...[
                            if (report == null && canEdit) ...[
                              askBot,
                              const SizedBox(height: TpSpacing.s6),
                            ],
                            if (_poiHealth == null)
                              _PoiHealthError(onRetry: _loading ? null : _load),
                            if (_poiHealth case final poiHealth?
                                when _entryCount > 0 || poiHealth.hasIssues)
                              _PoiHealthSection(
                                report: poiHealth,
                                days: _days,
                                onOpen: (target) => _open(target, canEdit),
                              ),
                            if (report != null && canEdit) askBot,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Findings extends StatelessWidget {
  const _Findings({
    required this.report,
    required this.summary,
    required this.only,
    required this.onOnlyChanged,
    required this.onOpen,
  });

  final TripHealthReport report;
  final String summary;
  final TripHealthSeverity? only;
  final ValueChanged<TripHealthSeverity?> onOnlyChanged;
  final ValueChanged<TripHealthActionTarget> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = {
      for (final severity in TripHealthSeverity.values)
        severity: report.findings.where((f) => f.severity == severity).toList(),
    };
    final shown = (groups[only]?.isNotEmpty ?? false) ? only : null;
    final tiles = [
      for (final MapEntry(key: severity, value: findings) in groups.entries)
        _SeverityTile(
          key: ValueKey('trip-health-tile-${severity.name}'),
          severity: severity,
          count: findings.length,
          selected: shown == severity,
          onTap: findings.isEmpty
              ? null
              : () => onOnlyChanged(shown == severity ? null : severity),
        ),
    ];
    return Column(
      key: const ValueKey('trip-health-results'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  '${report.findings.length} 件事可以調整',
                  style: theme.textTheme.displaySmall,
                ),
              ),
              Text(
                summary,
                key: const ValueKey('trip-health-source'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: TpSpacing.s4),
        if (isLargeTextScale(context))
          Column(spacing: 10, children: tiles)
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [for (final tile in tiles) Expanded(child: tile)],
            ),
          ),
        const SizedBox(height: TpSpacing.s6),
        for (final MapEntry(key: severity, value: findings) in groups.entries)
          if (findings.isNotEmpty && (shown == null || shown == severity))
            _Section(
              key: ValueKey('trip-health-group-${severity.name}'),
              title: _severityLabel(severity),
              titleStyle: theme.textTheme.headlineSmall?.copyWith(
                color: _severityColors(context, severity).foreground,
              ),
              detail: _severityNote(severity),
              separatorIndent: _FindingRow.textIndent,
              children: [
                for (final finding in findings)
                  _FindingRow(finding: finding, onOpen: onOpen),
              ],
            ),
      ],
    );
  }
}

class _SeverityTile extends StatelessWidget {
  const _SeverityTile({
    super.key,
    required this.severity,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final TripHealthSeverity severity;
  final int count;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = _severityColors(context, severity);
    final label = _severityLabel(severity);
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: '$label，$count 件',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.fill : colors.container,
        borderRadius: BorderRadius.circular(TpRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: TpSpacing.s2,
              children: [
                Row(
                  children: [
                    _SeverityIcon(severity: severity, inverted: selected),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          '$count',
                          style: theme.textTheme.displaySmall?.copyWith(
                            color: selected
                                ? colors.onFill
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: selected ? colors.onFill : colors.foreground,
                    fontWeight: FontWeight.w600,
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

class _SeverityIcon extends StatelessWidget {
  const _SeverityIcon({required this.severity, this.inverted = false});

  static const size = 32.0;

  final TripHealthSeverity severity;
  final bool inverted;

  Widget _mark(double height, Color color) => Container(
    width: 3.5,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(TpRadius.pill),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = _severityColors(context, severity);
    final color = inverted ? colors.fill : colors.onFill;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: inverted ? colors.onFill : colors.fill,
        shape: BoxShape.circle,
      ),
      child: switch (severity) {
        TripHealthSeverity.high => Icon(
          CupertinoIcons.exclamationmark_triangle,
          size: 19,
          color: color,
        ),
        TripHealthSeverity.medium => Icon(
          CupertinoIcons.exclamationmark,
          size: 19,
          color: color,
        ),
        TripHealthSeverity.low => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 2,
          children: [_mark(3.5, color), _mark(9, color)],
        ),
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    super.key,
    required this.title,
    required this.children,
    this.titleStyle,
    this.detail,
    this.separatorIndent = TpSpacing.s4,
  });

  final String title;
  final List<Widget> children;
  final TextStyle? titleStyle;
  final String? detail;
  final double separatorIndent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              titleStyle == null ? TpSpacing.s4 : TpSpacing.s2,
              0,
              TpSpacing.s4,
              TpSpacing.s2,
            ),
            child: Wrap(
              spacing: TpSpacing.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: titleStyle ?? theme.textTheme.titleSmall,
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          TpGroupedSurface(
            separatorIndent: separatorIndent,
            children: children,
          ),
        ],
      ),
    );
  }
}

class _PoiCounts extends StatelessWidget {
  const _PoiCounts({required this.report});

  final TripPoiHealthReport report;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('trip-health-poi-counts'),
    spacing: TpSpacing.s2,
    runSpacing: TpSpacing.s2,
    children: [
      if (report.closed > 0) TpTag(label: '已歇業 ${report.closed}'),
      if (report.missing > 0) TpTag(label: '缺少資料 ${report.missing}'),
    ],
  );
}

class _PoiHealthError extends StatelessWidget {
  const _PoiHealthError({required this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: TpSpacing.s6),
    child: TpInlineBanner(
      key: const ValueKey('trip-health-poi-error'),
      message: '無法讀取景點狀態；請稍後再試。',
      action: TpButton(
        key: const ValueKey('trip-health-poi-retry'),
        label: '重試讀取景點狀態',
        onPressed: onRetry,
        size: TpButtonSize.inline,
        role: TpButtonRole.secondary,
      ),
    ),
  );
}

class _PoiHealthSection extends StatelessWidget {
  const _PoiHealthSection({
    required this.report,
    required this.days,
    required this.onOpen,
  });

  final TripPoiHealthReport report;
  final List<TripDay> days;
  final ValueChanged<TripHealthActionTarget> onOpen;

  VoidCallback _openStop(TripPoiStop stop) =>
      () => onOpen(
        TripHealthActionTarget(day: stop.dayNum, entryId: stop.entryId),
      );

  List<Widget> _rows(BuildContext context, TripPoiHealthItem item) {
    final stops = tripPoiStops(days, item.poiId);
    final only = stops.length == 1 ? stops.single : null;
    final reason = _poiReasonLabel(item);
    final closed = item.status == TripPoiHealthStatus.closed;
    final tag = TpTag(
      label: closed ? '已歇業' : '缺少資料',
      tone: closed ? TpTone.caramel : null,
    );
    final large = isLargeTextScale(context);
    final detail = [?only?.label, ?reason].join(' · ');
    return [
      TpSettingsRow(
        key: ValueKey('trip-health-poi-${item.poiId}'),
        title: item.poiName,
        subtitle: detail.isEmpty ? null : detail,
        tags: [if (large) tag],
        trailing: large
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: TpSpacing.s2,
                children: [tag, if (only != null) const _Chevron()],
              ),
        onTap: only == null ? null : _openStop(only),
      ),
      if (only == null)
        for (final stop in stops)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: TpSpacing.s4),
            child: TpSettingsRow(
              key: ValueKey('trip-health-poi-${item.poiId}-${stop.entryId}'),
              title: stop.label,
              onTap: _openStop(stop),
            ),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => _Section(
    key: const ValueKey('trip-health-poi-card'),
    title: '景點狀態',
    children: [
      if (!report.hasIssues)
        const TpSettingsRow(title: '景點狀態看起來正常', trailing: _Checkmark())
      else
        for (final item in report.items) ..._rows(context, item),
    ],
  );
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.chevron_forward,
    size: 16,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

class _Checkmark extends StatelessWidget {
  const _Checkmark();

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.checkmark,
    size: 20,
    color: Theme.of(context).colorScheme.primary,
    semanticLabel: '沒有問題',
  );
}

class _EmptyReport extends StatelessWidget {
  const _EmptyReport({required this.canAskBot});

  final bool canAskBot;

  @override
  Widget build(BuildContext context) => TpStateView(
    key: const ValueKey('trip-health-empty'),
    kind: TpStateKind.empty,
    title: canAskBot ? '尚未健檢過此行程' : '尚未有健檢報告',
    message: canAskBot ? '請你的 Bot 檢視時間衝突、距離過遠、餐飲空窗與漏排行程，報告會顯示在這裡。' : null,
  );
}

class _NoFindings extends StatelessWidget {
  const _NoFindings({required this.summary, required this.poiHealth});

  final String summary;
  final TripPoiHealthReport? poiHealth;

  @override
  Widget build(BuildContext context) {
    final poiHealth = this.poiHealth;
    final attention = poiHealth?.attentionCount ?? 0;
    return Column(
      key: const ValueKey('trip-health-no-findings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpBrandHero(
          eyebrow: '檢查結果',
          eyebrowIcon: CupertinoIcons.waveform_path_ecg,
          title: switch (poiHealth) {
            null => '行程安排沒有建議',
            _ when attention > 0 => '$attention 個景點要留意',
            _ => '看起來沒有問題',
          },
          subtitle: summary,
          action: poiHealth != null && attention > 0
              ? _PoiCounts(report: poiHealth)
              : null,
        ),
        const SizedBox(height: TpSpacing.s6),
        _Section(
          key: const ValueKey('trip-health-clean'),
          title: '五個面向',
          children: [
            for (final dimension in TripHealthDimension.values)
              TpSettingsRow(
                title: _dimensionLabel(dimension),
                trailing: const _Checkmark(),
              ),
          ],
        ),
      ],
    );
  }
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({required this.finding, required this.onOpen});

  static const textIndent = TpSpacing.s4 + _SeverityIcon.size + TpSpacing.s3;

  final TripHealthFinding finding;
  final ValueChanged<TripHealthActionTarget> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final target = finding.actionTarget;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final meta = [
      if (target?.day case final day?) dayLabel(day),
      if (finding.dimension case final dimension?) _dimensionLabel(dimension),
    ].join(' · ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s4,
        vertical: 14,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: _SeverityIcon(severity: finding.severity),
                ),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(finding.title, style: theme.textTheme.titleMedium),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (finding.description.isNotEmpty)
                        Text(finding.description, style: secondary),
                      if (finding.suggestion case final suggestion?)
                        Padding(
                          padding: const EdgeInsets.only(top: TpSpacing.s1),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '建議  ',
                                  style: TextStyle(
                                    color: _severityColors(
                                      context,
                                      finding.severity,
                                    ).foreground,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextSpan(text: suggestion),
                              ],
                            ),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (target != null)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: TpSpacing.s2),
              child: _Chevron(),
            ),
        ],
      ),
    );
    if (target == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: _targetLabel(target),
        child: InkWell(onTap: () => onOpen(target), child: row),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('trip-health-load-error'),
    liveRegion: true,
    container: true,
    child: TpStateView(
      kind: TpStateKind.error,
      title: message,
      actionLabel: '重試',
      onAction: onRetry,
    ),
  );
}

TpToneColors _severityColors(
  BuildContext context,
  TripHealthSeverity severity,
) {
  final scheme = Theme.of(context).colorScheme;
  return switch (severity) {
    TripHealthSeverity.high => scheme.alertTone,
    TripHealthSeverity.medium => scheme.cautionTone,
    TripHealthSeverity.low => scheme.calmTone,
  };
}

String _severityNote(TripHealthSeverity severity) => switch (severity) {
  TripHealthSeverity.high => '會影響行程能不能成行',
  TripHealthSeverity.medium => '體驗會打折，建議調整',
  TripHealthSeverity.low => '有空再看',
};

String _severityLabel(TripHealthSeverity severity) => switch (severity) {
  TripHealthSeverity.high => '高優先',
  TripHealthSeverity.medium => '中等',
  TripHealthSeverity.low => '低',
};

String _dimensionLabel(TripHealthDimension dimension) => switch (dimension) {
  TripHealthDimension.timing => '時間',
  TripHealthDimension.distance => '移動',
  TripHealthDimension.meals => '餐飲',
  TripHealthDimension.sights => '景點',
  TripHealthDimension.hotel => '住宿',
};

String _targetLabel(TripHealthActionTarget target) =>
    target.entryId != null ? '前往停留點' : '前往 ${dayLabel(target.day!)}';

String _healthErrorMessage(Object error, String fallback) {
  if (error is ApiError) {
    if (hasCjk(error.message)) return error.message;
    if (error.code == 'TRIP_EMPTY') return '此行程尚無停留點，請先加入停留點再執行健檢';
    return fallback;
  }
  return fallback;
}

/// 後端的 reason 可能是代碼（如 `CLOSED_PERMANENTLY`）；已含中文的原樣顯示，
/// 已知代碼轉人話，其餘不外洩原始字串。
String? _poiReasonLabel(TripPoiHealthItem item) {
  final reason = item.reason;
  if (reason == null || reason.trim().isEmpty) return null;
  if (hasCjk(reason)) return reason;
  return switch (reason.toUpperCase()) {
    'CLOSED_PERMANENTLY' => '已永久歇業',
    'CLOSED_TEMPORARILY' => '暫時歇業',
    'NO_HOURS_DATA' || 'MISSING_HOURS' => '缺少營業資料',
    _ => item.status == TripPoiHealthStatus.closed ? '店家可能已歇業' : '店家資料不完整',
  };
}
