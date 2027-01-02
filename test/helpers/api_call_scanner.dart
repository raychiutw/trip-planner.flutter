import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// 程式碼裡的一個 API 呼叫。
class ApiCall {
  ApiCall(this.at, this.operations) : unreadable = null;
  ApiCall.unreadable(this.at, this.unreadable) : operations = const {};

  /// `檔案:行號`。
  final String at;

  /// 可能送出的 `方法 路徑`；方法是 `*` 表示只看得出路徑。
  /// 路徑的動態片段是 `{}`，列得出所有值的片段（enum）展開成一個值一條 `{=值}`。
  final Set<String> operations;

  /// 看不懂的原因；看得懂時是 null。
  final String? unreadable;

  @override
  String toString() => '$at ${unreadable ?? operations.join('、')}';
}

/// [call] 裡不存在於 [known]（`GET /api/trips/{id}` 的清單）的部分；看不懂也算問題。
List<String> problemsOf(ApiCall call, Iterable<String> known) => [
  if (call.unreadable case final reason?) '${call.at} 看不懂：$reason',
  for (final op in call.operations)
    if (!known.any((k) => _matches(op, k))) '${call.at} 正式版沒有 $op',
];

/// 固定片段只能對固定片段、動態片段只能對參數：`/entries/batch` 不可當成 `/entries/{eid}`。
/// enum 的值（`{=值}`）兩者都可以，因為它實際送出的就是那個值。
bool _matches(String operation, String known) {
  final [method, path] = operation.split(' ');
  final [knownMethod, knownPath] = known.split(' ');
  if (method != '*' && method != knownMethod) return false;
  final actual = '/api$path'.split('/');
  final expected = knownPath.split('/');
  return actual.length == expected.length &&
      [
        for (var i = 0; i < actual.length; i++)
          switch (actual[i]) {
            '{}' => expected[i].startsWith('{'),
            final s when s.startsWith('{=') =>
              expected[i].startsWith('{') || s == '{=${expected[i]}}',
            final s => s == expected[i],
          },
      ].every((same) => same);
}

const _methods = {
  'get': 'GET',
  'getStream': 'GET',
  'getTextStream': 'GET',
  'head': 'HEAD',
  'post': 'POST',
  'put': 'PUT',
  'patch': 'PATCH',
  'delete': 'DELETE',
};

/// `ApiClient` 與 `Dio` 上不會自己帶路徑送出請求的成員。
/// 沒列在這裡、不在 [_methods]、也不是 `sendMutation` 的一律當成看不懂。
const _harmless = {
  'currentId',
  'flushQueue',
  'notAdopted',
  'options',
  'queueFlushRequests',
  'resolveConflictFixed',
  'resolveConflictKeepOurs',
  'resolveConflictKeepTheirs',
  'resolveConflictMergeTheirs',
};

/// 找出 [source] 裡所有 API 呼叫。解析語法樹，不比對文字，所以換行、註解與巢狀括號都不影響。
///
/// 認得的來源：`ApiClient`／`Dio` 的方法、離線重抓的 `(path: …)`、快取鍵，以及 OAuth 的完整網址。
/// `ApiClient`、`Dio`、`apiClientProvider` 用在沒登記的地方也算看不懂，例如畫面自己宣告、換個名字。
/// `lib/api/` 裡其餘以 `/` 開頭的字串同樣算看不懂；正規表示式、建置參數與 cache_keys.dart 的前綴除外。
///
/// 沒有型別資訊，所以看不到：以 `client:` 傳給沒寫參數型別的函式、不經 dio 的其他 HTTP 套件、
/// 用 `Options(method:)` 改掉的方法、沒寫型別的 `ProviderSubscription`、沒寫型別又被別的檔案拿去用的 client，
/// 以及用 `pathSegments` 組的網址。
/// [enumValues] 是列得出所有值的片段：程式碼文字 → 所有值。
List<ApiCall> scanApiCalls(
  String source, {
  required String path,
  Map<String, List<String>> enumValues = const {},
}) {
  final unit = parseString(content: source, path: path).unit;
  final names = _ClientNames();
  unit.accept(names);
  final scanner = _Scanner(
    unit,
    path: path,
    clients: names.found,
    subscriptions: names.subscriptions,
    enumValues: enumValues,
  );
  unit.accept(scanner);
  return scanner.calls;
}

class _Unreadable implements Exception {
  _Unreadable(this.reason);
  final String reason;
}

const _clientTypes = {'ApiClient', 'Dio'};

bool _isClientType(TypeAnnotation? type) =>
    type is NamedType && _clientTypes.contains(type.name.lexeme);

bool _isSubscription(TypeAnnotation? type) =>
    type is NamedType &&
    type.name.lexeme == 'ProviderSubscription' &&
    (type.typeArguments?.arguments.any(_isClientType) ?? false);

bool _takesProvider(MethodInvocation e, Set<String> methods) =>
    methods.contains(e.methodName.name) &&
    e.argumentList.arguments.any(
      (a) => a is SimpleIdentifier && a.name == 'apiClientProvider',
    );

bool _isConstructor(Expression? e) =>
    e is MethodInvocation && _clientTypes.contains(e.methodName.name);

/// 值是 client 的呼叫：`ref.read(apiClientProvider)` 或 `Dio()`。
bool _makesClient(Expression? e) =>
    _isConstructor(e) ||
    (e is MethodInvocation && _takesProvider(e, const {'read', 'watch'}));

/// 檔案裡值是 client 的變數、欄位與參數名稱。
class _ClientNames extends RecursiveAstVisitor<void> {
  final found = <String>{};

  /// `ProviderSubscription<ApiClient>` 的名稱；讀得到 client，所以只能關掉。
  final subscriptions = <String>{};

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final list = node.parent;
    if ((list is VariableDeclarationList && _isClientType(list.type)) ||
        _makesClient(node.initializer)) {
      found.add(node.name.lexeme);
    }
    if (list is VariableDeclarationList && _isSubscription(list.type)) {
      subscriptions.add(node.name.lexeme);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final p in node.parameters) {
      if (_isClientType(p.type)) found.add(p.name!.lexeme);
    }
    super.visitFormalParameterList(node);
  }

  /// `ref.listen(apiClientProvider, (前一個, 現在) {…})` 的回呼參數。
  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_takesProvider(node, _listens)) {
      for (final callback
          in node.argumentList.arguments.whereType<FunctionExpression>()) {
        found.addAll([
          for (final p in callback.parameters!.parameters)
            if (p.name!.lexeme != '_') p.name!.lexeme,
        ]);
      }
    }
    super.visitMethodInvocation(node);
  }
}

const _listens = {'listen', 'listenManual'};

class _Scanner extends RecursiveAstVisitor<void> {
  _Scanner(
    this.unit, {
    required this.path,
    required this.clients,
    required this.subscriptions,
    required this.enumValues,
  });

  final CompilationUnit unit;
  final String path;
  final Set<String> clients;
  final Set<String> subscriptions;
  final Map<String, List<String>> enumValues;
  final calls = <ApiCall>[];

  /// 已算進某個呼叫的字串。
  final _used = <AstNode>{};

  /// 傳輸層與離線佇列：路徑都是呼叫端給的，已在呼叫端檢查，這裡只看裡面的字串。
  bool get _isTransport => const {
    'lib/api/api_client.dart',
    'lib/api/cache/offline_sync_engine.dart',
    'lib/api/cache/optimistic_cache.dart',
  }.contains(path);

  bool get _inApi => path.startsWith('lib/api/');

  /// cache_keys.dart 的字串是快取失效的前綴比對，不是呼叫。
  bool get _checksStrings => _inApi && path != 'lib/api/cache/cache_keys.dart';

  String _at(AstNode node) =>
      '$path:${unit.lineInfo.getLocation(node.offset).lineNumber}';

  void _add(AstNode at, List<String> Function() operations) {
    try {
      calls.add(ApiCall(_at(at), operations().toSet()));
    } on _Unreadable catch (e) {
      calls.add(ApiCall.unreadable(_at(at), e.reason));
    }
  }

  @override
  void visitCompilationUnit(CompilationUnit node) {
    super.visitCompilationUnit(node);
    if (_checksStrings) node.accept(_LeftoverStrings(this));
  }

  void _unknown(AstNode node) =>
      _add(node, () => throw _Unreadable('沒見過的用法 ${node.parent?.toSource()}'));

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_makesClient(node)) _use(node);
    if (node.target == null && node.methodName.name == 'cacheKeyFor') {
      final [method, path, ...] = node.argumentList.arguments;
      if (method is SimpleStringLiteral && path is StringLiteral) {
        _add(node, () {
          if (method.value != 'GET') throw _Unreadable('只有 GET 有快取');
          return _combine(['GET'], path);
        });
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitNamedType(NamedType node) {
    super.visitNamedType(node);
    if (_isTransport || !_isClientType(node)) return;
    final parent = node.parent;
    final known = switch (parent) {
      // 公開欄位會被別的檔案拿去用，這裡看不到
      VariableDeclarationList(parent: FieldDeclaration(), :final variables) =>
        _inApi && variables.every((v) => v.name.lexeme.startsWith('_')),
      VariableDeclarationList() || FormalParameter() => _inApi,
      TypeArgumentList(parent: NamedType(:final name)) =>
        name.lexeme == 'ProviderSubscription',
      TypeArgumentList(parent: MethodInvocation(:final methodName)) =>
        _inApi && methodName.name == 'Provider',
      _ => false,
    };
    if (!known) _unknown(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final parent = node.parent;
    if (node.name == 'apiClientProvider') {
      final call = parent?.parent;
      final known =
          parent is Combinator ||
          (parent is ArgumentList &&
              call is MethodInvocation &&
              (_makesClient(call) ||
                  (_takesProvider(call, _listens) &&
                      parent.arguments.any((a) => a is FunctionExpression))));
      if (!known) _unknown(node);
      return;
    }
    if (subscriptions.contains(node.name)) {
      final known =
          (parent is MethodInvocation && parent.methodName.name == 'close') ||
          (parent is AssignmentExpression && parent.leftHandSide == node);
      if (!known) _unknown(node);
      return;
    }
    if (!clients.contains(node.name)) return;
    switch (parent) {
      // `this._client`、`widget.client`
      case PropertyAccess() when parent.propertyName == node:
        _use(parent);
      case PrefixedIdentifier() when parent.identifier == node:
        _use(parent);
      // 同名的方法、建構式參數的名稱
      case MethodInvocation() when parent.methodName == node:
      case Label():
      case ConstructorFieldInitializer() when parent.fieldName == node:
        break;
      default:
        _use(node);
    }
  }

  /// [client] 是值為 `ApiClient`／`Dio` 的運算式；看它被拿去做什麼。
  void _use(Expression client) {
    if (_isTransport) return;
    final parent = client.parent;
    switch (parent) {
      case MethodInvocation() when parent.target == client:
        _request(parent);
      case CascadeExpression() when parent.target == client:
        for (final section in parent.cascadeSections) {
          section is MethodInvocation ? _request(section) : _unknown(section);
        }
      case PrefixedIdentifier(:final identifier) when parent.prefix == client:
        if (!_isHarmless(parent, identifier.name)) _unknown(client);
      case PropertyAccess(:final propertyName) when parent.target == client:
        if (!_isHarmless(parent, propertyName.name)) _unknown(client);
      // 存進有寫型別的欄位、交給 repository 的 `client:`
      case ConstructorFieldInitializer(:final fieldName)
          when clients.contains(fieldName.name):
      case BinaryExpression(
            parent: ConstructorFieldInitializer(:final fieldName),
          )
          when clients.contains(fieldName.name):
      case NamedArgument(:final name) when name.lexeme == 'client':
        break;
      case VariableDeclaration() when _makesClient(client):
        if (_isConstructor(client) && !_inApi) _unknown(client);
      // provider 建立 client
      case ExpressionFunctionBody()
          when path == 'lib/api/providers.dart' && _isConstructor(client):
        break;
      default:
        _unknown(client);
    }
  }

  /// `options` 只能用來設定，讀 `options.baseUrl` 可能是要自己組網址。
  static bool _isHarmless(Expression access, String member) {
    if (!_harmless.contains(member)) return false;
    final outer = access.parent?.parent;
    return member != 'options' ||
        (outer is AssignmentExpression && outer.leftHandSide == access.parent);
  }

  void _request(MethodInvocation node) {
    final name = node.methodName.name;
    if (_harmless.contains(name)) return;
    _add(node, () {
      final args = [
        for (final a in node.argumentList.arguments)
          if (a is Expression) a,
      ];
      if (name == 'sendMutation' && args.length >= 2) {
        return _combine(_values(args[0]), args[1]);
      }
      final method = _methods[name];
      if (method == null || args.isEmpty) throw _Unreadable(node.toSource());
      return _combine([method], args.first);
    });
  }

  @override
  void visitRecordLiteral(RecordLiteral node) {
    for (final field in node.fields) {
      if (!_isTransport &&
          field is RecordLiteralNamedField &&
          field.name.lexeme == 'path') {
        _add(field, () => _combine(['GET'], field.fieldExpression));
      }
    }
    super.visitRecordLiteral(node);
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    _absoluteUrl(node);
    super.visitStringInterpolation(node);
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _absoluteUrl(node);

  /// 含 `/api/` 的完整網址看不出方法，只有 OAuth（在瀏覽器開啟、簽 DPoP proof）可以這樣寫。
  void _absoluteUrl(StringLiteral node) {
    final setsBaseUrl =
        node.parent is AssignmentExpression && (_isTransport || _inApi);
    if (RegExp(r'''/api['"]+$''').hasMatch(node.toSource()) && !setsBaseUrl) {
      return _unknown(node);
    }
    if (node.parent is Directive || !node.toSource().contains('/api/')) return;
    _used.add(node);
    _add(node, () {
      if (path != 'lib/api/oauth/oauth_repository.dart') {
        throw _Unreadable('完整網址看不出方法：${node.toSource()}');
      }
      if (node is! StringInterpolation) {
        return ['* ${_afterApi(_values(node).single)}'];
      }
      // 網域可以是任何變數，只解析 /api/ 之後的片段
      final before = node.elements.takeWhile(
        (p) => !(p is InterpolationString && p.value.contains('/api/')),
      );
      final rest = node.elements.skip(before.length);
      return [
        for (final url in _product(rest.map(_element))) '* ${_afterApi(url)}',
      ];
    });
  }

  static String _afterApi(String url) =>
      _checked(url.substring(url.indexOf('/api/') + 4));

  List<String> _element(InterpolationElement part) => switch (part) {
    InterpolationString(:final value) => [value],
    InterpolationExpression(:final expression) => _values(
      expression,
      inPath: true,
    ),
  };

  List<String> _combine(List<String> methods, Expression pathExpression) {
    const known = {'GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE'};
    final paths = [for (final p in _values(pathExpression)) _checked(p)];
    return [
      for (final method in methods)
        for (final p in paths)
          known.contains(method)
              ? '$method $p'
              : throw _Unreadable('方法是 $method'),
    ];
  }

  /// 去掉 query；每一段必須整段固定或整段動態，混在一起就看不出實際路徑。
  static String _checked(String path) {
    final p = path.split('?').first;
    final whole = RegExp(r'^(\{(=[^{}]*)?\}|[^{}]+)$');
    if (!p.startsWith('/') ||
        !p.substring(1).split('/').every(whole.hasMatch)) {
      throw _Unreadable('路徑是 $path');
    }
    return p;
  }

  static List<String> _product(Iterable<List<String>> parts) => parts.fold(
    [''],
    (all, options) => [
      for (final head in all)
        for (final option in options) '$head$option',
    ],
  );

  /// [e] 可能的字串值。[inPath] 為 true 時，參數與 `Uri.encodeComponent` 是動態片段 `{}`。
  List<String> _values(Expression e, {bool inPath = false}) {
    List<String> sub(Expression x, {bool? path}) =>
        _values(x, inPath: path ?? inPath);
    if (e is StringLiteral) _used.add(e);
    if (enumValues[e.toSource()] case final values? when inPath) {
      return [for (final v in values) '{=$v}'];
    }
    return switch (e) {
      SimpleStringLiteral(:final value) => [value],
      AdjacentStrings(:final strings) => _product(strings.map(sub)),
      StringInterpolation(:final elements) => _product(elements.map(_element)),
      ParenthesizedExpression(:final expression) => sub(expression),
      BinaryExpression(:final leftOperand, :final rightOperand)
          when e.operator.lexeme == '+' =>
        _product([sub(leftOperand, path: true), sub(rightOperand, path: true)]),
      ConditionalExpression(:final thenExpression, :final elseExpression) => [
        ...sub(thenExpression),
        ...sub(elseExpression),
      ],
      SwitchExpression(:final cases) => [
        for (final c in cases) ...sub(c.expression),
      ],
      MethodInvocation() when inPath && _isEncode(e) => const ['{}'],
      SimpleIdentifier() => _variable(e, inPath: inPath),
      _ => throw _Unreadable(e.toSource()),
    };
  }

  static bool _isEncode(MethodInvocation e) =>
      e.target?.toSource() == 'Uri' && e.methodName.name == 'encodeComponent';

  /// 區域變數看它的初始值；私有方法的參數看每個呼叫端傳什麼。
  List<String> _variable(SimpleIdentifier id, {required bool inPath}) {
    for (AstNode? node = id.parent; node != null; node = node.parent) {
      if (node is Block) {
        for (final statement in node.statements) {
          if (statement is! VariableDeclarationStatement) continue;
          final list = statement.variables;
          for (final v in list.variables) {
            if (v.name.lexeme != id.name) continue;
            final initializer = v.initializer;
            if (initializer == null || !(list.isFinal || list.isConst)) {
              throw _Unreadable('${id.name} 的值可能會變');
            }
            // 變數本身是編碼過的片段時，只能用在路徑裡
            return _values(initializer, inPath: inPath);
          }
        }
      }
      final parameters = switch (node) {
        FunctionExpression(:final parameters) => parameters,
        MethodDeclaration(:final parameters) => parameters,
        _ => null,
      };
      final parameter = parameters?.parameters
          .where((p) => p.name?.lexeme == id.name)
          .firstOrNull;
      if (parameter == null) continue;
      if (inPath) return const ['{}'];
      final changes = _Assignments(id.name);
      node.accept(changes);
      if (changes.found) throw _Unreadable('${id.name} 的值可能會變');
      final name = switch (node) {
        MethodDeclaration(:final name) => name.lexeme,
        FunctionExpression(:final FunctionDeclaration parent) =>
          parent.name.lexeme,
        _ => '',
      };
      if (!name.startsWith('_')) {
        throw _Unreadable('${id.name} 由檔案外傳入');
      }
      return _fromCallers(name, parameters!, parameter);
    }
    throw _Unreadable('找不到 ${id.name} 的值');
  }

  List<String> _fromCallers(
    String function,
    FormalParameterList parameters,
    FormalParameter parameter,
  ) {
    final uses = _Uses(function);
    unit.accept(uses);
    if (uses.calls.isEmpty || uses.passedAround) {
      throw _Unreadable('看不到 $function 的所有呼叫');
    }
    final index = parameters.parameters
        .where((p) => p.isPositional)
        .toList()
        .indexOf(parameter);
    return [
      for (final call in uses.calls)
        ...switch (parameter.isNamed
            ? call.argumentList.arguments
                  .whereType<NamedArgument>()
                  .where((a) => a.name.lexeme == parameter.name!.lexeme)
                  .map((a) => a.argumentExpression)
                  .firstOrNull
            : call.argumentList.arguments
                  .whereType<Expression>()
                  .elementAtOrNull(index)) {
          final argument? => _values(argument),
          null => throw _Unreadable('${call.toSource()} 沒有傳路徑'),
        },
    ];
  }
}

class _Assignments extends RecursiveAstVisitor<void> {
  _Assignments(this.name);

  final String name;
  bool found = false;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.leftHandSide.toSource() == name) found = true;
    super.visitAssignmentExpression(node);
  }
}

/// 檔案裡用到某個函式的地方。
class _Uses extends RecursiveAstVisitor<void> {
  _Uses(this.function);

  final String function;
  final calls = <MethodInvocation>[];

  /// 被當成值傳出去，看不到之後怎麼呼叫。
  bool passedAround = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name != function) return;
    final parent = node.parent;
    if (parent is MethodInvocation && parent.methodName == node) {
      calls.add(parent);
    } else {
      passedAround = true;
    }
  }
}

/// `lib/api/` 裡沒有被算進任何呼叫、卻以 `/` 開頭的字串：可能是沒掃到的呼叫。
class _LeftoverStrings extends RecursiveAstVisitor<void> {
  _LeftoverStrings(this.scanner);

  final _Scanner scanner;

  /// 正規表示式與建置參數（OAuth 回跳路徑）不是 API 路徑。
  @override
  void visitMethodInvocation(MethodInvocation node) {
    final function = [?node.target?.toSource(), node.methodName.name].join('.');
    if (const {'RegExp', 'String.fromEnvironment'}.contains(function)) return;
    super.visitMethodInvocation(node);
  }

  @override
  void visitAdjacentStrings(AdjacentStrings node) => _check(node);

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _check(node);

  @override
  void visitStringInterpolation(StringInterpolation node) => _check(node);

  void _check(StringLiteral node) {
    if (scanner._used.contains(node) || node.parent is Directive) return;
    if (!RegExp(r'''^r?['"]+/[A-Za-z$]''').hasMatch(node.toSource())) return;
    // 快取容量表（api_client.dart）的鍵是 GET 的路徑
    scanner._isTransport && node.parent is MapLiteralEntry
        ? scanner._add(node, () => scanner._combine(['GET'], node))
        : scanner._unknown(node);
  }
}
