/// Trip audit log screen.
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/right_pane.dart';
import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/error_message.dart';
import '../../../app/my_trips.dart';
import '../../../models/trip.dart';
import '../../../models/trip_audit.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_inline_banner.dart';
import '../../../ui/tp_state_view.dart';
import '../../../ui/tp_progress_bar.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_sidebar_app_bar.dart';
import '../trip_card.dart';
import 'trip_audit_text.dart';

const _auditLimit = 50;

/// Shows the latest audit rows for a trip as a read-only history.
class TripAuditScreen extends ConsumerStatefulWidget {
  const TripAuditScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripAuditScreen> createState() => _TripAuditScreenState();
}

class _TripAuditScreenState extends ConsumerState<TripAuditScreen> {
  bool _loading = true;
  String? _error;
  bool _forbidden = false;
  Trip? _trip;
  List<TripAuditRow> _rows = const [];
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  @override
  void didUpdateWidget(covariant TripAuditScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      _trip = null;
      _rows = const [];
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    final tripId = widget.tripId;
    setState(() {
      _loading = true;
      _error = null;
      _forbidden = false;
    });

    Trip? trip;
    try {
      final repository = ref.read(tripRepositoryProvider);
      final results = await Future.wait<Object?>([
        repository.fetchTrip(tripId).then((value) => trip = value),
        repository.fetchAuditLog(tripId, limit: _auditLimit),
      ]);
      if (!_isCurrent(generation, tripId)) return;
      setState(() {
        _trip = trip;
        _rows = results[1] as List<TripAuditRow>;
      });
    } on Exception catch (error) {
      if (!_isCurrent(generation, tripId)) return;
      setState(() {
        _trip = trip ?? _trip;
        if (error is ApiError && error.status == 403) {
          _rows = const [];
          _forbidden = true;
        } else {
          _error = _auditErrorMessage(error);
        }
      });
    } finally {
      if (_isCurrent(generation, tripId)) {
        setState(() => _loading = false);
      }
    }
  }

  bool _isCurrent(int generation, String tripId) =>
      mounted && generation == _generation && widget.tripId == tripId;

  String _tripTitle() {
    final trip = _trip;
    if (trip != null) {
      final title = trip.title?.trim() ?? '';
      return title.isEmpty ? trip.name : title;
    }
    if (_error == null) return widget.tripId;
    final trips = ref.watch(myTripsProvider).value ?? const [];
    for (final summary in trips) {
      if (summary.tripId == widget.tripId) return summary.displayTitle;
    }
    return widget.tripId;
  }

  @override
  Widget build(BuildContext context) {
    final tripTitle = _tripTitle();
    return Scaffold(
      appBar: TpAppBar(
        role: AppRightPane.detailRole(context),
        title: const Text('異動紀錄'),
        actions: [
          TpToolbarIconButton(
            key: const ValueKey('trip-audit-refresh-button'),
            tooltip: '重新整理',
            onPressed: _loading ? null : _load,
            icon: CupertinoIcons.refresh,
          ),
        ],
      ).withSidebarButton(),
      body: SafeArea(
        child: _loading && _trip == null
            ? Semantics(
                key: ValueKey('trip-audit-loading-live'),
                liveRegion: true,
                label: '正在載入異動紀錄',
                child: const ExcludeSemantics(
                  child: AppListLoadingSkeleton(
                    key: ValueKey('trip-audit-loading'),
                  ),
                ),
              )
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
                      contentKey: const ValueKey('trip-audit-content'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_loading) ...[
                            Semantics(
                              key: const ValueKey('trip-audit-refreshing'),
                              liveRegion: true,
                              label: '正在更新異動紀錄',
                              child: const TpProgressBar(semanticLabel: null),
                            ),
                            const SizedBox(height: TpSpacing.s3),
                          ],
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              TpSpacing.s4,
                              0,
                              TpSpacing.s4,
                              TpSpacing.s4,
                            ),
                            child: Text(
                              tripTitle,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          if (_error case final error?) ...[
                            TpInlineBanner(
                              key: const ValueKey('trip-audit-error'),
                              message: error,
                              action: TextButton(
                                key: const ValueKey('trip-audit-error-retry'),
                                onPressed: _load,
                                child: const Text('重試'),
                              ),
                            ),
                            const SizedBox(height: TpSpacing.s4),
                          ],
                          if (_forbidden)
                            const TpStateView(
                              key: ValueKey('trip-audit-forbidden'),
                              kind: TpStateKind.permission,
                              title: '沒有權限查看異動紀錄',
                              message: '擁有者與共編成員才能查看。',
                            )
                          else if (_rows.isEmpty && _error == null)
                            const TpStateView(
                              key: ValueKey('trip-audit-empty'),
                              kind: TpStateKind.empty,
                              title: '尚無異動紀錄',
                            )
                          else if (_rows.isNotEmpty) ...[
                            for (final day in groupAuditByDay(_rows))
                              TpFormSection(
                                title: day.title,
                                children: [
                                  for (final (row, time) in day.rows)
                                    _AuditRow(
                                      key: ValueKey('trip-audit-row-${row.id}'),
                                      row: row,
                                      time: time,
                                    ),
                                ],
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: TpSpacing.s4,
                              ),
                              child: Text(
                                '顯示最近最多 $_auditLimit 筆異動',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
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

class _AuditRow extends StatelessWidget {
  const _AuditRow({super.key, required this.row, required this.time});

  final TripAuditRow row;
  final String time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stacked = isLargeTextScale(context);
    return MergeSemantics(
      child: TpFormRowLayout(
        label: auditTitle(row),
        emphasized: true,
        subtitle: [
          if (stacked && time.isNotEmpty) time,
          auditActor(row.changedBy),
          ...auditLines(row),
        ].join('\n'),
        trailing: stacked || time.isEmpty
            ? null
            : Text(
                time,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
      ),
    );
  }
}

String _auditErrorMessage(Object error) {
  if (error is ApiError && hasCjk(error.message)) return error.message;
  return '載入異動紀錄失敗，請稍後再試';
}
