/// 根分頁「分帳」：依目前行程顯示，沒有行程時引導建立。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive_content.dart';
import '../../models/trip.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_settings_group.dart';
import '../../ui/tp_state_view.dart';
import '../trip_detail/trip_days_lookup.dart';
import '../trips/current_trip_provider.dart';
import '../trips/current_trip_shell.dart';
import '../trips/trip_title_button.dart';
import '../trips/trips_list_screen.dart';

class ExpenseScreen extends StatelessWidget {
  const ExpenseScreen({super.key, this.initialTripId});

  final String? initialTripId;

  @override
  Widget build(BuildContext context) {
    return CurrentTripShell(
      initialTripId: initialTripId,
      title: '分帳',
      emptyIcon: CupertinoIcons.arrow_right_arrow_left_circle,
      emptyBody: '新增第一個行程後，就能在這裡記下旅伴先墊的錢，最後算出誰該付誰多少。',
      locationFor: (tripId) =>
          '/expense?tripId=${Uri.encodeQueryComponent(tripId)}',
      builder: (context, trip) => _ExpenseTripView(
        key: ValueKey('expense-trip-${trip.tripId}'),
        trip: trip,
      ),
    );
  }
}

class _ExpenseTripView extends ConsumerWidget {
  const _ExpenseTripView({super.key, required this.trip});

  final TripSummary trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(myTripsProvider).value ?? const <TripSummary>[];
    final viewer = trip.role == 'viewer';
    return TpRootScaffold(
      header: TpRootHeaderConfig(
        title: TripTitleButton(
          key: const ValueKey('expense-trip-picker'),
          currentTripId: trip.tripId,
          currentTitle: tripDisplayTitle(summary: trip),
          trips: trips,
          onSelected: (tripId) => unawaited(
            ref.read(currentTripIdProvider.notifier).select(tripId),
          ),
        ),
      ),
      body: TpRootScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppAdaptiveContent(
              maxWidth: AppContentWidth.form,
              contentKey: const ValueKey('expense-content'),
              child: TpSettingsGroup(
                title: viewer ? '這趟總花費' : '我的收支',
                children: [
                  TpStateView(
                    kind: TpStateKind.empty,
                    title: '還沒有支出',
                    message: viewer
                        ? '你可以查看這趟的花費與建議轉帳，但不能記帳。'
                        : '記下第一筆支出後，這裡會顯示你目前應收或應付的金額。',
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
