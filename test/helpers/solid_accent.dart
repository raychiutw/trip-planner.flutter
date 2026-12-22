import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Color? _fillOf(Widget widget) => switch (widget) {
  DecoratedBox(decoration: BoxDecoration(:final color)) => color,
  DecoratedBox(decoration: ShapeDecoration(:final color)) => color,
  ColoredBox(:final color) => color,
  Material(:final color) => color,
  _ => null,
};

/// 畫面上看得到、底色等於 [fill] 的實心區塊（按鈕、統計格、頭像等）。
List<Element> visibleSolidFills(WidgetTester tester, Color fill) {
  final view =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  return find
      .byWidgetPredicate((widget) => _fillOf(widget) == fill)
      .evaluate()
      .where((element) {
        final box = element.renderObject;
        if (box is! RenderBox || !box.hasSize || box.size.isEmpty) {
          return false;
        }
        final rect = box.localToGlobal(Offset.zero) & box.size;
        return rect.overlaps(view);
      })
      .toList();
}
