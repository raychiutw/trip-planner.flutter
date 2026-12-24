import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/map/map_adapter.dart';

class PickerMap implements TripMapPlatformController {
  TripMapCanvasConfig? config;
  final moves = <TripMapPoint>[];

  Widget build(TripMapCanvasConfig config) {
    this.config = config;
    config.controller.attach(this);
    return const ColoredBox(
      key: ValueKey('picker-map'),
      color: Color(0xFFDDE8EC),
    );
  }

  void idleAt(double lat, double lng, {double zoom = 16}) =>
      config!.onCameraIdle!(
        TripMapCameraPosition(target: TripMapPoint(lat, lng), zoom: zoom),
      );

  Future<void> drag(WidgetTester tester, double lat, double lng) async {
    final map = find.byKey(const ValueKey('picker-map'));
    await tester.ensureVisible(map);
    await tester.pump();
    await tester.tap(map);
    idleAt(lat, lng);
    await tester.pumpAndSettle();
  }

  @override
  Future<void> move(
    TripMapPoint point,
    double zoom, {
    required bool animate,
  }) async => moves.add(point);

  @override
  Future<void> fitPoints(
    List<TripMapPoint> points, {
    required double padding,
    required bool animate,
    double? maxZoom,
  }) async {}
}
