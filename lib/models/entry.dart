/// Timeline entry models（`GET /trips/:id/days` timeline 內嵌結構）。
library;

/// 移動段資訊（server 由 trip_segments 組裝）。
class Travel {
  const Travel({
    required this.type,
    this.desc,
    this.submode,
    this.min,
    this.distanceM,
    this.source,
    this.sameplace = false,
  });

  final String type;
  final String? desc;
  final String? submode;
  final int? min;
  final int? distanceM;
  final String? source;
  final bool sameplace;

  factory Travel.fromJson(Map<String, dynamic> json) {
    return Travel(
      // no-travel payload 會回 type:null；顯示層以 sameplace 優先。
      type: json['type'] as String? ?? 'transit',
      desc: json['desc'] as String?,
      submode: json['submode'] as String?,
      min: (json['min'] as num?)?.toInt(),
      distanceM: ((json['distanceM'] ?? json['distance_m']) as num?)?.toInt(),
      source: json['source'] as String?,
      sameplace: json['sameplace'] == true || json['sameplace'] == 1,
    );
  }
}

/// Entry 掛載的 POI 資訊（trip_entry_pois JOIN pois；除 poiId 外全 nullable）。
class EntryPoiInfo {
  const EntryPoiInfo({
    required this.poiId,
    this.name,
    this.lat,
    this.lng,
    this.type,
    this.category,
    this.hours,
    this.rating,
    this.price,
    this.note,
    this.reservation,
    this.reservationUrl,
    this.description,
    this.sortOrder,
    this.version,
  });

  final int poiId;
  final String? name;
  final double? lat;
  final double? lng;

  /// poi_type enum 字串（hotel/restaurant/shopping/parking/attraction/transport/activity/other）。
  final String? type;
  final String? category;
  final String? hours;
  final double? rating;
  final String? price;
  final String? note;
  final String? reservation;
  final String? reservationUrl;
  final String? description;
  final int? sortOrder;

  /// 這個停留點下該地點的版本，和停留點的版本各自計算。
  final int? version;

  EntryPoiInfo withNote(String? note, {int? version}) => EntryPoiInfo(
    poiId: poiId,
    name: name,
    lat: lat,
    lng: lng,
    type: type,
    category: category,
    hours: hours,
    rating: rating,
    price: price,
    note: note,
    reservation: reservation,
    reservationUrl: reservationUrl,
    description: description,
    sortOrder: sortOrder,
    version: version ?? this.version,
  );

  factory EntryPoiInfo.fromJson(Map<String, dynamic> json) {
    return EntryPoiInfo(
      poiId: (json['poiId'] as num).toInt(),
      name: json['name'] as String?,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      type: json['type'] as String?,
      category: json['category'] as String?,
      hours: json['hours'] as String?,
      rating: (json['rating'] as num?)?.toDouble(),
      price: json['price'] as String?,
      note: json['note'] as String?,
      reservation: json['reservation'] as String?,
      reservationUrl: json['reservationUrl'] as String?,
      description: json['description'] as String?,
      sortOrder: (json['sortOrder'] as num?)?.toInt(),
      version: (json['version'] as num?)?.toInt(),
    );
  }
}

/// 時間軸停留點（trip_entries）。
class TimelineEntry {
  const TimelineEntry({
    required this.id,
    this.dayId,
    required this.sortOrder,
    this.time,
    this.startTime,
    this.endTime,
    required this.title,
    this.description,
    this.note,
    required this.version,
    this.entryPoisVersion,
    this.travel,
    this.master,
    this.alternates = const [],
  });

  final int id;
  final int? dayId;
  final int sortOrder;
  final String? time;

  /// `"HH:MM"` 字串，顯示層再 parse。
  final String? startTime;
  final String? endTime;
  final String title;
  final String? description;
  final String? note;
  final int version;

  /// POI 結構 OCC token（master/alternates 操作用;server 一律 string 化）。
  final String? entryPoisVersion;
  final Travel? travel;
  final EntryPoiInfo? master;
  final List<EntryPoiInfo> alternates;

  /// 正選在前，後面是備選；沒有正選時第一個是 null。
  List<EntryPoiInfo?> get _places => [master, ...alternates];

  /// 目前清單裡和 [seen] 的 [poi] 同一個的地點。改分類會換識別碼：清單沒有增減或重排、
  /// 同一個位置、同名、版本較新，也不是 [seen] 裡的其他地點才算；不能確定時是 null。
  EntryPoiInfo? samePlace(TimelineEntry seen, EntryPoiInfo poi) {
    for (final place in _places) {
      if (place?.poiId == poi.poiId) return place;
    }
    final at = seen._places.indexWhere((place) => place?.poiId == poi.poiId);
    if (at < 0 || at >= _places.length) return null;
    if (entryPoisVersion == null || entryPoisVersion != seen.entryPoisVersion) {
      return null;
    }
    final place = _places[at];
    final version = poi.version;
    if (place == null || version == null || (place.version ?? -1) <= version) {
      return null;
    }
    final isKnown = seen._places.any((other) => other?.poiId == place.poiId);
    return isKnown || place.name != poi.name ? null : place;
  }

  /// 只換起訖時間；其餘照舊。[version] 是伺服器寫入後的版本。
  TimelineEntry withTimes({
    required String? startTime,
    required String? endTime,
    int? version,
  }) => _with(
    version: version,
    time: startTime,
    startTime: startTime,
    endTime: endTime,
    master: master,
  );

  /// 只換正選景點的備註；沒有正選時原樣回傳。
  TimelineEntry withMasterNote(String? note, {int? version}) => _with(
    time: time,
    startTime: startTime,
    endTime: endTime,
    master: master?.withNote(note, version: version),
  );

  /// 時間或正選 POI 在 [other] 是較新版本的，換成 [other] 的；都沒有就回傳自己。
  TimelineEntry keepingNewerOf(TimelineEntry other) {
    final theirs = other.master;
    final newerMaster =
        theirs != null &&
        theirs.poiId == master?.poiId &&
        (theirs.version ?? 0) > (master?.version ?? 0);
    final newerTimes = other.version > version;
    if (!newerMaster && !newerTimes) return this;
    return _with(
      time: newerTimes ? other.time : time,
      startTime: newerTimes ? other.startTime : startTime,
      endTime: newerTimes ? other.endTime : endTime,
      version: newerTimes ? other.version : version,
      master: newerMaster ? theirs : master,
    );
  }

  TimelineEntry _with({
    required String? time,
    required String? startTime,
    required String? endTime,
    required EntryPoiInfo? master,
    int? version,
  }) => TimelineEntry(
    id: id,
    dayId: dayId,
    sortOrder: sortOrder,
    time: time,
    startTime: startTime,
    endTime: endTime,
    title: title,
    description: description,
    note: note,
    version: version ?? this.version,
    entryPoisVersion: entryPoisVersion,
    travel: travel,
    master: master,
    alternates: alternates,
  );

  factory TimelineEntry.fromJson(Map<String, dynamic> json) {
    final master = json['master'] == null
        ? null
        : EntryPoiInfo.fromJson(json['master'] as Map<String, dynamic>);
    final displayTitle =
        _clean(json['displayTitle'] as String?) ??
        _clean(master?.name) ??
        '（未選擇景點）';
    return TimelineEntry(
      id: (json['id'] as num).toInt(),
      dayId: (json['dayId'] as num?)?.toInt(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      time: json['time'] as String?,
      startTime: json['startTime'] as String?,
      endTime: json['endTime'] as String?,
      title: displayTitle,
      description: json['description'] as String?,
      note: json['note'] as String?,
      version: (json['version'] as num?)?.toInt() ?? 0,
      entryPoisVersion: json['entryPoisVersion']?.toString(),
      travel: json['travel'] == null
          ? null
          : Travel.fromJson(json['travel'] as Map<String, dynamic>),
      master: master,
      alternates: (json['alternates'] as List<dynamic>? ?? [])
          .map(
            (alternateJson) =>
                EntryPoiInfo.fromJson(alternateJson as Map<String, dynamic>),
          )
          .toList(),
    );
  }
}

String? _clean(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}
