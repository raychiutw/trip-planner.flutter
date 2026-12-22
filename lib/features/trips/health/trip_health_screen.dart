/// Trip health-check screen.
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../../../ui/tp_tag.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_app_bar.dart';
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
      ),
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
                          _Header(
                            title: tripTitle,
                            entryCount: _entryCount,
                            report: report,
                          ),
                          const SizedBox(height: TpSpacing.s4),
                          if (_error != null) ...[
                            _InlineError(message: _error!),
                            const SizedBox(height: TpSpacing.s4),
                          ],
                          if (_entryCount == 0) ...[
                            const _EmptyTripGuard(),
                            const SizedBox(height: TpSpacing.s4),
                          ],
                          if (canAskBot) ...[
                            AskYourBotCard(
                              command: '幫我健檢『$tripTitle』',
                              description:
                                  '把這句話貼給你的 Bot，它會讀取行程、檢查時間衝突、距離與餐飲空窗，再把報告寫回這裡。',
                            ),
                            const SizedBox(height: TpSpacing.s4),
                          ],
                          if (_poiHealth != null)
                            _PoiHealthCard(report: _poiHealth!),
                          const SizedBox(height: TpSpacing.s4),
                          _ReportSection(
                            report: report,
                            tripId: widget.tripId,
                            canAskBot: canAskBot,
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
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.entryCount,
    required this.report,
  });

  final String title;
  final int entryCount;
  final TripHealthReport? report;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: textTheme.headlineSmall),
        const SizedBox(height: TpSpacing.s2),
        Wrap(
          spacing: TpSpacing.s2,
          runSpacing: TpSpacing.s2,
          children: [
            TpTag(label: report == null ? '尚未健檢' : '已有報告'),
            TpTag(label: '$entryCount 個停留點'),
          ],
        ),
        if (report case final report?) ...[
          const SizedBox(height: TpSpacing.s2),
          Text(
            botSourceLabel(
              botName: report.sourceBotName,
              at: report.generatedAt ?? report.completedAt ?? report.createdAt,
            ),
            key: const ValueKey('trip-health-source'),
            style: textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _PoiHealthCard extends StatelessWidget {
  const _PoiHealthCard({required this.report});

  final TripPoiHealthReport report;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('trip-health-poi-card'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(CupertinoIcons.location, color: colorScheme.primary),
                const SizedBox(width: TpSpacing.s2),
                Text('景點狀態', style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: TpSpacing.s3),
            if (!report.hasIssues)
              const Text('景點狀態看起來正常。')
            else ...[
              Text('已歇業 ${report.closed} · 缺少資料 ${report.missing}'),
              const SizedBox(height: TpSpacing.s3),
              for (final item in report.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: TpSpacing.s2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        item.status == TripPoiHealthStatus.closed
                            ? CupertinoIcons.nosign
                            : CupertinoIcons.question_circle,
                        size: 18,
                        color: colorScheme.error,
                      ),
                      const SizedBox(width: TpSpacing.s2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.poiName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_poiReasonLabel(item) case final reason?)
                              Text(
                                reason,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReportSection extends StatelessWidget {
  const _ReportSection({
    required this.report,
    required this.tripId,
    required this.canAskBot,
  });

  final TripHealthReport? report;
  final String tripId;
  final bool canAskBot;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    if (report == null) return _EmptyReport(canAskBot: canAskBot);
    return report.findings.isEmpty
        ? const _NoIssuesReport()
        : _FindingsList(report: report, tripId: tripId);
  }
}

class _EmptyReport extends StatelessWidget {
  const _EmptyReport({required this.canAskBot});

  final bool canAskBot;

  @override
  Widget build(BuildContext context) {
    if (!canAskBot) {
      return const _StatePanel(
        key: ValueKey('trip-health-empty'),
        icon: CupertinoIcons.doc_text_search,
        title: '尚未有健檢報告',
      );
    }
    return const _StatePanel(
      key: ValueKey('trip-health-empty'),
      icon: CupertinoIcons.doc_text_search,
      title: '尚未健檢過此行程',
      message: '請你的 Bot 檢視時間衝突、距離過遠、餐飲空窗與漏排行程，報告會顯示在這裡。',
    );
  }
}

class _NoIssuesReport extends StatelessWidget {
  const _NoIssuesReport();

  @override
  Widget build(BuildContext context) {
    return const _StatePanel(
      key: ValueKey('trip-health-no-issues'),
      icon: CupertinoIcons.check_mark_circled,
      title: '看起來沒有問題',
      message: '沒有找到需要修正的地方。行程安排良好。',
    );
  }
}

class _FindingsList extends StatelessWidget {
  const _FindingsList({required this.report, required this.tripId});

  final TripHealthReport report;
  final String tripId;

  @override
  Widget build(BuildContext context) {
    final findings = [...report.findings]
      ..sort((a, b) => _severityRank(a.severity) - _severityRank(b.severity));
    return Column(
      key: const ValueKey('trip-health-results'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('健檢建議', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: TpSpacing.s3),
        for (final finding in findings) ...[
          _FindingCard(finding: finding, tripId: tripId),
          const SizedBox(height: TpSpacing.s3),
        ],
      ],
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding, required this.tripId});

  final TripHealthFinding finding;
  final String tripId;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final target = finding.actionTarget;
    // 外層 Column 是 crossAxisAlignment.start，Card 會依內容縮寬；撐滿才讓每張卡同寬。
    return SizedBox(
      width: double.infinity,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TpRadius.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: TpSpacing.s2,
                runSpacing: TpSpacing.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _SeverityChip(severity: finding.severity),
                  if (finding.dimension != null)
                    TpTag(label: _dimensionLabel(finding.dimension!)),
                ],
              ),
              const SizedBox(height: TpSpacing.s2),
              Text(
                finding.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: TpSpacing.s2),
              Text(finding.description),
              if (finding.suggestion != null) ...[
                const SizedBox(height: TpSpacing.s3),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TpSpacing.s3),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(TpRadius.md),
                  ),
                  child: Text('建議：${finding.suggestion}'),
                ),
              ],
              if (target?.entryId != null || target?.day != null) ...[
                const SizedBox(height: TpSpacing.s3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final entryId = target?.entryId;
                      if (entryId != null) {
                        final encodedTripId = Uri.encodeComponent(tripId);
                        context.push(
                          '/trips/$encodedTripId/entries/$entryId/edit',
                        );
                        return;
                      }
                      final day = target?.day;
                      final encodedTripId = Uri.encodeComponent(tripId);
                      context.go(
                        Uri(
                          path: '/trips/$encodedTripId',
                          queryParameters: day == null
                              ? null
                              : {'day': day.toString()},
                        ).toString(),
                      );
                    },
                    icon: const Icon(CupertinoIcons.arrow_right),
                    label: Text(_entryTargetLabel(target)),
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

class _SeverityChip extends StatelessWidget {
  const _SeverityChip({required this.severity});

  final TripHealthSeverity severity;

  @override
  Widget build(BuildContext context) => TpTag(
    label: _severityLabel(severity),
    emphasized: severity == TripHealthSeverity.high,
  );
}

class _StatePanel extends StatelessWidget {
  const _StatePanel({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colorScheme.primary),
            const SizedBox(height: TpSpacing.s3),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (message case final message?) ...[
              const SizedBox(height: TpSpacing.s2),
              Text(message),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyTripGuard extends StatelessWidget {
  const _EmptyTripGuard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('trip-health-empty-trip'),
      padding: const EdgeInsets.all(TpSpacing.s4),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Text(
        '此行程尚無停留點，請先加入停留點再執行健檢。',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colorScheme.onErrorContainer),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      key: const ValueKey('trip-health-error'),
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(TpSpacing.s4),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(TpRadius.md),
        ),
        child: Text(
          message,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colorScheme.onErrorContainer),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const ValueKey('trip-health-load-error'),
      liveRegion: true,
      container: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message),
              const SizedBox(height: TpSpacing.s4),
              FilledButton(onPressed: onRetry, child: const Text('重試')),
            ],
          ),
        ),
      ),
    );
  }
}

String _severityLabel(TripHealthSeverity severity) => switch (severity) {
  TripHealthSeverity.high => '高風險',
  TripHealthSeverity.medium => '中風險',
  TripHealthSeverity.low => '低風險',
};

int _severityRank(TripHealthSeverity severity) => switch (severity) {
  TripHealthSeverity.high => 0,
  TripHealthSeverity.medium => 1,
  TripHealthSeverity.low => 2,
};

String _dimensionLabel(TripHealthDimension dimension) => switch (dimension) {
  TripHealthDimension.timing => '時間',
  TripHealthDimension.distance => '距離',
  TripHealthDimension.meals => '餐飲',
  TripHealthDimension.sights => '景點',
  TripHealthDimension.hotel => '住宿',
};

String _entryTargetLabel(TripHealthActionTarget? target) =>
    target?.entryId != null ? '前往停留點' : '前往第 ${target?.day ?? ''} 天';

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
