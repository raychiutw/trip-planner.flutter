// 守門：lib/ 呼叫的 API 方法與路徑，必須存在於正式版的端點清單 test/fixtures/api-operations.json。
// 清單過期時 CI 會發 warning（tool/check-api-contract.sh），更新方式：
//   curl -fsS https://trip-planner-api-production.lean-lean.workers.dev/openapi.json \
//     | jq '[.paths|to_entries[]|.key as $p|.value|keys[]|select(. != "parameters")|"\(ascii_upcase) \($p)"]|sort' \
//     > test/fixtures/api-operations.json
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/expense_ledger.dart';
import 'package:tripline/models/note_section.dart';

import '../helpers/api_call_scanner.dart';

/// 只能是這幾個值的動態片段，展開後逐一比對。
final _enumValues = {
  'section.name': [for (final s in NoteSection.values) s.name],
  'op.collection.path': [for (final c in LedgerCollection.values) c.path],
};

final _known =
    (jsonDecode(File('test/fixtures/api-operations.json').readAsStringSync())
            as List)
        .cast<String>();

const _client = 'final ApiClient _client;';

/// [code] 放進一個類別後掃到的內容；看不懂的是「看不懂」。
List<String> _scan(String code, {String path = 'lib/api/x.dart'}) => [
  for (final call in scanApiCalls(
    'class X { $code }',
    path: path,
    enumValues: _enumValues,
  ))
    if (call.unreadable != null) '看不懂' else ...call.operations,
];

void main() {
  final calls = [
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        ...scanApiCalls(
          file.readAsStringSync(),
          path: file.path.replaceAll(r'\', '/'),
          enumValues: _enumValues,
        ),
  ];

  test('lib/ 呼叫的端點都存在於正式版', () {
    expect([for (final call in calls) ...problemsOf(call, _known)], isEmpty);
  });

  test('真的掃得到各種呼叫（不是空掃）', () {
    expect(
      {for (final call in calls) ...call.operations},
      containsAll([
        'GET /my-trips', // getStream
        'GET /trips/{}/segments', // 路徑經由私有方法的參數傳入
        'DELETE /account/sessions/{}',
        'POST /trips/{}/days/{}/entries', // sendMutation
        'PATCH /trips/{}/notes/{=pretrip}/{}', // enum 片段
        'PUT /trips/{}/{=expense-members}/{}', // 方法與路徑都是動態的
        'GET /trips/{}/ledger', // 離線重抓
        'POST /oauth/token', // Dio
        '* /oauth/authorize', // 在瀏覽器開啟的網址
      ]),
    );
  });

  group('認得的寫法', () {
    for (final (name, code, expected) in [
      ('固定路徑', "f() => _client.get('/trips');", ['GET /trips']),
      (
        '動態片段、換行與註解',
        r"f(id, day) => _client /* x */ .put( // '/docs'"
            '\n'
            r"'/trips/${Uri.encodeComponent(id)}/days/$day');",
        ['PUT /trips/{}/days/{}'],
      ),
      (
        '巢狀括號',
        r"f(a) => _client.delete('/trips/${Uri.encodeComponent(g(a ?? (b)))}');",
        ['DELETE /trips/{}'],
      ),
      (
        '字串相接',
        "f(id) => _client.post('/trips/' + Uri.encodeComponent(id) + '/docs');",
        ['POST /trips/{}/docs'],
      ),
      (
        '相鄰字串',
        r"f(int id) => _client.patch('/trips/' '$id' '/docs');",
        ['PATCH /trips/{}/docs'],
      ),
      (
        '區域變數',
        r"f(id) { final p = '/trips/$id'; return _client.get('$p/docs'); }",
        ['GET /trips/{}/docs'],
      ),
      (
        '條件式',
        "f(a) => _client.get(a ? '/trips' : '/docs');",
        ['GET /trips', 'GET /docs'],
      ),
      ('query 不算路徑', r"f(a) => _client.get('/trips?all=$a');", ['GET /trips']),
      (
        'null-aware 與 cascade',
        "f() { _client?.get('/a'); _client..post('/b')..put('/c'); }",
        ['GET /a', 'POST /b', 'PUT /c'],
      ),
      (
        '私有方法的參數',
        "f() => _g('/a'); h() => _g('/b'); _g(String path) => _client.get(path);",
        ['GET /a', 'GET /b'],
      ),
      (
        '具名參數',
        "f() => _g(path: '/a'); _g({required String path}) => _client.get(path);",
        ['GET /a'],
      ),
      (
        'sendMutation 的 switch',
        "f(a) => _client.sendMutation(switch (a) { 1 => 'PUT', _ => 'PATCH' }, '/a');",
        ['PUT /a', 'PATCH /a'],
      ),
      (
        '離線重抓',
        r"f(id) => (path: '/trips/$id/docs', query: null);",
        ['GET /trips/{}/docs'],
      ),
      ('快取鍵', "f() => cacheKeyFor('GET', '/docs');", ['GET /docs']),
      (
        'enum 片段逐一展開',
        r"f(section) => _client.get('/n/${section.name}');",
        [
          'GET /n/{=flights}',
          'GET /n/{=lodgings}',
          'GET /n/{=reservations}',
          'GET /n/{=pretrip}',
          'GET /n/{=emergency}',
        ],
      ),
    ]) {
      test(name, () => expect(_scan('$_client $code'), expected));
    }

    test('畫面直接從 provider 取得 client', () {
      const code =
          "f(ref) => ref.read(apiClientProvider).get('/docs'); "
          "g(ref) { final c = ref.read(apiClientProvider); c.post('/docs'); }";
      expect(_scan(code, path: 'lib/features/x.dart'), [
        'GET /docs',
        'POST /docs',
      ]);
    });

    for (final (name, code) in [
      ('有前綴的 Dio', "f() => dio.Dio().put('/docs');"),
      ('當場建的 Dio', "f() => Dio().put('/docs');"),
      ('自己建的 Dio', "f() { final d = Dio(); d.put('/docs'); }"),
      ('this.', "final ApiClient _client; f() => this._client.put('/docs');"),
      ('別的物件的欄位', "final ApiClient _client; f(x) => x._client.put('/docs');"),
      (
        'listenManual 的回呼',
        "f(ref) => ref.listenManual(apiClientProvider, (_, c) { c.put('/docs'); });",
      ),
    ]) {
      test('認得 client 的來源：$name', () => expect(_scan(code), ['PUT /docs']));
    }

    test('OAuth 的完整網址', () {
      expect(
        _scan(
          r"f() => Uri.parse('$_origin/api/oauth/docs');",
          path: 'lib/api/oauth/oauth_repository.dart',
        ),
        ['* /oauth/docs'],
      );
    });

    test('畫面的路由路徑不是 API', () {
      expect(
        _scan("f(c) => c.push('/trips/docs');", path: 'lib/features/x.dart'),
        isEmpty,
      );
    });
  });

  group('看不懂的寫法要轉紅', () {
    for (final (name, code) in [
      ('沒見過的函式組成的片段', r"f(t) => _client.get('/trips/${key(t)}');"),
      ('沒登記的屬性', r"f(t) => _client.get('/trips/${t.key}');"),
      ('片段裡混了文字', r"f(t) => _client.get('/trips$t');"),
      ('片段是條件式裡的物件', r"f(t) => _client.get('/trips/${t ?? u}');"),
      ('公開方法的參數', 'f(String path) => _client.get(path);'),
      (
        '私有方法當成值傳出去',
        "f(l) => l.map(_g); h() => _g('/a'); _g(String path) => _client.get(path);",
      ),
      ('沒有人呼叫的私有方法', '_g(String path) => _client.get(path);'),
      ('會被改掉的變數', "f() { var p = '/a'; p = '/b'; return _client.get(p); }"),
      ('別處算出的路徑', 'f() => _client.get(paths.docs);'),
      (
        'replaceAll',
        "f(id) => _client.get('/trips/:id'.replaceAll(':id', id));",
      ),
      ('把方法當成值', 'f() => _client.get;'),
      ('把 client 換個名字', "f() { final c = _client; return c.get('/a'); }"),
      ('把 client 傳出去', 'f() => send(_client);'),
      ('沒見過的方法', "f() => _client.fetch('/a');"),
      ('看不懂的 HTTP 方法', "f(m) => _client.sendMutation(m, '/a');"),
    ]) {
      test(name, () => expect(_scan('$_client $code'), contains('看不懂')));
    }

    for (final (name, code) in [
      ('自己建的 Dio 換個方法', "f() { final d = Dio(); d.fetch('/a'); }"),
      ('getter', 'ApiClient get _api => ref.read(apiClientProvider);'),
      ('公開的 client 欄位', 'final ApiClient client;'),
      ('存進沒寫型別的欄位', 'X({Dio? dio}) : _h = dio ?? Dio(); final _h;'),
      ('先把 /api 存起來', r"f() { final base = '$origin/api'; }"),
      ('回呼是別的函式', 'f(ref) => ref.listen(apiClientProvider, g);'),
      (
        '參數先改過再送出',
        "f() => _g('/a'); _g(String p) { p = other; return _client.get(p); } "
            'final ApiClient _client;',
      ),
      ('map 裡的路徑', "f() => {'path': '/my-trips'};"),
      ('回傳 client 的函式', 'ApiClient _c() => x;'),
      ('轉型成 client', "f(x) => (x as ApiClient).get('/a');"),
      ('替 client 加方法', "} extension E on ApiClient { f() => put('/a');"),
      ('provider 讀出的方法當成值', 'f(ref) => ref.read(apiClientProvider).get;'),
      ('provider 讀出後傳出去', 'f(ref) => send(ref.read(apiClientProvider));'),
      ('provider 本身傳出去', 'f() => send(apiClientProvider);'),
      ('沒有走 client 的路徑', "f() => _send('PUT', '/trips');"),
      ('不是 GET 的快取鍵', "f() => cacheKeyFor('PUT', '/trips');"),
      (
        '用 baseUrl 組網址',
        r"final ApiClient _client; f() => Uri.parse('${_client.baseUrl}/a');",
      ),
      (
        '用 options.baseUrl 組網址',
        r"final Dio _dio; f() => Uri.parse('${_dio.options.baseUrl}/a');",
      ),
      ('看不出方法的完整網址', r"f() => http.delete(Uri.parse('$o/api/trips'));"),
    ]) {
      test(name, () => expect(_scan(code), contains('看不懂')));
    }

    test('畫面自己拿 client', () {
      const path = 'lib/features/x.dart';
      expect(_scan('final ApiClient client;', path: path), contains('看不懂'));
      expect(_scan('f() { final d = Dio(); }', path: path), contains('看不懂'));
      expect(
        _scan(
          "late ProviderSubscription<ApiClient> _s; f() => _s.read().get('/a');",
          path: path,
        ),
        ['看不懂'],
      );
    });

    test('Dio 也一樣', () {
      expect(
        _scan("final Dio _dio; f() => _dio.request('/a');"),
        contains('看不懂'),
      );
    });
  });

  group('比對端點清單', () {
    const known = [
      'GET /api/trips/{id}',
      'GET /api/trips/{id}/notes/flights',
      'PATCH /api/entries/{eid}',
    ];
    List<String> problems(String op) =>
        problemsOf(ApiCall('x.dart:1', {op}), known);

    test('方法與路徑都相同才算存在', () {
      expect(problems('GET /trips/{}'), isEmpty);
      expect(problems('* /trips/{}'), isEmpty);
      expect(problems('GET /trips/{}/notes/{=flights}'), isEmpty);
      expect(problems('PATCH /entries/{=batch}'), isEmpty);
    });

    for (final (name, op) in [
      ('錯的方法', 'PUT /trips/{}'),
      ('已退役的路徑', 'GET /trips/{}/docs'),
      ('固定片段不可當成參數', 'PATCH /entries/batch'),
      ('動態片段不可當成固定片段', 'GET /trips/{}/notes/{}'),
      ('enum 有清單沒有的值', 'GET /trips/{}/notes/{=docs}'),
    ]) {
      test(name, () => expect(problems(op), ['x.dart:1 正式版沒有 $op']));
    }

    test('看不懂也是問題', () {
      expect(problemsOf(ApiCall.unreadable('x.dart:1', '原因'), known), [
        'x.dart:1 看不懂：原因',
      ]);
    });
  });
}
