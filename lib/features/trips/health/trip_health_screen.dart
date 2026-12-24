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
import '../../../models/trip.dart';
import '../../../models/trip_health.dart';
import '../../../models/trip_poi_health.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_settings_group.dart';
import '../../../ui/tp_state_view.dart';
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
        repository.fetchPoiHealth(tripId),
      ]);
      if (!_isCurrent(generation, tripId)) return;
      setState(() {
        _trip = results[0] as Trip;
        _days = results[1] as List<TripDay>;
        _report = results[2] as TripHealthReport?;
        _poiHealth = results[3] as TripPoiHealthReport;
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
    final canAskBot = role != 'viewer';
    final askBot = AskYourBotCard(
      command: '幫我健檢『$tripTitle』',
      description: '把這句話貼給你的 Bot，它會讀取行程、檢查時間衝突、距離與餐飲空窗，再把報告寫回這裡。',
    );
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.detail,
        title: const Text('行程健檢'),
        actions: [
          TpToolbarIconButton(
            key: const ValueKey('trip-health-refresh-button'),
            tooltip: '重新整理',
            onPressed: _loading ? null : _load,
            icon: CupertinoIcons.refresh,
          ),
        ],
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
                          _Header(title: tripTitle, report: report),
                          const SizedBox(height: TpSpacing.s5),
                          if (_error != null) ...[
                            TpInlineBanner(
                              key: const ValueKey('trip-health-error'),
                              message: _error!,
                            ),
                            const SizedBox(height: TpSpacing.s5),
                          ],
                          if (report != null)
                            _ReportSection(
                              report: report,
                              tripId: widget.tripId,
                              poiAttentionCount:
                                  _poiHealth?.attentionCount ?? 0,
                            )
                          else if (_entryCount > 0)
                            _EmptyReport(canAskBot: canAskBot),
                          if (_entryCount == 0)
                            const TpStateView(
                              key: ValueKey('trip-health-empty-trip'),
                              kind: TpStateKind.empty,
                              title: '此行程尚無停留點',
                              message: '先加入停留點，再請你的 Bot 健檢。',
                            )
                          else ...[
                            if (report == null && canAskBot) ...[
                              askBot,
                              const SizedBox(height: TpSpacing.s6),
                            ],
                            if (_poiHealth case final poiHealth?)
                              _PoiHealthSection(report: poiHealth),
                            if (report != null && canAskBot) askBot,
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

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.report});

  final String title;
  final TripHealthReport? report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = this.report;
    final count = report?.findings.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: TpSpacing.s1),
        Text(
          report == null
              ? '尚未有健檢報告'
              : [
                  botSourceLabel(
                    botName: report.sourceBotName,
                    at:
                        report.generatedAt ??
                        report.completedAt ??
                        report.createdAt,
                  ),
                  if (count > 0) '共 $count 項建議',
                ].join(' · '),
          key: const ValueKey('trip-health-source'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.iconColor,
    this.detail,
  });

  final String title;
  final List<Widget> children;
  final IconData? icon;
  final Color? iconColor;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              0,
              TpSpacing.s4,
              TpSpacing.s2,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: iconColor),
                  const SizedBox(width: TpSpacing.s2),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleSmall),
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          TpGroupedSurface(children: children),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.message,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => TpSettingsRow(
    leading: Icon(icon, color: iconColor),
    title: title,
    subtitle: message,
  );
}

class _PoiHealthSection extends StatelessWidget {
  const _PoiHealthSection({required this.report});

  final TripPoiHealthReport report;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return _Section(
      key: const ValueKey('trip-health-poi-card'),
      title: '景點狀態',
      detail: report.hasIssues
          ? [
              if (report.closed > 0) '已歇業 ${report.closed}',
              if (report.missing > 0) '缺少資料 ${report.missing}',
            ].join(' · ')
          : null,
      children: [
        if (!report.hasIssues)
          _StatusRow(
            icon: CupertinoIcons.checkmark_circle_fill,
            iconColor: colorScheme.primary,
            title: '景點狀態看起來正常',
          )
        else
          for (final item in report.items)
            _StatusRow(
              icon: item.status == TripPoiHealthStatus.closed
                  ? CupertinoIcons.nosign
                  : CupertinoIcons.question_circle,
              iconColor: item.status == TripPoiHealthStatus.closed
                  ? colorScheme.tone(TpTone.caramel).foreground
                  : colorScheme.onSurfaceVariant,
              title: item.poiName,
              message: _poiReasonLabel(item),
            ),
      ],
    );
  }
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

class _ReportSection extends StatelessWidget {
  const _ReportSection({
    required this.report,
    required this.tripId,
    required this.poiAttentionCount,
  });

  final TripHealthReport report;
  final String tripId;
  final int poiAttentionCount;

  @override
  Widget build(BuildContext context) {
    if (report.findings.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: TpSpacing.s6),
        child: TpGroupedSurface(
          children: [
            if (poiAttentionCount > 0)
              _StatusRow(
                key: const ValueKey('trip-health-poi-attention'),
                icon: CupertinoIcons.exclamationmark_circle_fill,
                iconColor: Theme.of(context).colorScheme.primary,
                title: '$poiAttentionCount 個景點要留意',
                message: '行程安排沒有建議，景點狀態列在下方。',
              )
            else
              _StatusRow(
                key: const ValueKey('trip-health-no-issues'),
                icon: CupertinoIcons.checkmark_circle_fill,
                iconColor: Theme.of(context).colorScheme.primary,
                title: '看起來沒有問題',
                message: '沒有找到需要修正的地方。行程安排良好。',
              ),
          ],
        ),
      );
    }
    return Column(
      key: const ValueKey('trip-health-results'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final severity in TripHealthSeverity.values)
          if (report.findings.where((f) => f.severity == severity).toList()
              case final findings when findings.isNotEmpty)
            _Section(
              key: ValueKey('trip-health-group-${severity.name}'),
              icon: _severityIcon(severity),
              iconColor: _severityColor(context, severity),
              title: _severityLabel(severity),
              detail: '${findings.length} 項',
              children: [
                for (final finding in findings)
                  _FindingRow(finding: finding, tripId: tripId),
              ],
            ),
      ],
    );
  }
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({required this.finding, required this.tripId});

  final TripHealthFinding finding;
  final String tripId;

  void _open(BuildContext context, TripHealthActionTarget target) {
    final encodedTripId = Uri.encodeComponent(tripId);
    if (target.entryId case final entryId?) {
      if (AppPaneLayout.forWidth(MediaQuery.sizeOf(context).width) !=
          AppPaneLayout.compact) {
        final router = GoRouter.of(context);
        TpLargeSheetNavigationScope.maybeOf(context)?.onClose();
        router.go(
          tripPaneLocation(tripId, TripPaneTask.edit, entryId: entryId),
        );
        return;
      }
      context.push('/trips/$encodedTripId/entries/$entryId/edit');
      return;
    }
    context.go(
      Uri(
        path: '/trips/$encodedTripId',
        queryParameters: {'day': target.day.toString()},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final target = finding.actionTarget;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        TpSpacing.s4,
        TpSpacing.s4,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (finding.dimension case final dimension?)
                  Text(
                    _dimensionLabel(dimension),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                Text(finding.title, style: theme.textTheme.titleMedium),
                if (finding.description.isNotEmpty) ...[
                  const SizedBox(height: TpSpacing.s1),
                  Text(finding.description, style: secondary),
                ],
                if (finding.suggestion case final suggestion?) ...[
                  const SizedBox(height: TpSpacing.s2),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '建議：',
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: suggestion),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                if (target != null) ...[
                  const SizedBox(height: TpSpacing.s2),
                  Text(
                    _entryTargetLabel(target),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (target != null) ...[
            const SizedBox(width: TpSpacing.s2),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    return MergeSemantics(
      child: target == null
          ? row
          : Semantics(
              button: true,
              child: InkWell(onTap: () => _open(context, target), child: row),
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

Color _severityColor(BuildContext context, TripHealthSeverity severity) {
  final scheme = Theme.of(context).colorScheme;
  return switch (severity) {
    TripHealthSeverity.high => scheme.tone(TpTone.cocoa).foreground,
    TripHealthSeverity.medium => scheme.tone(TpTone.caramel).foreground,
    TripHealthSeverity.low => scheme.onSurfaceVariant,
  };
}

IconData _severityIcon(TripHealthSeverity severity) => switch (severity) {
  TripHealthSeverity.high => CupertinoIcons.exclamationmark_triangle_fill,
  TripHealthSeverity.medium => CupertinoIcons.exclamationmark_circle_fill,
  TripHealthSeverity.low => CupertinoIcons.info_circle_fill,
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

String _entryTargetLabel(TripHealthActionTarget target) =>
    target.entryId != null ? '前往停留點' : '前往第 ${target.day} 天';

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
