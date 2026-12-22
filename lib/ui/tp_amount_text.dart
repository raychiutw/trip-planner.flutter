import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'dynamic_type.dart';

/// 含金額的文字：大字級時金額維持一行，放不下就縮小整段，不低於一般字級。
class TpAmountText extends StatelessWidget {
  const TpAmountText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  static final _amounts = RegExp(
    r'[^\s\u2E80-\u9FFF\uF900-\uFFEF]*\d[^\s\u2E80-\u9FFF\uF900-\uFFEF]*[、。，）]*',
  );

  @override
  Widget build(BuildContext context) {
    if (!isLargeTextScale(context)) return Text(text, style: style);
    return LayoutBuilder(
      builder: (context, constraints) => Text(
        text,
        style: style,
        textScaler: _fit(context, constraints.maxWidth),
      ),
    );
  }

  TextScaler _fit(BuildContext context, double maxWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    var resolved = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      resolved = resolved.copyWith(fontWeight: FontWeight.bold);
    }
    final fontSize = resolved.fontSize ?? kDefaultFontSize;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      maxLines: 1,
    );
    double widest(TextScaler scaler) {
      painter.textScaler = scaler;
      return _amounts.allMatches(text).fold(0, (width, match) {
        painter
          ..text = TextSpan(text: match[0], style: resolved)
          ..layout();
        return math.max(width, painter.width);
      });
    }

    var fitted = scaler;
    var size = scaler.scale(fontSize);
    for (var width = widest(fitted); width > maxWidth && size > fontSize;) {
      size = math.max(fontSize, size * maxWidth / width - 0.01);
      fitted = TextScaler.linear(size / fontSize);
      width = widest(fitted);
    }
    painter.dispose();
    return fitted;
  }
}
