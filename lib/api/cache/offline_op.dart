import 'optimistic_patchers.dart';

typedef OfflineRefetch = ({String path, Map<String, dynamic>? query});

class OfflineRebaseSpec {
  const OfflineRebaseSpec({
    required this.refetch,
    required this.pick,
    required this.ours,
    this.fieldGroups = const [],
    this.sameScreen = const [],
    this.fits,
    this.fieldsKey,
  });
  final OfflineRefetch Function(String tripId) refetch;
  final Map<String, dynamic>? Function(
    Object? snapshot,
    Map<String, dynamic> args,
  )
  pick;
  final Map<String, dynamic> Function(Map<String, dynamic> args) ours;
  final List<Set<String>> fieldGroups;

  /// 必須取自同一個畫面的欄位；每一組都要包含在 [fieldGroups] 的某一組裡。
  final List<Set<String>> sameScreen;

  /// 分次輸入合起來的內容是否成立；null 表示不檢查。
  final bool Function(Map<String, dynamic> row)? fits;

  /// args 裡放送出欄位的鍵；null 表示欄位直接放在 args。
  final String? fieldsKey;

  /// 把 [args] 裡的修改欄位換成 [fields]（送出名稱的版本是 [wire]）。
  Map<String, dynamic> argsWith(
    Map<String, dynamic> args, {
    required Map<String, dynamic> fields,
    required Map<String, dynamic> wire,
  }) {
    if (fieldsKey case final key?) return {...args, key: wire};
    final before = ours(args);
    return {
      for (final e in args.entries)
        if (!before.containsKey(e.key)) e.key: e.value,
      ...fields,
    };
  }
}

class OfflineOpSpec {
  const OfflineOpSpec({
    required this.type,
    required this.cacheKey,
    required this.patch,
    this.rebase,
    this.pick,
    this.refetch,
    this.rowIdKey,
    this.detailCacheKey,
    this.keepWhenRejected = false,
  });
  final String type;
  final String Function(String tripId) cacheKey;
  final OptimisticPatcher patch;
  final OfflineRebaseSpec? rebase;

  /// 刪除帶版本時，取出快取裡那一筆來和畫面上的比對。
  final Map<String, dynamic>? Function(
    Object? snapshot,
    Map<String, dynamic> args,
  )?
  pick;

  /// 刪除被版本擋下而回應沒附目前內容時，重抓整包來比對；null 表示不比對。
  final OfflineRefetch Function(String tripId)? refetch;

  /// args 裡放這筆編號的鍵；同一筆是離線新增的，存好後要換成伺服器給的編號。
  final String? rowIdKey;
  final String Function(String path)? detailCacheKey;
  final bool keepWhenRejected;
}

class OfflineOpRegistry {
  OfflineOpRegistry(Iterable<OfflineOpSpec> specs) {
    for (final spec in specs) {
      if (_specs.containsKey(spec.type)) {
        throw ArgumentError.value(spec.type, 'specs', '離線操作類型重複註冊');
      }
      _specs[spec.type] = spec;
    }
  }

  final Map<String, OfflineOpSpec> _specs = {};
  OfflineOpSpec? operator [](String type) => _specs[type];
  bool contains(OfflineOpSpec spec) => identical(_specs[spec.type], spec);
}

class OfflineOp {
  const OfflineOp(this.spec, this.tripId, this.args, {this.seen});

  final OfflineOpSpec spec;
  final String tripId;
  final Map<String, dynamic> args;

  /// 操作當時畫面上那一筆的內容（camelCase）；null 表示不知道。
  final Map<String, dynamic>? seen;

  String get type => spec.type;
  String get cacheKey => spec.cacheKey(tripId);
}
