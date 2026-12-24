import 'package:flutter/widgets.dart';

import 'right_pane.dart';

/// 可以用網址直接開在行程右欄的工作。
enum TripPaneTask { edit, move, copy, share }

/// 路由的 `extra`：指定開整頁，不再改到右欄。
const tripPaneFullPage = 'trip-pane-full-page';

int? _entryId(String? raw) {
  if (raw == null || !RegExp(r'^[0-9]+$').hasMatch(raw)) return null;
  final id = int.tryParse(raw);
  return id == null || id <= 0 ? null : id;
}

typedef TripPaneRequest = ({TripPaneTask task, int? entryId});

/// 行程頁加上要開在右欄的工作：`/trips/:tripId?entry=…&pane=edit`。
String tripPaneLocation(String tripId, TripPaneTask task, {int? entryId}) =>
    Uri(
      path: '/trips/${Uri.encodeComponent(tripId)}',
      queryParameters: {'entry': ?entryId?.toString(), 'pane': task.name},
    ).toString();

/// 沒有右欄可用時的整頁位置。
String tripPaneFullPageLocation(String tripId, TripPaneRequest request) {
  final id = Uri.encodeComponent(tripId);
  return request.task == TripPaneTask.share
      ? '/share-trip/$id'
      : '/trips/$id/entries/${request.entryId}/${request.task.name}';
}

TripPaneRequest? tripPaneFromQuery(Uri uri) {
  final task = TripPaneTask.values
      .where((task) => task.name == uri.queryParameters['pane'])
      .firstOrNull;
  if (task == null) return null;
  final entryId = _entryId(uri.queryParameters['entry']);
  if (task != TripPaneTask.share && entryId == null) {
    return null;
  }
  return (task: task, entryId: entryId);
}

/// 開啟行程頁就進入調整順序：`/trips/:tripId?sort=1`。
String tripSortLocation(String tripId) => Uri(
  path: '/trips/${Uri.encodeComponent(tripId)}',
  queryParameters: const {'sort': '1'},
).toString();

bool tripSortFromQuery(Uri uri) => uri.queryParameters['sort'] == '1';

/// 拿掉只在開啟時用一次的參數。
String withoutTripPane(Uri uri) {
  final query = Map<String, String>.from(uri.queryParameters)
    ..remove('pane')
    ..remove('sort');
  return Uri(
    path: uri.path,
    queryParameters: query.isEmpty ? null : query,
  ).toString();
}

/// 整頁直接連結在有右欄的寬度改到行程頁；手機寬度或無效的停留點回 null。
String? tripPaneRedirect(
  BuildContext context,
  Map<String, String> params,
  TripPaneTask task,
) {
  final width = context
      .getInheritedWidgetOfExactType<MediaQuery>()
      ?.data
      .size
      .width;
  if (width == null || AppPaneLayout.forWidth(width) == AppPaneLayout.compact) {
    return null;
  }
  final entryId = _entryId(params['eid']);
  if (task != TripPaneTask.share && entryId == null) {
    return null;
  }
  return tripPaneLocation(params['tripId']!, task, entryId: entryId);
}
