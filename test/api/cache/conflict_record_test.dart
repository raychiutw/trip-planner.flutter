import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';

void main() {
  test('升級前存下的衝突讀回時視為版本衝突，保留我的版本以 PATCH 重送', () {
    final c = ConflictRecord.fromMap({
      'id': 'c1',
      'type': 'entry.update',
      'path': '/trips/t/entries/5',
      'body': {'title': 'ours'},
      'args': {'entryId': 5},
      'cacheKey': 'GET /trips/t/days?all=1',
      'ours': {'title': 'ours'},
      'theirs': {'title': 'theirs'},
      'newVersion': 3,
      'conflictFields': ['title'],
      'createdAt': 't',
    });
    expect(c.kind, ConflictKind.stale);
    expect(c.errorCode, isNull);
    expect(c.method, 'PATCH');
    expect(c.newVersion, 3);
  });
}
