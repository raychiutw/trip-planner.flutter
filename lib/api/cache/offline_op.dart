import 'optimistic_patchers.dart';

typedef OfflineRefetch = ({String path, Map<String, dynamic>? query});

class OfflineRebaseSpec {
  const OfflineRebaseSpec({
    required this.refetch,
    required this.pick,
    required this.ours,
    this.fieldGroups = const [],
  });
  final OfflineRefetch Function(String tripId) refetch;
  final Map<String, dynamic>? Function(
    Object? snapshot,
    Map<String, dynamic> args,
  )
  pick;
  final Map<String, dynamic> Function(Map<String, dynamic> args) ours;
  final List<Set<String>> fieldGroups;
}

class OfflineOpSpec {
  const OfflineOpSpec({
    required this.type,
    required this.cacheKey,
    required this.patch,
    this.rebase,
    this.detailCacheKey,
    this.keepWhenRejected = false,
  });
  final String type;
  final String Function(String tripId) cacheKey;
  final OptimisticPatcher patch;
  final OfflineRebaseSpec? rebase;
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
  const OfflineOp(this.spec, this.tripId, this.args);

  final OfflineOpSpec spec;
  final String tripId;
  final Map<String, dynamic> args;

  String get type => spec.type;
  String get cacheKey => spec.cacheKey(tripId);
}
