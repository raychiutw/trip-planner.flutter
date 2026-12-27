import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/cache_store.dart';
import 'package:tripline/features/expense/expense_conflict_view.dart';

const _fields = ['amount', 'currency', 'splitMethod', 'splits'];

Map<String, dynamic> _expense(
  String method,
  List<int> values, {
  int amount = 1000,
}) => {
  'title': '晚餐',
  'amount': amount,
  'currency': 'JPY',
  'splitMethod': method,
  'splits': [
    for (final (i, value) in values.indexed)
      {'memberId': 'm-$i', 'value': value},
  ],
};

ConflictRecord _record(
  Map<String, dynamic> mine,
  Map<String, dynamic> theirs, {
  Map<String, dynamic>? base,
  ConflictKind kind = ConflictKind.stale,
  List<String> fields = _fields,
}) => ConflictRecord(
  id: 'c',
  type: kind == ConflictKind.stale ? 'expense.patch' : 'expense.delete',
  method: kind == ConflictKind.stale ? 'PATCH' : 'DELETE',
  kind: kind,
  path: '/trips/t/expenses/e-1',
  body: null,
  args: const {'id': 'e-1'},
  cacheKey: 'k',
  ours: mine,
  theirs: theirs,
  base: base ?? mine,
  newVersion: 2,
  conflictFields: kind == ConflictKind.stale ? fields : const [],
  createdAt: 't',
);

void main() {
  for (final (method, mine, theirs, mineText, theirsText) in [
    ('shares', [1, 1], [1, 2], '1 份、已刪除的成員 1 份', '1 份、已刪除的成員 2 份'),
    (
      'percent',
      [5000, 5000],
      [3350, 6650],
      '50%、已刪除的成員 50%',
      '33.5%、已刪除的成員 66.5%',
    ),
  ]) {
    test('分攤方式相同（$method）：列出每個人的份數或比例', () {
      final view = describeLedgerConflict(
        _record(_expense(method, mine), _expense(method, theirs)),
        null,
        const [],
      )!;
      expect(view.groups.last.label, '每人');
      expect(view.groups.last.mine, ['已刪除的成員 $mineText']);
      expect(view.groups.last.theirs, ['已刪除的成員 $theirsText']);
    });
  }

  test('分攤相同、只有金額不同：不列每個人', () {
    final view = describeLedgerConflict(
      _record(
        _expense('shares', [1, 1]),
        _expense('shares', [1, 1], amount: 1300),
      ),
      null,
      const [],
    )!;
    expect(view.groups, hasLength(1));
  });

  test('要刪除的支出，旅伴改了分攤：列出每個人', () {
    final view = describeLedgerConflict(
      _record(
        const {},
        _expense('shares', [2, 1]),
        base: _expense('shares', [1, 1]),
        kind: ConflictKind.deleteStale,
      ),
      null,
      const [],
    )!;
    expect(view.groups.single.theirs, ['分攤：2 人依份數，已刪除的成員 2 份、已刪除的成員 1 份']);
  });

  test('要刪除的支出，旅伴改了金額和名稱：列出改前改後與名稱', () {
    final view = describeLedgerConflict(
      _record(
        const {},
        {
          ..._expense('shares', [1, 1], amount: 1300),
          'title': '宵夜',
        },
        base: _expense('shares', [1, 1]),
        kind: ConflictKind.deleteStale,
      ),
      null,
      const [],
    )!;
    expect(view.groups.single.theirs, ['JPY 1000 → JPY 1300', '名稱：宵夜']);
  });

  test('名稱也衝突時，每人緊接在金額與分攤後面', () {
    final record = _record(
      _expense('shares', [1, 1]),
      {
        ..._expense('shares', [1, 2]),
        'title': '宵夜',
      },
      fields: ['title', ..._fields],
    );
    final view = describeLedgerConflict(record, null, const [])!;
    expect(view.groups.map((g) => g.label), ['金額與分攤（一起選）', '每人', '名稱']);
  });

  test('較早的輸入沒有採用：說明是哪一筆的哪一欄', () {
    final expense = _expense('shares', [1, 1]);
    expect(
      notAdoptedMessage(_record(expense, expense), ['currency']),
      '「晚餐」較早改的幣別沒有採用，以你最後存的內容為準。',
    );
  });
}
