import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trip_detail/trip_print_data.dart';
import 'package:tripline/models/entry.dart';

void main() {
  test('formatTravelLine 支援 submode、legacy type 與未知 type', () {
    expect(
      formatTravelLine(const Travel(type: 'transit', submode: 'hsr', min: 90)),
      '高鐵 · 90 分',
    );
    expect(
      formatTravelLine(const Travel(type: 'subway', min: 12)),
      '捷運 · 12 分',
    );
    expect(
      formatTravelLine(const Travel(type: 'gondola', min: 5)),
      'gondola · 5 分',
    );
    expect(
      formatTravelLine(const Travel(type: 'driving', min: 20)),
      '開車 · 20 分',
    );
    expect(
      formatTravelLine(const Travel(type: 'transit', sameplace: true)),
      '不需計算路程',
    );
  });

  test('formatTravelLines 附上交通說明，空值不產生空行', () {
    expect(
      formatTravelLines(
        const Travel(
          type: 'transit',
          submode: 'hsr',
          min: 90,
          desc: ' 10:05 特急 ',
        ),
      ),
      ['高鐵 · 90 分', '10:05 特急'],
    );
    expect(
      formatTravelLines(
        const Travel(type: 'transit', sameplace: true, desc: '走地下連通道'),
      ),
      ['不需計算路程', '走地下連通道'],
    );
    expect(formatTravelLines(const Travel(type: 'car', min: 5, desc: '  ')), [
      '開車 · 5 分',
    ]);
    expect(formatTravelLines(null), isEmpty);
  });
}
