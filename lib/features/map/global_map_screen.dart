/// 根分頁地圖：與 Web 共用「目前行程」模型，不再維護跨收藏 POI 的第二套地圖。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../trip_detail/selected_day_provider.dart';
import '../trip_detail/trip_map_screen.dart';
import '../trips/current_trip_provider.dart';
import '../trips/current_trip_shell.dart';
import 'map_adapter.dart';
import 'map_location.dart';

class GlobalMapScreen extends ConsumerStatefulWidget {
  const GlobalMapScreen({
    super.key,
    this.initialTripId,
    this.initialEntryId,
    this.initialDayNum,
    this.mapBuilder,
    this.locationService,
  });

  final String? initialTripId;
  final int? initialEntryId;
  final int? initialDayNum;
  final TripMapCanvasBuilder? mapBuilder;
  final TripMapLocationService? locationService;

  @override
  ConsumerState<GlobalMapScreen> createState() => _GlobalMapScreenState();
}

class _GlobalMapScreenState extends ConsumerState<GlobalMapScreen> {
  int? _activeDayNum;

  /// [_activeDayNum] 是哪個行程選的；換到別的行程時不能把它當成新行程的天數（#298）。
  String? _activeDayTripId;

  @override
  void initState() {
    super.initState();
    _activeDayNum = widget.initialDayNum;
    _activeDayTripId = widget.initialTripId;
  }

  @override
  void didUpdateWidget(covariant GlobalMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDayNum != oldWidget.initialDayNum) {
      _activeDayNum = widget.initialDayNum;
      _activeDayTripId = widget.initialTripId;
    }
  }

  /// 新行程已有共用的選取日（時間軸選的）就用它；沒有才沿用上一個行程的天數。
  int? _dayFor(String tripId) {
    final from = _activeDayTripId;
    if (from == null || from == tripId) return _activeDayNum;
    return ref.read(selectedDayProvider).dayNumFor(tripId) ?? _activeDayNum;
  }

  @override
  Widget build(BuildContext context) {
    return CurrentTripShell(
      initialTripId: widget.initialTripId,
      title: '地圖',
      emptyIcon: CupertinoIcons.map,
      emptyBody: '建立行程並加入地點後，就能在地圖上查看每日路線。',
      locationFor: (tripId) {
        final day = _activeDayNum;
        return '/map?tripId=${Uri.encodeQueryComponent(tripId)}'
            '${day == null ? '' : '&day=$day'}';
      },
      builder: (context, selected) => TripMapScreen(
        key: ValueKey('global-trip-map-${selected.tripId}'),
        tripId: selected.tripId,
        initialEntryId: selected.tripId == widget.initialTripId
            ? widget.initialEntryId
            : null,
        initialDayNum: _dayFor(selected.tripId),
        mapBuilder: widget.mapBuilder,
        locationService: widget.locationService,
        onTripSelected: (tripId) =>
            unawaited(ref.read(currentTripIdProvider.notifier).select(tripId)),
        onActiveDayChanged: (dayNum) {
          _activeDayNum = dayNum;
          _activeDayTripId = selected.tripId;
        },
      ),
    );
  }
}
