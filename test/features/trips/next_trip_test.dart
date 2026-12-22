import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trips/next_trip.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/trip_countdown.dart';

TripSummary _trip(
  String id, {
  String? start,
  String? end,
  String? countries,
  String? archivedAt,
}) => TripSummary(
  tripId: id,
  name: id,
  startDate: start,
  endDate: end,
  countries: countries,
  archivedAt: archivedAt,
);

void main() {
  final now = DateTime.utc(2026, 6, 19, 3);

  group('tripSummaryCountdown', () {
    test('依行程時區算出發倒數', () {
      final status = tripSummaryCountdown(
        _trip('abc', start: '2026-07-01', end: '2026-07-05', countries: 'JP'),
        now,
      );
      expect(status, isA<TripCountdownUpcoming>());
      expect((status! as TripCountdownUpcoming).days, 12);
    });

    test('跨時區：同一瞬間東京已出發、台北還差一天', () {
      final instant = DateTime.utc(2026, 6, 30, 15, 30);
      final tokyo = tripSummaryCountdown(
        _trip('abc', start: '2026-07-01', end: '2026-07-05', countries: 'JP'),
        instant,
      );
      final taipei = tripSummaryCountdown(
        _trip('abc', start: '2026-07-01', end: '2026-07-05', countries: 'TW'),
        instant,
      );
      expect(tokyo, isA<TripCountdownOngoing>());
      expect(taipei, isA<TripCountdownUpcoming>());
    });

    test('沒有起日 → null', () {
      expect(tripSummaryCountdown(_trip('abc'), now), isNull);
    });
  });

  group('pickNextTrip', () {
    test('取最近一趟即將出發的行程', () {
      final next = pickNextTrip([
        _trip('far', start: '2026-09-12', end: '2026-09-14', countries: 'KR'),
        _trip('near', start: '2026-07-01', end: '2026-07-05', countries: 'JP'),
      ], now);
      expect(next?.trip.tripId, 'near');
      expect((next!.countdown as TripCountdownUpcoming).days, 12);
    });

    test('行程中的優先於即將出發', () {
      final next = pickNextTrip([
        _trip('soon', start: '2026-06-20', end: '2026-06-22', countries: 'TW'),
        _trip('now', start: '2026-06-18', end: '2026-06-25', countries: 'TW'),
      ], now);
      expect(next?.trip.tripId, 'now');
      expect(next!.countdown, isA<TripCountdownOngoing>());
    });

    test('已結束、已歸檔、沒日期的都不算', () {
      final next = pickNextTrip([
        _trip('ended', start: '2026-03-01', end: '2026-03-03', countries: 'JP'),
        _trip(
          'archived',
          start: '2026-07-01',
          end: '2026-07-03',
          countries: 'JP',
          archivedAt: '2026-06-01T00:00:00Z',
        ),
        _trip('undated'),
      ], now);
      expect(next, isNull);
    });

    test('同樣天數時保留清單順序的第一趟', () {
      final next = pickNextTrip([
        _trip('a', start: '2026-07-01', countries: 'JP'),
        _trip('b', start: '2026-07-01', countries: 'JP'),
      ], now);
      expect(next?.trip.tripId, 'a');
    });
  });
}
