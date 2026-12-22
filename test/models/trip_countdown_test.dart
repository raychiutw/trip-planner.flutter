import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/trip_countdown.dart';

void main() {
  const start = '2026-07-01';
  const end = '2026-07-05';

  String? show(
    String today, {
    String? startDate = start,
    String? endDate = end,
  }) {
    final status = tripCountdown(
      startDate: startDate,
      endDate: endDate,
      today: today,
    );
    return status == null ? null : tripCountdownStat(status).value;
  }

  group('倒數狀態（與 Web #1880 同一組案例）', () {
    test('出發前：N 天', () {
      expect(show('2026-06-19'), '12 天');
      expect(show('2026-06-30'), '1 天');
    });

    test('出發當天：第 1 天', () {
      expect(show('2026-07-01'), '第 1 天');
    });

    test('行程中：第 N 天', () {
      expect(show('2026-07-03'), '第 3 天');
    });

    test('最後一天：第 N 天', () {
      expect(show('2026-07-05'), '第 5 天');
    });

    test('結束後：已結束', () {
      expect(show('2026-07-06'), '已結束');
      expect(show('2027-01-01'), '已結束');
    });

    test('跨月與閏日照日曆天數計算', () {
      expect(
        show('2028-02-28', startDate: '2028-03-01', endDate: '2028-03-03'),
        '2 天',
      );
    });

    test('沒有迄日時只算出發當天', () {
      expect(show('2026-07-01', endDate: null), '第 1 天');
      expect(show('2026-07-02', endDate: null), '已結束');
    });

    test('沒有起日或日期格式錯誤時不顯示', () {
      expect(show('2026-07-01', startDate: null), isNull);
      expect(show('2026-07-01', startDate: '7/1'), isNull);
    });

    test('每種狀態有對應標籤', () {
      expect(
        tripCountdownStat(
          tripCountdown(startDate: start, endDate: end, today: '2026-06-19')!,
        ).label,
        '出發倒數',
      );
      expect(
        tripCountdownStat(
          tripCountdown(startDate: start, endDate: end, today: '2026-07-03')!,
        ).label,
        '行程中',
      );
      expect(
        tripCountdownStat(
          tripCountdown(startDate: start, endDate: end, today: '2026-07-06')!,
        ).label,
        '行程',
      );
    });
  });

  group('依行程時區取今天', () {
    final instant = DateTime.utc(2026, 6, 30, 15, 30);

    test('同一瞬間：東京已是 7/1、台北仍是 6/30', () {
      expect(tripLocalToday(instant, timeZone: 'Asia/Tokyo'), '2026-07-01');
      expect(tripLocalToday(instant, timeZone: 'Asia/Taipei'), '2026-06-30');
      expect(show(tripLocalToday(instant, timeZone: 'Asia/Tokyo')), '第 1 天');
      expect(show(tripLocalToday(instant, timeZone: 'Asia/Taipei')), '1 天');
    });

    test('跨時區的結束日', () {
      final lastNight = DateTime.utc(2026, 7, 5, 15);
      expect(show(tripLocalToday(lastNight, timeZone: 'Asia/Seoul')), '已結束');
      expect(show(tripLocalToday(lastNight, timeZone: 'Asia/Taipei')), '第 5 天');
    });

    test('沒有已知時區時用裝置本地日期', () {
      final local = DateTime(2026, 7, 1, 0, 5);
      expect(tripLocalToday(local), '2026-07-01');
      expect(tripLocalToday(local, timeZone: 'Mars/Base'), '2026-07-01');
    });

    test('行程時區：tripId 前綴優先，其次單一國家', () {
      expect(tripTimeZone(tripId: 'okinawa-2026'), 'Asia/Tokyo');
      expect(tripTimeZone(tripId: 'kyoto-x'), 'Asia/Tokyo');
      expect(tripTimeZone(tripId: 'busan-x', countries: 'TW'), 'Asia/Seoul');
      expect(tripTimeZone(tripId: 'banqiao-x'), 'Asia/Taipei');
      expect(tripTimeZone(tripId: 'abc123', countries: 'jp'), 'Asia/Tokyo');
      expect(tripTimeZone(tripId: 'abc123', countries: 'KR'), 'Asia/Seoul');
      expect(tripTimeZone(tripId: 'abc123', countries: 'JP,KR'), isNull);
      expect(tripTimeZone(tripId: 'abc123'), isNull);
    });
  });
}
