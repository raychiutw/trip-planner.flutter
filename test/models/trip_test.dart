import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/trip.dart';

void main() {
  group('TripSummary.fromJson', () {
    test('archivedAt：有值為已歸檔、缺漏或 null 為未歸檔', () {
      TripSummary parse(Map<String, dynamic> extra) =>
          TripSummary.fromJson({'tripId': 't', 'name': 'n', ...extra});

      expect(parse({'archivedAt': '2026-11-01 08:00:00'}).isArchived, isTrue);
      expect(parse({'archivedAt': null}).isArchived, isFalse);
      expect(parse({}).isArchived, isFalse);
      expect(
        parse({'archivedAt': '2026-11-01 08:00:00'}).archivedAt,
        '2026-11-01 08:00:00',
      );
    });

    test('解析完整欄位', () {
      final summary = TripSummary.fromJson({
        'tripId': 'okinawa-trip-2026-Ray',
        'name': '沖繩之旅',
        'title': '沖繩家族旅行',
        'totalDays': 5,
      });

      expect(summary.tripId, 'okinawa-trip-2026-Ray');
      expect(summary.name, '沖繩之旅');
      expect(summary.title, '沖繩家族旅行');
      expect(summary.totalDays, 5);
    });

    test('解析 additive 新欄位（owner/role/日期/協作人數）', () {
      final summary = TripSummary.fromJson({
        'tripId': 'okinawa-trip-2026-Ray',
        'name': '沖繩之旅',
        'title': '沖繩家族旅行',
        'totalDays': 5,
        'ownerUserId': 'u-ray-001',
        'ownerDisplayName': 'Ray Chiu',
        'role': 'owner',
        'countries': 'JP,KR',
        'startDate': '2026-04-23',
        'endDate': '2026-04-27',
        'updatedAt': '2026-04-01T08:30:00Z',
        'memberCount': 4,
      });

      expect(summary.ownerUserId, 'u-ray-001');
      expect(summary.ownerDisplayName, 'Ray Chiu');
      expect(summary.role, 'owner');
      expect(summary.countries, 'JP,KR');
      expect(summary.startDate, '2026-04-23');
      expect(summary.endDate, '2026-04-27');
      expect(summary.updatedAt, '2026-04-01T08:30:00Z');
      expect(summary.memberCount, 4);
    });

    test('memberCount 後端回 double（num）也轉 int', () {
      final summary = TripSummary.fromJson({
        'tripId': 't',
        'name': 'n',
        'memberCount': 3.0,
      });

      expect(summary.memberCount, 3);
    });

    test('nullable 欄位缺漏時為 null', () {
      final summary = TripSummary.fromJson({
        'tripId': 'kyoto-trip',
        'name': '京都',
      });

      expect(summary.title, isNull);
      expect(summary.totalDays, isNull);
      expect(summary.ownerUserId, isNull);
      expect(summary.ownerDisplayName, isNull);
      expect(summary.role, isNull);
      expect(summary.countries, isNull);
      expect(summary.startDate, isNull);
      expect(summary.endDate, isNull);
      expect(summary.updatedAt, isNull);
      expect(summary.memberCount, isNull);
    });
  });

  group('TripDestination.fromJson', () {
    test('解析完整欄位，lat/lng int 也轉 double', () {
      final destination = TripDestination.fromJson({
        'destOrder': 1,
        'name': '那霸',
        'lat': 26,
        'lng': 127.68,
      });

      expect(destination.destOrder, 1);
      expect(destination.name, '那霸');
      expect(destination.lat, 26.0);
      expect(destination.lng, 127.68);
    });

    test('nullable 欄位缺漏時為 null', () {
      final destination = TripDestination.fromJson({'name': '美麗海'});

      expect(destination.destOrder, isNull);
      expect(destination.lat, isNull);
      expect(destination.lng, isNull);
    });
  });

  group('Trip.fromJson', () {
    test('優先讀 tripId，fallback 讀 id', () {
      final tripWithTripId = Trip.fromJson({
        'tripId': 'okinawa-trip-2026-Ray',
        'id': 'should-not-use',
        'name': '沖繩',
      });
      final tripWithIdOnly = Trip.fromJson({'id': 'kyoto-trip', 'name': '京都'});

      expect(tripWithTripId.id, 'okinawa-trip-2026-Ray');
      expect(tripWithIdOnly.id, 'kyoto-trip');
    });

    test('published 0/1/true 解析為 bool', () {
      expect(
        Trip.fromJson({'id': 't', 'name': 'n', 'published': 1}).published,
        isTrue,
      );
      expect(
        Trip.fromJson({'id': 't', 'name': 'n', 'published': 0}).published,
        isFalse,
      );
      expect(
        Trip.fromJson({'id': 't', 'name': 'n', 'published': true}).published,
        isTrue,
      );
      expect(Trip.fromJson({'id': 't', 'name': 'n'}).published, isFalse);
    });

    test('解析完整欄位含 destinations 巢狀清單', () {
      final trip = Trip.fromJson({
        'tripId': 'okinawa-trip-2026-Ray',
        'name': '沖繩之旅',
        'owner': 'Ray',
        'ownerDisplayName': 'Ray Chiu',
        'title': '沖繩家族旅行',
        'description': '五天四夜自駕',
        'countries': 'JP',
        'destinationCountries': 'JP',
        'published': 1,
        'lang': 'zh-TW',
        'dayCount': 5,
        'startDate': '2026-04-23',
        'endDate': '2026-04-27',
        'memberCount': 4,
        'destinations': [
          {
            'destOrder': 1,
            'name': '那霸',
            'lat': 26.21,
            'lng': 127.68,
            'country': 'JP',
          },
          {'destOrder': 2, 'name': '恩納', 'lat': 26.49, 'lng': 127.85},
        ],
      });

      expect(trip.id, 'okinawa-trip-2026-Ray');
      expect(trip.owner, 'Ray');
      expect(trip.ownerDisplayName, 'Ray Chiu');
      expect(trip.description, '五天四夜自駕');
      expect(trip.countries, 'JP');
      expect(trip.destinationCountries, 'JP');
      expect(trip.lang, 'zh-TW');
      expect(trip.dayCount, 5);
      expect(trip.startDate, '2026-04-23');
      expect(trip.endDate, '2026-04-27');
      expect(trip.memberCount, 4);
      expect(trip.destinations, hasLength(2));
      expect(trip.destinations[1].name, '恩納');
      expect(trip.destinations[0].country, 'JP');
      expect(trip.destinations[1].country, isNull);
    });

    test('destinations 缺漏時預設空清單，其餘 nullable 為 null', () {
      final trip = Trip.fromJson({'id': 'bare-trip', 'name': '最小行程'});

      expect(trip.destinations, isEmpty);
      expect(trip.owner, isNull);
      expect(trip.ownerDisplayName, isNull);
      expect(trip.title, isNull);
      expect(trip.description, isNull);
      expect(trip.countries, isNull);
      expect(trip.destinationCountries, isNull);
      expect(trip.lang, isNull);
      expect(trip.dayCount, isNull);
      expect(trip.startDate, isNull);
      expect(trip.endDate, isNull);
      expect(trip.memberCount, isNull);
    });
  });
}
