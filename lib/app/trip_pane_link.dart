import 'package:flutter/widgets.dart';

import 'right_pane.dart';

/// 可以用網址直接開在行程右欄的工作。
enum TripPaneTask { edit, move, copy, share }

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
  final entryId = int.tryParse(uri.queryParameters['entry'] ?? '');
  if (task != TripPaneTask.share && (entryId == null || entryId <= 0)) {
    return null;
  }
  return (task: task, entryId: entryId);
}

String withoutTripPane(Uri uri) {
  final query = Map<String, String>.from(uri.queryParameters)..remove('pane');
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
  final entryId = int.tryParse(params['eid'] ?? '');
  if (task != TripPaneTask.share && (entryId == null || entryId <= 0)) {
    return null;
  }
  return tripPaneLocation(params['tripId']!, task, entryId: entryId);
}
