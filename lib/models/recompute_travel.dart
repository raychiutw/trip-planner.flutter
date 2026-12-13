class RecomputeTravelError {
  const RecomputeTravelError({required this.entryId, required this.message});

  factory RecomputeTravelError.fromJson(Map<String, dynamic> json) =>
      RecomputeTravelError(
        entryId: (json['entryId'] as num).toInt(),
        message: json['message'] as String? ?? '',
      );

  final int entryId;
  final String message;
}

class RecomputeTravelStats {
  const RecomputeTravelStats({
    this.pairsComputed = 0,
    this.pairsSkippedTransit = 0,
    this.pairsSkippedMissingCoords = 0,
    this.segmentsPruned = 0,
    this.sourceBreakdown = const {},
    this.modeBreakdown = const {},
    this.errorsDetail = const [],
  });

  factory RecomputeTravelStats.fromJson(Map<String, dynamic> json) =>
      RecomputeTravelStats(
        pairsComputed: _int(json['pairsComputed']),
        pairsSkippedTransit: _int(json['pairsSkippedTransit']),
        pairsSkippedMissingCoords: _int(json['pairsSkippedMissingCoords']),
        segmentsPruned: _int(json['segmentsPruned']),
        sourceBreakdown: _counts(json['sourceBreakdown']),
        modeBreakdown: _counts(json['modeBreakdown']),
        errorsDetail: (json['errorsDetail'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(RecomputeTravelError.fromJson)
            .toList(),
      );

  final int pairsComputed;
  final int pairsSkippedTransit;
  final int pairsSkippedMissingCoords;
  final int segmentsPruned;
  final Map<String, int> sourceBreakdown;
  final Map<String, int> modeBreakdown;
  final List<RecomputeTravelError> errorsDetail;

  RecomputeTravelStats plus(RecomputeTravelStats other) => RecomputeTravelStats(
    pairsComputed: pairsComputed + other.pairsComputed,
    pairsSkippedTransit: pairsSkippedTransit + other.pairsSkippedTransit,
    pairsSkippedMissingCoords:
        pairsSkippedMissingCoords + other.pairsSkippedMissingCoords,
    segmentsPruned: segmentsPruned + other.segmentsPruned,
    sourceBreakdown: _sum(sourceBreakdown, other.sourceBreakdown),
    modeBreakdown: _sum(modeBreakdown, other.modeBreakdown),
    errorsDetail: [...errorsDetail, ...other.errorsDetail],
  );

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;

  static Map<String, int> _counts(Object? value) => {
    if (value is Map)
      for (final MapEntry(:key, :value) in value.entries)
        if (key is String && value is num) key: value.toInt(),
  };

  static Map<String, int> _sum(Map<String, int> a, Map<String, int> b) => {
    ...a,
    for (final MapEntry(:key, :value) in b.entries) key: (a[key] ?? 0) + value,
  };
}

class RecomputeTravelPage {
  const RecomputeTravelPage({required this.stats, this.nextFrom});

  factory RecomputeTravelPage.fromJson(Map<String, dynamic> json) =>
      RecomputeTravelPage(
        stats: RecomputeTravelStats.fromJson(json),
        nextFrom: json['nextFrom'] as String?,
      );

  final RecomputeTravelStats stats;
  final String? nextFrom;
}

class RecomputeTravelIncomplete implements Exception {
  const RecomputeTravelIncomplete({required this.nextFrom});

  final String nextFrom;

  @override
  String toString() => 'RecomputeTravelIncomplete(nextFrom: $nextFrom)';
}
