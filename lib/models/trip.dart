/// 行程 models（wire format 為 camelCase，見 docs/discovery/models.md）。
library;

/// `GET /my-trips` 清單項目。
class TripSummary {
  const TripSummary({
    required this.tripId,
    required this.name,
    this.title,
    this.totalDays,
    this.ownerUserId,
    this.ownerDisplayName,
    this.role,
    this.countries,
    this.startDate,
    this.endDate,
    this.updatedAt,
    this.memberCount,
    this.archivedAt,
  });

  final String tripId;
  final String name;
  final String? title;
  final int? totalDays;

  /// canonical owner id（後端 NOT NULL，但容許舊資料缺漏）。
  final String? ownerUserId;

  /// owner 顯示名（avatar initial / 顯示用）。
  final String? ownerDisplayName;

  /// 當前 user 在此 trip 的權限：owner | admin | member | viewer。
  final String? role;

  /// 目的地國家（逗號分隔字串，filter / 顯示用）。
  final String? countries;

  /// 行程起日（日期字串，不轉 DateTime；無日期則 null）。
  final String? startDate;

  /// 行程迄日（日期字串，不轉 DateTime；無日期則 null）。
  final String? endDate;

  /// 最後更新時間（datetime 字串，排序 / 同步用）。
  final String? updatedAt;

  /// 協作人數（後端回 int）。
  final int? memberCount;

  /// 歸檔時間（owner 控制、全行程共用；null = 未歸檔）。歸檔只改清單分類，不動權限與內容。
  final String? archivedAt;

  bool get isArchived => archivedAt != null;

  /// 與後端同一條規則：檢視成員以外都能編輯。
  bool get canEdit => role != 'viewer';

  bool isOwnedBy(String? userId) =>
      role == 'owner' || (userId != null && ownerUserId == userId);

  factory TripSummary.fromJson(Map<String, dynamic> json) {
    return TripSummary(
      tripId: json['tripId'] as String,
      name: json['name'] as String,
      title: json['title'] as String?,
      totalDays: (json['totalDays'] as num?)?.toInt(),
      ownerUserId: json['ownerUserId'] as String?,
      ownerDisplayName: json['ownerDisplayName'] as String?,
      role: json['role'] as String?,
      countries: json['countries'] as String?,
      startDate: json['startDate'] as String?,
      endDate: json['endDate'] as String?,
      updatedAt: json['updatedAt'] as String?,
      memberCount: (json['memberCount'] as num?)?.toInt(),
      archivedAt: json['archivedAt'] as String?,
    );
  }
}

/// 行程目的地（trip_destinations JOIN）。
class TripDestination {
  const TripDestination({
    this.destOrder,
    required this.name,
    this.lat,
    this.lng,
    this.country,
  });

  final int? destOrder;
  final String name;
  final double? lat;
  final double? lng;
  final String? country;

  factory TripDestination.fromJson(Map<String, dynamic> json) {
    return TripDestination(
      destOrder: (json['destOrder'] as num?)?.toInt(),
      name: json['name'] as String,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      country: json['country'] as String?,
    );
  }
}

/// `GET /trips`（list item）與 `GET /trips/:id`（detail）共用，寬鬆 nullable。
class Trip {
  const Trip({
    required this.id,
    required this.name,
    this.owner,
    this.ownerDisplayName,
    this.title,
    this.description,
    this.countries,
    this.destinationCountries,
    this.published = false,
    this.lang,
    this.dayCount,
    this.startDate,
    this.endDate,
    this.memberCount,
    this.destinations = const [],
  });

  /// 來源 json['tripId'] ?? json['id']（API 同時回兩個 key）。
  final String id;
  final String name;
  final String? owner;
  final String? ownerDisplayName;
  final String? title;
  final String? description;
  final String? countries;
  final String? destinationCountries;
  final bool published;
  final String? lang;
  final int? dayCount;
  final String? startDate;
  final String? endDate;
  final int? memberCount;
  final List<TripDestination> destinations;

  factory Trip.fromJson(Map<String, dynamic> json) {
    return Trip(
      id: (json['tripId'] ?? json['id']) as String,
      name: json['name'] as String,
      owner: json['owner'] as String?,
      ownerDisplayName: json['ownerDisplayName'] as String?,
      title: json['title'] as String?,
      description: json['description'] as String?,
      countries: json['countries'] as String?,
      destinationCountries: json['destinationCountries'] as String?,
      published: json['published'] == 1 || json['published'] == true,
      lang: json['lang'] as String?,
      dayCount: (json['dayCount'] as num?)?.toInt(),
      startDate: json['startDate'] as String?,
      endDate: json['endDate'] as String?,
      memberCount: (json['memberCount'] as num?)?.toInt(),
      destinations: (json['destinations'] as List<dynamic>? ?? [])
          .map(
            (destinationJson) => TripDestination.fromJson(
              destinationJson as Map<String, dynamic>,
            ),
          )
          .toList(),
    );
  }
}
