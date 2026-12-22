import '../../models/trip.dart';
import '../../models/trip_countdown.dart';

TripCountdown? tripSummaryCountdown(TripSummary trip, DateTime now) =>
    tripCountdown(
      startDate: trip.startDate,
      endDate: trip.endDate,
      today: tripLocalToday(
        now,
        timeZone: tripTimeZone(tripId: trip.tripId, countries: trip.countries),
      ),
    );

({TripSummary trip, TripCountdown countdown})? pickNextTrip(
  Iterable<TripSummary> trips,
  DateTime now,
) {
  ({TripSummary trip, TripCountdown countdown, int rank})? best;
  for (final trip in trips) {
    if (trip.isArchived) continue;
    final countdown = tripSummaryCountdown(trip, now);
    final rank = switch (countdown) {
      TripCountdownOngoing(:final dayNum) => -dayNum,
      TripCountdownUpcoming(:final days) => days,
      TripCountdownEnded() || null => null,
    };
    if (rank == null) continue;
    if (best == null || rank < best.rank) {
      best = (trip: trip, countdown: countdown!, rank: rank);
    }
  }
  return best == null ? null : (trip: best.trip, countdown: best.countdown);
}
