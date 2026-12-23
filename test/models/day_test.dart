import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/day.dart';

void main() {
  group('TripDay.fromJson', () {
    test('解析完整欄位含 timeline 巢狀', () {
      final day = TripDay.fromJson({
        'id': 101,
        'dayNum': 2,
        'date': '2026-04-24',
        'dayOfWeek': '五',
        'label': '北部觀光',
        'title': '美麗海水族館日',
        'version': 3,
        'timeline': [
          {
            'id': 9001,
            'dayId': 101,
            'sortOrder': 1,
            'displayTitle': '美麗海水族館',
            'version': 1,
          },
        ],
      });

      expect(day.id, 101);
      expect(day.dayNum, 2);
      expect(day.date, '2026-04-24');
      expect(day.dayOfWeek, '五');
      expect(day.label, '北部觀光');
      expect(day.title, '美麗海水族館日');
      expect(day.version, 3);
      expect(day.timeline, hasLength(1));
      expect(day.timeline.first.title, '美麗海水族館');
    });

    test('忽略舊回應與舊快取裡的 hotel，不論內容為何', () {
      for (final hotel in [
        null,
        {'id': 42, 'name': '海濱飯店', 'checkout': '11:00'},
        {'id': 42, 'name': null},
      ]) {
        final day = TripDay.fromJson({
          'id': 101,
          'dayNum': 2,
          'version': 3,
          'hotel': hotel,
          'timeline': [
            {'id': 9001, 'sortOrder': 1, 'displayTitle': '水族館', 'version': 1},
          ],
        });

        expect(day.version, 3);
        expect(day.timeline.single.title, '水族館');
      }
    });

    test('nullable 缺漏為 null，timeline 缺漏預設空清單', () {
      final day = TripDay.fromJson({'id': 102, 'dayNum': 3, 'version': 1});

      expect(day.date, isNull);
      expect(day.dayOfWeek, isNull);
      expect(day.label, isNull);
      expect(day.title, isNull);
      expect(day.timeline, isEmpty);
    });

    test('接受 create-day API 的 snake_case 欄位', () {
      final day = TripDay.fromJson({
        'id': 103,
        'day_num': 4,
        'date': '2026-04-26',
        'day_of_week': '日',
        'label': '',
        'title': null,
      });

      expect(day.dayNum, 4);
      expect(day.dayOfWeek, '日');
      expect(day.version, 0);
    });

    test('displayTitle：日期為主標，缺日期才退回 Day N', () {
      final dayWithTitle = TripDay.fromJson({
        'id': 1,
        'dayNum': 1,
        'version': 1,
        'date': '2026-07-13',
        'dayOfWeek': '週一',
        'title': '抵達日',
        'label': '南部',
      });
      final dayWithLabel = TripDay.fromJson({
        'id': 2,
        'dayNum': 2,
        'version': 1,
        'label': '中部',
      });
      final dayBare = TripDay.fromJson({'id': 3, 'dayNum': 3, 'version': 1});

      expect(dayWithTitle.displayTitle, '2026-07-13（週一）');
      expect(dayWithLabel.displayTitle, 'Day 2');
      expect(dayBare.displayTitle, 'Day 3');
    });
  });
}
