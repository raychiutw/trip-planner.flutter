/// 依目前行程顯示的根分頁外殼：載入、錯誤、沒有行程三種狀態，以及深連結與網址同步。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_state_view.dart';
import 'current_trip_provider.dart';
import '../../app/my_trips.dart';

class CurrentTripShell extends ConsumerStatefulWidget {
  const CurrentTripShell({
    super.key,
    required this.title,
    required this.emptyIcon,
    required this.emptyBody,
    required this.locationFor,
    required this.builder,
    this.initialTripId,
  });

  final String? initialTripId;
  final String title;
  final IconData emptyIcon;
  final String emptyBody;
  final String Function(String tripId) locationFor;
  final Widget Function(BuildContext context, TripSummary trip) builder;

  @override
  ConsumerState<CurrentTripShell> createState() => _CurrentTripShellState();
}

class _CurrentTripShellState extends ConsumerState<CurrentTripShell> {
  String? _pendingRouteTripId;
  String? _renderedTripId;

  @override
  void initState() {
    super.initState();
    final tripId = widget.initialTripId;
    _pendingRouteTripId = tripId;
    if (tripId != null) _selectRouteTripAfterBuild(tripId);
  }

  @override
  void didUpdateWidget(covariant CurrentTripShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final explicitTripId = widget.initialTripId;
    if (explicitTripId != oldWidget.initialTripId) {
      _pendingRouteTripId = explicitTripId;
      if (explicitTripId != null) {
        _selectRouteTripAfterBuild(explicitTripId);
      }
    }
  }

  void _selectRouteTripAfterBuild(String tripId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingRouteTripId != tripId) return;
      unawaited(ref.read(currentTripIdProvider.notifier).select(tripId));
      setState(() => _pendingRouteTripId = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tripsAsync = ref.watch(myTripsProvider);
    final isActiveBranch = TickerMode.valuesOf(context).enabled;
    final selectedAsync = isActiveBranch
        ? ref.watch(currentTripIdProvider)
        : ref.read(currentTripIdProvider);
    if (isActiveBranch &&
        _pendingRouteTripId == null &&
        !selectedAsync.isLoading) {
      _renderedTripId = selectedAsync.value;
    }
    return tripsAsync.when(
      loading: () =>
          _rootState(context, const TpLoadingIndicator(label: '正在載入行程')),
      error: (error, stackTrace) => _rootState(
        context,
        _ShellState(
          icon: CupertinoIcons.exclamationmark_triangle,
          title: '載入失敗',
          body: '無法取得行程，請稍後再試。',
          actionLabel: '重試',
          onAction: () => ref.invalidate(myTripsProvider),
        ),
      ),
      data: (trips) {
        if (trips.isEmpty) {
          return _rootState(
            context,
            _ShellState(
              icon: widget.emptyIcon,
              title: '尚無行程',
              body: widget.emptyBody,
              actionLabel: '新增行程',
              onAction: () => context.push('/new-trip'),
            ),
            title: '尚無行程',
          );
        }
        if ((selectedAsync.isLoading && _pendingRouteTripId == null) ||
            (_pendingRouteTripId != null &&
                !trips.any((trip) => trip.tripId == _pendingRouteTripId))) {
          return _rootState(context, const TpLoadingIndicator(label: '正在載入行程'));
        }
        final selected = resolveCurrentTrip(
          trips,
          _pendingRouteTripId ??
              (isActiveBranch ? selectedAsync.value : _renderedTripId),
        )!;
        final sharedTrip = trips
            .where((trip) => trip.tripId == selectedAsync.value)
            .firstOrNull;
        if (isActiveBranch &&
            _pendingRouteTripId == null &&
            widget.initialTripId != null &&
            sharedTrip != null &&
            widget.initialTripId != sharedTrip.tripId) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            GoRouter.maybeOf(
              context,
            )?.go(widget.locationFor(sharedTrip.tripId));
          });
        }
        return widget.builder(context, selected);
      },
    );
  }

  Widget _rootState(BuildContext context, Widget body, {String? title}) {
    // 空 / 載入 / 錯誤狀態底下是一般 surface,不是地圖:shell 依分支宣告的
    // 媒體背景在這裡要蓋回 false,不然 header 會用白字與暗化層畫在淺色底上。
    return TpMediaBackdropScope(
      onMedia: false,
      child: TpRootScaffold(
        header: TpRootHeaderConfig(title: Text(title ?? widget.title)),
        body: Padding(
          padding: EdgeInsets.only(
            top: TpRootGeometry.initialContentTop(context),
          ),
          child: body,
        ),
      ),
    );
  }
}

class _ShellState extends StatelessWidget {
  const _ShellState({
    required this.icon,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: TpSpacing.s4),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: TpSpacing.s2),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: TpSpacing.s4),
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
