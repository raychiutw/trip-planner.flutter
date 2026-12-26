import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trip_detail/inline_draft.dart';

void main() {
  test('較舊的內容晚到：不採用，看過的版本也不退回', () {
    final draft = const InlineDraft(
      cloud: {'note': '第五版'},
      version: 5,
    ).typed('note', '我寫的', 1).onto({'note': '第四版'}, 4);
    expect(draft.cloud, {'note': '第五版'});
    expect(draft.version, 5);
    expect(draft.conflicts, isEmpty);
    expect(draft.onto({'note': '第六版'}, 6).conflicts, {'note'});
  });
}
