import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/map/map_location.dart';
import 'package:tripline/features/map/map_style.dart';
import 'package:tripline/features/map/trip_map_marker_icon_registry.dart';

import '../../helpers/contrast.dart';

void main() {
  for (final (tileName, tile) in const [
    ('林地', Color(0xFF2F3B22)),
    ('海面', Color(0xFF0B2A4A)),
    ('市區', Color(0xFF77746F)),
  ]) {
    test('衛星底圖的$tileName上，各日標記、聚焦標記與所在位置都有 3:1 的外形', () async {
      final registry = TripMapMarkerIconRegistry();
      final markers = {
        for (final (index, color) in kDayPinPalette.indexed) ...{
          'Day ${index + 1}': _marker(color: color),
          'Day ${index + 1} 聚焦': _marker(color: color, focused: true),
        },
        '所在位置': buildTripMapUserLocationMarker(
          point: const TripMapPoint(25.033, 121.565),
          id: 'user',
        ),
      };
      for (final MapEntry(key: name, value: marker) in markers.entries) {
        final bitmap = await registry.bitmapFor(marker, pixelRatio: 3);
        final codec = await ui.instantiateImageCodec(bitmap.bytes);
        final image = (await codec.getNextFrame()).image;
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        Color pixelAt(double angle, double radius) {
          final offset = Offset.fromDirection(angle, radius * 3);
          final x = (image.width / 2 + offset.dx).floor();
          final y = (image.height / 2 + offset.dy).floor();
          final at = (y * image.width + x) * 4;
          return Color.fromARGB(
            pixels.getUint8(at + 3),
            pixels.getUint8(at),
            pixels.getUint8(at + 1),
            pixels.getUint8(at + 2),
          );
        }

        final outer = (marker.style?.diameter ?? 20) / 2;
        for (var step = 0; step < 16; step++) {
          final angle = step * 3.14159 / 8;
          final edge = [
            for (var inset = 0.5; inset <= 3; inset += 0.5)
              wcagContrast(pixelAt(angle, outer - inset), tile, under: tile),
          ].reduce((a, b) => a > b ? a : b);
          expect(edge, greaterThanOrEqualTo(3), reason: '$name 在$tileName上');
        }
        image.dispose();
      }
    });
  }

  test('equivalent marker requests reuse one rendered bitmap future', () async {
    final registry = TripMapMarkerIconRegistry();
    final first = registry.bitmapFor(_marker(), pixelRatio: 2);
    final second = registry.bitmapFor(_marker(), pixelRatio: 2);

    expect(identical(first, second), isTrue);
    final bitmap = await first;
    expect(bitmap.pixelRatio, 2);
    expect(bitmap.bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  });

  test(
    'glyph, style, color, and pixel ratio each invalidate the cache key',
    () {
      final registry = TripMapMarkerIconRegistry();
      final base = registry.bitmapFor(_marker(), pixelRatio: 2);

      expect(
        identical(base, registry.bitmapFor(_marker(glyph: '2'), pixelRatio: 2)),
        isFalse,
      );
      expect(
        identical(
          base,
          registry.bitmapFor(_marker(focused: true), pixelRatio: 2),
        ),
        isFalse,
      );
      expect(
        identical(
          base,
          registry.bitmapFor(_marker(color: Colors.red), pixelRatio: 2),
        ),
        isFalse,
      );
      expect(
        identical(base, registry.bitmapFor(_marker(), pixelRatio: 3)),
        isFalse,
      );
    },
  );
}

TripMapMarker _marker({
  String glyph = '1',
  Color color = Colors.blue,
  bool focused = false,
}) => TripMapMarker(
  id: 'marker',
  point: const TripMapPoint(25.033, 121.565),
  color: color,
  glyph: glyph,
  style: tripMapMarkerStyle(
    dayColor: color,
    focusColor: Colors.brown,
    isFocused: focused,
  ),
);
