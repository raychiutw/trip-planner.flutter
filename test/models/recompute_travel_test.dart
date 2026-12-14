import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/recompute_travel.dart';

void main() {
  group('RecomputeTravelPage.fromJson', () {
    test('解析後端回應的統計與 nextFrom', () {
      final page = RecomputeTravelPage.fromJson({
        'ok': true,
        'tripId': 'okinawa',
        'daysProcessed': 2,
        'pairsComputed': 30,
        'pairsSkippedTransit': 1,
        'pairsSkippedMissingCoords': 2,
        'segmentsPruned': 3,
        'sourceBreakdown': {'google': 28, 'error': 2},
        'modeBreakdown': {'driving': 20, 'walking': 10},
        'errorsDetail': [
          {'entryId': 77, 'message': 'ZERO_RESULTS'},
        ],
        'nextFrom': '4-9',
      });

      expect(page.nextFrom, '4-9');
      expect(page.stats.pairsComputed, 30);
      expect(page.stats.pairsSkippedTransit, 1);
      expect(page.stats.pairsSkippedMissingCoords, 2);
      expect(page.stats.segmentsPruned, 3);
      expect(page.stats.sourceBreakdown, {'google': 28, 'error': 2});
      expect(page.stats.modeBreakdown, {'driving': 20, 'walking': 10});
      expect(page.stats.errorsDetail.single.entryId, 77);
      expect(page.stats.errorsDetail.single.message, 'ZERO_RESULTS');
    });

    test('最後一頁沒有 nextFrom；缺漏欄位為 0 或空，數字接受 double', () {
      final page = RecomputeTravelPage.fromJson({
        'ok': true,
        'pairsComputed': 5.0,
        'sourceBreakdown': {'google': 5.0},
      });

      expect(page.nextFrom, isNull);
      expect(page.stats.pairsComputed, 5);
      expect(page.stats.pairsSkippedTransit, 0);
      expect(page.stats.segmentsPruned, 0);
      expect(page.stats.sourceBreakdown, {'google': 5});
      expect(page.stats.modeBreakdown, isEmpty);
      expect(page.stats.errorsDetail, isEmpty);
    });
  });

  test('RecomputeTravelStats.plus 把兩頁統計加總', () {
    const a = RecomputeTravelStats(
      pairsComputed: 30,
      pairsSkippedTransit: 1,
      pairsSkippedMissingCoords: 0,
      segmentsPruned: 2,
      sourceBreakdown: {'google': 30},
      modeBreakdown: {'driving': 25, 'walking': 5},
      errorsDetail: [RecomputeTravelError(entryId: 1, message: 'a')],
    );
    const b = RecomputeTravelStats(
      pairsComputed: 4,
      pairsSkippedTransit: 0,
      pairsSkippedMissingCoords: 3,
      segmentsPruned: 0,
      sourceBreakdown: {'google': 3, 'error': 1},
      modeBreakdown: {'driving': 4},
      errorsDetail: [RecomputeTravelError(entryId: 2, message: 'b')],
    );

    final sum = a.plus(b);

    expect(sum.pairsComputed, 34);
    expect(sum.pairsSkippedTransit, 1);
    expect(sum.pairsSkippedMissingCoords, 3);
    expect(sum.segmentsPruned, 2);
    expect(sum.sourceBreakdown, {'google': 33, 'error': 1});
    expect(sum.modeBreakdown, {'driving': 29, 'walking': 5});
    expect(sum.errorsDetail.map((e) => e.entryId), [1, 2]);
  });
}
