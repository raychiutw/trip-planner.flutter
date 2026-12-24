/// 異動紀錄的文字：資料表、欄位與值一律換成中文，用詞與 Web 相同。
library;

import '../../../models/display_format.dart';
import '../../../models/poi_type.dart';
import '../../../models/trip_audit.dart';

const _tables = {
  'trips': '行程',
  'trip_days': '日期',
  'trip_entries': '停留點',
  'trip_entry_pois': '停留點的地點',
  'trip_segments': '交通',
  'trip_shares': '分享連結',
  'trip_permissions': '成員',
  'trip_invitations': '共編邀請',
  'trip_requests': '修改請求',
  'trip_expense_settings': '分帳設定',
  'trip_expenses': '支出',
  'trip_expense_members': '分帳成員',
  'trip_expense_repayments': '還款',
  'trip_flights': '航班',
  'trip_lodgings': '住宿',
  'trip_reservations': '預訂',
  'trip_pretrip_notes': '行前須知',
  'trip_emergency_contacts': '緊急聯絡',
  'trip_docs': '文件',
  'trip_doc_entries': '文件項目',
  'pois': '地點',
  'poi_relations': '地點關聯',
  'poi_favorites': '收藏',
  'app_settings': '系統設定',
  'user': '帳號',
  'email': '電子郵件',
};

const _fields = {
  'id': '編號',
  'trip_id': '行程編號',
  'title': '標題',
  'name': '名稱',
  'label': '名稱',
  'display_name': '顯示名稱',
  'email': '信箱',
  'start_time': '開始時間',
  'end_time': '結束時間',
  'time': '時間',
  'note': '備註',
  'notes': '備註',
  'description': '說明',
  'desc': '說明',
  'location': '地點',
  'address': '地址',
  'phone': '電話',
  'lat': '緯度',
  'lng': '經度',
  'country': '國家',
  'countries': '國家',
  'destinations': '目的地',
  'sort_order': '排序',
  'order_in_day': '排序',
  'day_num': '第幾天',
  'day_id': '日期編號',
  'target_day_id': '目標日期編號',
  'day': '日期',
  'days': '日期',
  'date': '日期',
  'day_of_week': '星期',
  'start_date': '開始日期',
  'end_date': '結束日期',
  'old_start_date': '原本的開始日期',
  'new_start_date': '新的開始日期',
  'new_end_date': '新的結束日期',
  'delta_days': '移動天數',
  'days_shifted': '移動的日期數',
  'category': '類別',
  'type': '類別',
  'reservation': '訂位資訊',
  'reservation_url': '訂位連結',
  'price': '價格',
  'hours': '營業時間',
  'rating': '評分',
  'published': '公開狀態',
  'archived_at': '歸檔時間',
  'role': '角色',
  'status': '狀態',
  'status_reason': '狀態原因',
  'owner': '擁有者',
  'owner_user_id': '擁有者編號',
  'default_travel_mode': '預設交通方式',
  'mode': '交通方式',
  'submode': '交通工具',
  'min': '分鐘',
  'distance_m': '距離（公尺）',
  'no_travel': '不需要交通',
  'poi_id': '地點編號',
  'master_poi_id': '主要地點編號',
  'place_id': '地圖編號',
  'entry_id': '停留點編號',
  'copied_from_entry_id': '複製自停留點編號',
  'alt_added': '新增備選地點編號',
  'alt_removed': '移除備選地點編號',
  'reordered': '備選順序',
  'master_swap': '主要地點',
  'entries': '停留點',
  'entry_pois': '停留點的地點',
  'segments': '交通',
  'overwrite': '整天覆寫',
  'visible_sections': '公開區塊',
  'expires_at': '到期時間',
  'anonymous': '匿名',
  'fields': '修改的欄位',
  'action': '動作',
  'op': '動作',
  'event': '事件',
  'invited_email': '受邀信箱',
  'recipient': '收件人',
  'template': '信件',
  'latency_ms': '花費時間（毫秒）',
  'source': '來源',
  'via': '來源',
  'data_source': '來源',
  'home_currency': '本國幣別',
  'travel_currencies': '旅行幣別',
  'settlement_currency': '結算幣別',
  'rates': '匯率',
  'days_processed': '處理的日期數',
  'pairs_computed': '算出的路段數',
  'pairs_skipped_transit': '略過的大眾運輸路段數',
  'pairs_skipped_missing_coords': '沒有座標的路段數',
  'segments_pruned': '清掉的舊路段數',
  'source_breakdown': '各來源數量',
  'mode_breakdown': '各交通方式數量',
  'has_rating': '有評分',
  'has_coords': '有座標',
  'old': '原本',
  'new': '改成',
  'error': '錯誤',
  'message': '訊息',
  'reason': '原因',
  'version': '版本',
  'created_at': '建立時間',
  'updated_at': '更新時間',
  'key': '設定',
};

const _flags = {
  'published',
  'anonymous',
  'overwrite',
  'no_travel',
  'has_rating',
  'has_coords',
};

const _modes = {'driving': '開車', 'walking': '步行', 'transit': '大眾運輸'};

const _statuses = {
  'sent': '已寄出',
  'failed': '失敗',
  'config-missing': '未設定',
  'trigger-failed': '啟動失敗',
  'active': '正常',
  'closed': '已歇業',
  'missing': '找不到',
  'pending': '待處理',
};

const _sources = {
  'ai': 'AI',
  'google': 'Google 地圖',
  'favorite': '收藏',
  'custom': '自訂',
  'search': '搜尋',
  'manual': '手動',
  'import': '匯入',
  'direct_add': '直接加入',
};

const _operations = {
  'rotate': '重新產生',
  'revoke': '撤銷',
  'update': '編輯',
  'shift': '移動日期',
  'enrich': '更新地點資料',
  'recompute-travel': '重算交通',
};

const _sections = {
  'flights': '航班',
  'lodgings': '住宿',
  'reservations': '預訂',
  'pretrip': '行前須知',
  'emergency': '緊急聯絡',
};

const _templates = {
  'verification': '驗證信',
  'forgot-password': '重設密碼信',
  'reset-password-confirm': '密碼已重設通知',
  'invitation': '共編邀請信',
  'trigger': '背景工作',
};

const _values = <String, Map<String, String>>{
  'role': {'owner': '擁有者', 'member': '共編成員', 'viewer': '檢視成員'},
  'mode': _modes,
  'default_travel_mode': _modes,
  'type': kPoiTypeLabels,
  'category': kPoiTypeLabels,
  'status': _statuses,
  'source': _sources,
  'via': _sources,
  'data_source': _sources,
  'action': _operations,
  'op': _operations,
  'event': {'accepted': '已接受', 'revoked': '已撤銷'},
  'visible_sections': _sections,
  'template': _templates,
};

/// 「更新 · 停留點」；沒收錄的資料表寫「其他資料」。
String auditTitle(TripAuditRow row) {
  final action = switch (row.action) {
    TripAuditAction.insert => '新增',
    TripAuditAction.update => '更新',
    TripAuditAction.delete => '刪除',
    TripAuditAction.error => '錯誤',
    TripAuditAction.unknown => '未知',
  };
  return '$action · ${_tables[row.tableName] ?? '其他資料'}';
}

String auditActor(String? changedBy) {
  if (changedBy == null || changedBy.isEmpty || changedBy == 'system') {
    return '系統';
  }
  return RegExp('^(pat|mcp):').hasMatch(changedBy) ? '第三方工具' : changedBy;
}

/// 差異；沒有差異就寫快照，再沒有就寫失敗原因。
List<String> auditLines(TripAuditRow row) {
  final diff = _readFields(() => row.diff);
  if (diff.isNotEmpty) return [for (final e in diff.take(4)) _line(e, _change)];
  final snapshot = _readFields(() => row.snapshotRow);
  if (snapshot.isNotEmpty) {
    return ['快照：', for (final e in snapshot.take(3)) _line(e, _compact)];
  }
  final reason = row.companionFailureReason;
  return reason == null ? const [] : ['原因：$reason'];
}

typedef AuditDay = ({String title, List<(TripAuditRow, String)> rows});

/// 依裝置時區的日期分組，順序照 API（最新在前）。
List<AuditDay> groupAuditByDay(List<TripAuditRow> rows, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = <AuditDay>[];
  for (final row in rows) {
    final date = parseUtcTimestamp(row.createdAt)?.toLocal();
    final title = date == null ? row.createdAt : _dayTitle(date, today);
    final time = date == null ? '' : formatClock(date.hour, date.minute);
    if (days.isEmpty || days.last.title != title) {
      days.add((title: title, rows: []));
    }
    days.last.rows.add((row, time));
  }
  return days;
}

String _dayTitle(DateTime date, DateTime now) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  return switch (today.difference(day).inDays) {
    0 => '今天',
    1 => '昨天',
    _ => formatFormDate(date, thisYear: now.year),
  };
}

String _snakeCase(String key) => key.replaceAllMapped(
  RegExp('[A-Z]'),
  (match) => '_${match[0]!.toLowerCase()}',
);

String _fieldLabel(String field) => _fields[field] ?? '其他欄位';

List<MapEntry<String, dynamic>> _readFields(
  Map<String, dynamic>? Function() read,
) {
  try {
    return [
      for (final entry in (read() ?? const <String, dynamic>{}).entries)
        if (entry.key != '_encoding_warning') entry,
    ];
  } on FormatException {
    return const [];
  }
}

String _line(
  MapEntry<String, dynamic> entry,
  String Function(String field, Object? value) format,
) {
  final field = _snakeCase(entry.key);
  return '${_fieldLabel(field)}: ${format(field, entry.value)}';
}

String _change(String field, Object? value) {
  if (value is Map) {
    for (final (from, to) in const [('from', 'to'), ('old', 'new')]) {
      if (value.containsKey(from) || value.containsKey(to)) {
        return '${_compact(field, value[from])} → ${_compact(field, value[to])}';
      }
    }
  }
  return _compact(field, value);
}

String _compact(String field, Object? value) {
  final text = _plain(field, value);
  return text.length > 48 ? '${text.substring(0, 48)}…' : text;
}

String _plain(String field, Object? value) {
  if (value == null || value == '') return '空白';
  if (value is bool) return value ? '是' : '否';
  if (value is num && _flags.contains(field) && (value == 0 || value == 1)) {
    return value == 1 ? '是' : '否';
  }
  if (value is num && field == 'expires_at') {
    final date = DateTime.fromMillisecondsSinceEpoch(value.toInt());
    return '${formatFormDate(date)} ${formatClock(date.hour, date.minute)}';
  }
  if (value is List) {
    if (value.isEmpty) return '空白';
    if (value.any((item) => item is Map || item is List)) {
      return '${value.length} 項';
    }
    return value
        .map(
          (item) => field == 'fields'
              ? _fieldLabel(_snakeCase('$item'))
              : _plain(field, item),
        )
        .join('、');
  }
  if (value is Map) {
    if (value.isEmpty) return '空白';
    return value.entries
        .map((entry) {
          final key = '${entry.key}';
          if (field == 'rates') return '$key ${_plain('', entry.value)}';
          final name =
              _modes[key] ?? _sources[key] ?? _fieldLabel(_snakeCase(key));
          return '$name ${_plain(_snakeCase(key), entry.value)}';
        })
        .join('、');
  }
  return _values[field]?['$value'] ?? '$value';
}
