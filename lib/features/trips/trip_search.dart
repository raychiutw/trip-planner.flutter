import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/trip.dart';
import 'trip_card.dart';

/// 行程搜尋的文字：手機在行程清單、iPad 在側欄輸入，兩處共用同一份。
final tripSearchControllerProvider = Provider.autoDispose((ref) {
  final controller = TextEditingController();
  ref.onDispose(controller.dispose);
  return controller;
});

final tripSearchQueryProvider = Provider.autoDispose((ref) {
  final controller = ref.watch(tripSearchControllerProvider);
  void refresh() => ref.invalidateSelf();
  controller.addListener(refresh);
  ref.onDispose(() => controller.removeListener(refresh));
  return controller.text.trim();
});

/// 依行程名稱過濾；空白查詢回傳原清單。
List<TripSummary> searchTrips(List<TripSummary> trips, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return trips;
  return [
    for (final trip in trips)
      if (trip.displayTitle.toLowerCase().contains(q) ||
          trip.name.toLowerCase().contains(q))
        trip,
  ];
}
