import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/providers.dart';
import '../models/trip.dart';
import 'stream_retry_coordinator.dart';

final Provider<StreamRetryCoordinator> myTripsRetryProvider = Provider((ref) {
  final retry = StreamRetryCoordinator(() => ref.invalidate(myTripsProvider));
  ref.onDispose(retry.dispose);
  return retry;
});

/// `GET /my-trips` 清單（SWR:stale→fresh;刪除後 invalidate refresh）。
final myTripsProvider = StreamProvider<List<TripSummary>>((ref) {
  final repository = ref.watch(tripRepositoryProvider);
  return ref.read(myTripsRetryProvider).track(repository.watchMyTrips);
});
