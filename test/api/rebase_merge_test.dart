import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/cache/rebase_merge.dart';

void main() {
  group('rebaseMerge', () {
    test('server 沒動該欄(theirs==base)→ 無衝突', () {
      expect(
        rebaseMerge({'title': 'A'}, {'title': 'B'}, {'title': 'A'}),
        isEmpty,
      );
    });
    test('離線與 server 同值(ours==theirs)→ 無衝突', () {
      expect(
        rebaseMerge({'title': 'A'}, {'title': 'B'}, {'title': 'B'}),
        isEmpty,
      );
    });
    test('三方不同 → 衝突欄位', () {
      expect(rebaseMerge({'title': 'A'}, {'title': 'B'}, {'title': 'C'}), [
        'title',
      ]);
    });
    test('多欄位混合 → 只回衝突欄位', () {
      final r = rebaseMerge(
        {'title': 'A', 'description': 'x'},
        {'title': 'B', 'description': 'y'},
        {'title': 'A', 'description': 'z'},
      );
      expect(r, ['description']);
    });
    test('base==null → 無衝突(降級 last-write-wins)', () {
      expect(rebaseMerge(null, {'title': 'B'}, {'title': 'C'}), isEmpty);
    });
    test('[C1] int vs double 同值 → 不誤判衝突', () {
      expect(rebaseMerge({'min': 5}, {'min': 7}, {'min': 5.0}), isEmpty);
    });
    test('使用者沒改的欄位(ours==base)即使 server 改了也不算衝突', () {
      // ours full-form 重送整包,但只 title 真的改;desc 與 base 相同(使用者沒碰)。
      // server 改了 desc(A→Y);title server 沒動。預期:皆非衝突。
      final r = rebaseMerge(
        {'title': 'A', 'desc': 'X'},
        {'title': 'A2', 'desc': 'X'},
        {'title': 'A', 'desc': 'Y'},
      );
      expect(r, isEmpty);
    });
    test('使用者沒改該欄(ours==base)但三方值都不同 → 仍非衝突(以使用者意圖為準)', () {
      // ours==base(沒改)→ 短路非衝突,不論 theirs 為何。
      final r = rebaseMerge(
        {'title': 'A', 'desc': 'X'},
        {'title': 'A2', 'desc': 'X'},
        {'title': 'A', 'desc': 'Y'},
      );
      // desc:ours==base==X(沒改)→ 不衝突;title:theirs==base==A(server 沒動)→ 不衝突。
      expect(r, isEmpty);
    });
  });

  group('rebaseMerge 清單與物件', () {
    Map<String, dynamic> roundTrip(Map<String, dynamic> v) =>
        (jsonDecode(jsonEncode(v)) as Map).cast<String, dynamic>();

    test('持久化往返後的清單與物件與原值相同 → 不算改動', () {
      final base = {
        'shares': [
          {'memberId': 'm1', 'value': 1},
          {'memberId': 'm2', 'value': 2},
        ],
        'meta': {
          'tags': ['a', 'b'],
          'rate': 1,
        },
      };
      final ours = roundTrip({...base, 'title': '晚餐'});
      final theirs = roundTrip({
        ...base,
        'meta': {
          'tags': ['a', 'b'],
          'rate': 1.0,
        },
        'title': '午餐',
      });
      expect(rebaseMerge({...base, 'title': '早餐'}, ours, theirs), ['title']);
      expect(dirtyFields(roundTrip(base), ours), {'title'});
    });

    test('清單內容雙方改成不同值 → 衝突', () {
      final base = {
        'shares': [
          {'memberId': 'm1', 'value': 1},
        ],
      };
      final ours = roundTrip({
        'shares': [
          {'memberId': 'm1', 'value': 2},
        ],
      });
      final theirs = roundTrip({
        'shares': [
          {'memberId': 'm1', 'value': 3},
        ],
      });
      expect(rebaseMerge(base, ours, theirs), ['shares']);
    });

    test('清單雙方改成相同內容 → 無衝突', () {
      final base = {
        'shares': ['m1'],
      };
      final ours = roundTrip({
        'shares': ['m1', 'm2'],
      });
      final theirs = roundTrip({
        'shares': ['m1', 'm2'],
      });
      expect(rebaseMerge(base, ours, theirs), isEmpty);
    });
  });

  group('rebaseMerge 欄位組', () {
    const groups = [
      {'amount', 'currency', 'splitMode'},
    ];

    test('雙方各改組內不同欄位 → 整組算衝突', () {
      expect(
        rebaseMerge(
          {'amount': 100, 'currency': 'JPY', 'splitMode': 'equal'},
          {'amount': 200, 'currency': 'JPY', 'splitMode': 'equal'},
          {'amount': 100, 'currency': 'TWD', 'splitMode': 'equal'},
          groups: groups,
        ),
        unorderedEquals(['amount', 'currency', 'splitMode']),
      );
    });

    test('只有一方改到組內欄位 → 無衝突', () {
      expect(
        rebaseMerge(
          {'amount': 100, 'currency': 'JPY', 'title': 'A'},
          {'amount': 200, 'currency': 'JPY', 'title': 'A'},
          {'amount': 100, 'currency': 'JPY', 'title': 'B'},
          groups: groups,
        ),
        isEmpty,
      );
    });

    test('雙方把整組改成相同值 → 無衝突', () {
      expect(
        rebaseMerge(
          {'amount': 100, 'currency': 'JPY'},
          {'amount': 200, 'currency': 'TWD'},
          {'amount': 200, 'currency': 'TWD'},
          groups: groups,
        ),
        isEmpty,
      );
    });

    test('組外欄位照逐欄規則', () {
      expect(
        rebaseMerge(
          {'amount': 100, 'currency': 'JPY', 'title': 'A'},
          {'amount': 100, 'currency': 'JPY', 'title': 'B'},
          {'amount': 100, 'currency': 'TWD', 'title': 'C'},
          groups: groups,
        ),
        ['title'],
      );
    });
  });

  group('dirtyFields', () {
    test('只回 ours 與 base 不同的欄位', () {
      expect(
        dirtyFields({'title': 'A', 'desc': 'X'}, {'title': 'A2', 'desc': 'X'}),
        {'title'},
      );
    });
    test('base==null → 全部欄位視為 dirty(降級)', () {
      expect(dirtyFields(null, {'title': 'A', 'desc': 'X'}), {'title', 'desc'});
    });
    test('[C1] int vs double 同值 → 不算 dirty', () {
      expect(dirtyFields({'min': 5}, {'min': 5.0}), isEmpty);
    });
    test('全相同 → 空集合', () {
      expect(dirtyFields({'title': 'A'}, {'title': 'A'}), isEmpty);
    });
  });

  group('extractEntryFields', () {
    final days = [
      {
        'dayNum': 1,
        'timeline': [
          {
            'id': 7,
            'title': '舊標題',
            'description': 'd',
            'startTime': '09:00',
            'endTime': '10:00',
            'version': 3,
          },
        ],
      },
    ];
    test('找到 entry → 取指定欄位 + version(camelCase)', () {
      final r = extractEntryFields(days, 7, ['title', 'startTime']);
      expect(r, {'title': '舊標題', 'startTime': '09:00', 'version': 3});
    });
    test('找不到 entry → null', () {
      expect(extractEntryFields(days, 999, ['title']), isNull);
    });
    test('cached 非 List → null', () {
      expect(extractEntryFields(null, 7, ['title']), isNull);
    });
  });

  group('extractNoteFields', () {
    final notes = {
      'pretripNotes': [
        {'id': 5, 'content': '舊內容', 'version': 2},
      ],
    };
    test('找到 note row → 取欄位 + version', () {
      final r = extractNoteFields(notes, 'pretripNotes', 5, ['content']);
      expect(r, {'content': '舊內容', 'version': 2});
    });
    test('段不存在 → null', () {
      expect(extractNoteFields(notes, 'flights', 5, ['content']), isNull);
    });
  });
}
