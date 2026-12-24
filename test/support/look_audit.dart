import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/button_styles.dart';

import '../helpers/contrast.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// 走一次畫面上真正掛著的 element，回報違反 `DESIGN.md` §4.3「色彩」「按鈕」的地方。
///
/// 只看得見的範圍；[checkButtonHeights] 在大字級時關掉，因為按鈕會隨文字增高。
List<String> lookViolations(
  WidgetTester tester, {
  required ColorScheme scheme,
  bool checkButtonHeights = true,
}) {
  final found = <String>{};
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;

  void checkColor(Color? color, String what) {
    if (color == null) return;
    if (color == _white) found.add('純白：$what');
    if (color == _black) found.add('純黑：$what');
    if (color.a > 0.5 && color.r == color.g && color.g == color.b) {
      found.add('中性灰底：$what');
    }
  }

  void checkDecoration(Decoration decoration, String what) {
    if (decoration is! BoxDecoration) return;
    checkColor(decoration.color, what);
    final gradient = decoration.gradient;
    if (gradient != null && !_isFade(gradient)) found.add('漸層：$what');
    final border = decoration.border;
    if (border is Border && _visible(border.left) && !_visible(border.right)) {
      found.add('左邊框：$what');
    }
  }

  void visit(Element element) {
    final widget = element.widget;
    if (_exempt(widget)) return;
    if (widget is Offstage && widget.offstage) return;
    final render = element.renderObject;
    if (render is RenderBox &&
        element is RenderObjectElement &&
        render.hasSize &&
        render.attached) {
      final rect = MatrixUtils.transformRect(
        render.getTransformTo(null),
        Offset.zero & render.size,
      );
      if (rect.overlaps(screen) && !rect.isEmpty) {
        final what = _describe(element);
        if (rect.width >= 3 && rect.width <= 6 && rect.height >= 24) {
          final bar = _solidColor(widget);
          if (bar != null && bar.a > 0) found.add('左側色條：$what');
        }
        if (render is RenderDecoratedBox) {
          checkDecoration(render.decoration, what);
        } else if (render is RenderPhysicalShape) {
          checkColor(render.color, what);
        } else if (render is RenderPhysicalModel) {
          checkColor(render.color, what);
        } else if (render is RenderParagraph) {
          _checkText(element, render, scheme, found);
        }
        if (widget is ColoredBox) checkColor(widget.color, what);
      }
    }
    if (checkButtonHeights && widget is ButtonStyleButton) {
      _checkButton(tester, element, screen, found);
    }
    element.visitChildElements(visit);
  }

  visit(tester.binding.rootElement!);
  return found.toList()..sort();
}

/// 紅色文字與圖示旁的文字，給「紅色只用於錯誤、刪除與緊急聯絡」用。
Set<String> redTexts(WidgetTester tester, ColorScheme scheme) {
  final found = <String>{};
  void visit(Element element) {
    final render = element.renderObject;
    if (element is RenderObjectElement && render is RenderParagraph) {
      render.text.visitChildren((span) {
        if (span is TextSpan &&
            (span.text ?? '').trim().isNotEmpty &&
            (span.style?.color ?? render.text.style?.color) == scheme.error) {
          found.add(_redLabel(element, render));
        }
        return true;
      });
    }
    element.visitChildElements(visit);
  }

  visit(tester.binding.rootElement!);
  return found;
}

/// 圖示沒有自己的文字，改用離它最近、有文字的那一塊來說明它代表什麼。
String _redLabel(Element element, RenderParagraph render) {
  final label = _plain(element, render);
  if (!label.startsWith('圖示@')) return label;
  var nearby = '';
  element.visitAncestorElements((ancestor) {
    void collect(Element child) {
      final widget = child.widget;
      if (widget is RichText) {
        final text = widget.text.toPlainText().trim();
        if (!_isGlyph(text)) nearby += text;
      }
      child.visitChildElements(collect);
    }

    collect(ancestor);
    return nearby.isEmpty;
  });
  return '圖示旁：$nearby';
}

bool _visible(BorderSide side) =>
    side.style != BorderStyle.none && side.width > 0 && side.color.a > 0;

/// 只有透明度在變的是遮蔽帶與淡出，不是裝飾用漸層。
bool _isFade(Gradient gradient) {
  final first = gradient.colors.first.withValues(alpha: 1);
  return gradient.colors.every((c) => c.withValues(alpha: 1) == first);
}

/// QR code 需要固定的高對比；地圖圖磚固定淺色；日別色編號取黑白中對比較高者。
bool _exempt(Widget widget) {
  final name = widget.runtimeType.toString();
  final key = widget.key;
  return name == '_ShareQrCode' ||
      key == const ValueKey('fake-trip-map-canvas') ||
      (key is ValueKey<String> && key.value.startsWith('poi-number-'));
}

String _describe(Element element) {
  final names = <String>[];
  element.visitAncestorElements((ancestor) {
    final name = ancestor.widget.runtimeType.toString();
    final key = ancestor.widget.key;
    if (key is ValueKey<String>) names.add(key.value);
    if (name.startsWith('Tp') || name.contains('Screen')) names.add(name);
    return names.length < 3;
  });
  return names.join(' < ');
}

void _checkButton(
  WidgetTester tester,
  Element element,
  Rect screen,
  Set<String> found,
) {
  // 透明的操作層（分頁列的鍵盤轉接）沒有看得到的外形。
  final materials = find.descendant(
    of: find.byElementPredicate((e) => e == element),
    matching: find.byType(Material),
  );
  if (materials.evaluate().isEmpty) return;
  final render = materials.evaluate().first.renderObject! as RenderBox;
  if (!render.attached || !render.hasSize) return;
  final material = materials.evaluate().first.widget as Material;
  final label = find
      .descendant(
        of: find.byElementPredicate((e) => e == element),
        matching: find.byType(RichText),
      )
      .evaluate()
      .map((e) => (e.widget as RichText).text.toPlainText())
      .where((t) => !_isGlyph(t))
      .join('／');
  if (label.isEmpty || material.color?.a == 0) return;
  final height = render.size.height;
  final allowed = TpButtonSize.values.map((size) => size.height);
  if (!allowed.any((h) => (h - height).abs() < 0.5)) {
    found.add('按鈕高 ${height.toStringAsFixed(0)}：$label');
  }
}

Color? _solidColor(Widget widget) => switch (widget) {
  ColoredBox(:final color) => color,
  DecoratedBox(decoration: BoxDecoration(:final color)) => color,
  _ => null,
};

/// 色票只有柔褐同色相與紅；綠、藍、橘黃等不屬於色票（日別色只在地圖標記上）。
bool _offPalette(Color color) {
  final hsl = HSLColor.fromColor(color);
  return hsl.saturation > 0.2 && hsl.hue > 45 && hsl.hue < 345;
}

/// 圖示字型的字碼用到 U+E000–U+FAFF。
bool _isGlyph(String text) =>
    text.runes.every((r) => r >= 0xE000 && r <= 0xFAFF);

String _plain(Element element, RenderParagraph render) {
  final text = render.text.toPlainText().replaceAll('\n', ' ');
  if (_isGlyph(text)) {
    return '圖示@${_describe(element)}';
  }
  return text.length > 24 ? text.substring(0, 24) : text;
}

void _checkText(
  Element element,
  RenderParagraph render,
  ColorScheme scheme,
  Set<String> found,
) {
  final label = _plain(element, render);
  final color = render.text.style?.color;
  if (color == null || label.trim().isEmpty) return;
  if (color == _white) found.add('純白文字：$label');
  if (color == _black) found.add('純黑文字：$label');
  if (_offPalette(color)) found.add('色票外的顏色：$label');
  if (label.startsWith('圖示@')) return;
  final action = element.findAncestorWidgetOfExactType<CupertinoDialogAction>();
  if (action != null && action.onPressed == null) return;
  final background = _backgroundOf(element);
  if (background == null) return;
  final ratio = wcagContrast(color, const Color(0x00000000), under: background);
  if (ratio < 4.5) {
    found.add('對比 ${ratio.toStringAsFixed(2)}：$label');
  }
}

/// 文字祖先裡實際畫出來的底色，由近到遠疊到第一個不透明的為止。
/// 中間經過會改變透明度的層（停用淡化、轉場）就不判斷。
Color? _backgroundOf(Element element) {
  final layers = <Color>[];
  var opaque = false;
  var skip = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Opacity && widget.opacity < 1) skip = true;
    final name = widget.runtimeType.toString();
    if (name.startsWith('Glass')) skip = true;
    if (skip) return false;
    final color = switch (widget) {
      ColoredBox(:final color) => color,
      DecoratedBox(
        decoration: BoxDecoration(:final color),
        position: DecorationPosition.background,
      ) =>
        color,
      PhysicalShape(:final color) => color,
      PhysicalModel(:final color) => color,
      _ => null,
    };
    if (color != null && color.a > 0) {
      layers.add(color);
      opaque = color.a == 1;
    }
    return !opaque;
  });
  if (skip || !opaque) return null;
  return layers.reversed.reduce((under, over) => Color.alphaBlend(over, under));
}
