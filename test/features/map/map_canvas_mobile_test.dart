import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart'
    as nav;
import 'package:tripline/features/map/map_adapter.dart';
import 'package:tripline/features/map/map_canvas_mobile.dart';

void main() {
  test('trip map remains light in both app appearances', () {
    expect(tripMapColorScheme(Brightness.light), nav.MapColorScheme.light);
    expect(tripMapColorScheme(Brightness.dark), nav.MapColorScheme.light);
  });

  test('路線圖、衛星、混合各自對應原生底圖，衛星不帶地名', () {
    expect(
      {
        for (final preset in kTripMapTilePresets)
          preset.label: tripMapNativeType(preset.style),
      },
      {
        '路線圖': nav.MapType.normal,
        '衛星': nav.MapType.satellite,
        '混合': nav.MapType.hybrid,
      },
    );
  });
}
