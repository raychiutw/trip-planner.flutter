import 'package:flutter/cupertino.dart'
    show CupertinoDialogAction, CupertinoIcons, CupertinoSearchTextField;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_glass_surface.dart';
import 'package:tripline/ui/tp_root_scaffold.dart';
import 'package:tripline/ui/tp_tap_target.dart';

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
    if (_exempt(widget) || _isCovered(widget)) return;
    if (widget is Offstage && widget.offstage) return;
    final render = element.renderObject;
    if (render is RenderBox &&
        element is RenderObjectElement &&
        render.hasSize &&
        render.attached &&
        _hasLook(widget, render)) {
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

/// 標題列與搜尋欄（`DESIGN.md` §4.3「標題列按鈕」「搜尋」）。
///
/// 左右各最多一顆主要按鈕、‹ ✕ ✓ 不並存、標題不壓按鈕也不出界、搜尋欄是 44pt 灰底膠囊。
List<String> chromeViolations(
  WidgetTester tester, {
  required ColorScheme scheme,
}) {
  final found = <String>{};
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  for (final primary in find.byWidgetPredicate(_isPrimaryAction).evaluate()) {
    if (!_isInHeader(primary)) {
      found.add('主要按鈕不在標題列：${_describe(primary)}');
    }
  }
  for (final header in find.byWidgetPredicate(_isHeader).evaluate()) {
    final bounds = _rectOf(header);
    if (!bounds.overlaps(screen)) continue;
    final inside = _elementsIn(header);
    final name = _describe(header);
    final primaries = [
      for (final element in inside)
        if (_isPrimaryAction(element.widget))
          _rectOf(element).center.dx < bounds.center.dx,
    ];
    for (final (left, side) in [(true, '左'), (false, '右')]) {
      final count = primaries.where((isLeft) => isLeft == left).length;
      if (count > 1) found.add('$side側有 $count 顆主要按鈕：$name');
    }
    final glyphs = {
      for (final element in inside)
        if (element.widget case Icon(:final icon)) icon,
    };
    if (glyphs.contains(CupertinoIcons.back) &&
        glyphs.contains(CupertinoIcons.xmark) &&
        glyphs.contains(CupertinoIcons.checkmark_alt)) {
      found.add('‹、✕、✓ 並存：$name');
    }
    final buttons = inside.where((e) => _isButton(e.widget)).toList();
    final inTitle = {
      for (final element in inside)
        if (element.widget is TpHeaderTitle) ..._elementsIn(element),
    };
    for (final title in inTitle.where((e) => e.widget is RichText)) {
      if (_isGlyph((title.widget as RichText).text.toPlainText())) continue;
      final rect = _rectOf(title).deflate(0.5);
      if (rect.left < 0 || rect.right > screen.right) {
        found.add('標題超出畫面：$name');
      }
      for (final button in buttons) {
        if (!inTitle.contains(button) && _rectOf(button).overlaps(rect)) {
          found.add('標題與按鈕重疊：$name');
        }
      }
    }
  }
  for (final element in find.byType(CupertinoSearchTextField).evaluate()) {
    final field = element.widget as CupertinoSearchTextField;
    final name = field.placeholder ?? _describe(element);
    if (element.findAncestorWidgetOfExactType<AppSearchField>() == null) {
      found.add('搜尋欄不是 AppSearchField：$name');
    }
    final height = _rectOf(element).height;
    final scaled = MediaQuery.textScalerOf(element).scale(1) > 1;
    if (height < 43.5 || (!scaled && height > 44.5)) {
      found.add('搜尋欄高 ${height.toStringAsFixed(0)}：$name');
    }
    if (field.borderRadius != const BorderRadius.all(Radius.circular(22))) {
      found.add('搜尋欄不是膠囊：$name');
    }
    if (field.backgroundColor != scheme.surfaceContainerHigh) {
      found.add('搜尋欄不是灰底：$name');
    }
  }
  return found.toList()..sort();
}

/// 捲到最底後，仍被底部分頁列蓋住的文字。
Future<List<String>> tabBarCoveredTexts(WidgetTester tester) async {
  final bar = find.byKey(const ValueKey('apple-root-tab-bar')).hitTestable();
  if (bar.evaluate().isEmpty) return const [];
  final barRect = tester.getRect(bar);
  final covered = <String>{};
  for (final element in find.byType(Scrollable).hitTestable().evaluate()) {
    final state = (element as StatefulElement).state as ScrollableState;
    if (state.position.axis != Axis.vertical ||
        !_rectOf(element).overlaps(barRect)) {
      continue;
    }
    for (var i = 0; i < 3; i++) {
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 300));
    }
    for (final text in _elementsIn(
      element,
    ).where((e) => e.widget is RichText)) {
      final rect = _rectOf(text);
      if (rect.height > 0 && rect.bottom > barRect.top + 1) {
        covered.add(
          '捲到底仍被分頁列蓋住：${(text.widget as RichText).text.toPlainText()}',
        );
      }
    }
  }
  return covered.toList()..sort();
}

bool _hasLook(Widget widget, RenderBox render) =>
    render is RenderDecoratedBox ||
    render is RenderPhysicalShape ||
    render is RenderPhysicalModel ||
    render is RenderParagraph ||
    _solidColor(widget) != null;

final _typeNames = <Type, String>{};

String _typeName(Object object) =>
    _typeNames[object.runtimeType] ??= object.runtimeType.toString();

bool _isHeader(Widget widget) =>
    widget is TpAppBar ||
    widget is TpSheetHeader ||
    widget is TpRootGlassHeader ||
    widget.key == const ValueKey('app-form-header');

bool _isPrimaryAction(Widget widget) =>
    widget is TpToolbarConfirmButton ||
    (widget is TpToolbarTextButton && widget.prominent);

bool _isButton(Widget widget) =>
    widget is TpToolbarConfirmButton ||
    widget is TpToolbarTextButton ||
    widget is TpToolbarGlassButton ||
    widget is TpNavigationGlassButton ||
    widget is ButtonStyleButton;

List<Element> _elementsIn(Element root) =>
    collectAllElementsFrom(root, skipOffstage: true).toList();

bool _isInHeader(Element element) {
  var found = false;
  element.visitAncestorElements((ancestor) {
    found = _isHeader(ancestor.widget);
    return !found;
  });
  return found;
}

Rect _rectOf(Element element) {
  final render = element.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    render.getTransformTo(null),
    Offset.zero & render.size,
  );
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

/// 被上一頁完全蓋住的頁面：看不到，換顯示設定時顏色動畫也停在半途。
bool _isCovered(Widget widget) => widget is TickerMode && !widget.enabled;

/// QR code 需要固定的高對比；地圖圖磚固定淺色；日別色編號取黑白中對比較高者。
bool _exempt(Widget widget) {
  final name = _typeName(widget);
  final key = widget.key;
  return name == '_ShareQrCode' ||
      key == const ValueKey('fake-trip-map-canvas') ||
      (key is ValueKey<String> && key.value.startsWith('poi-number-'));
}

String _describe(Element element) {
  final names = <String>[];
  element.visitAncestorElements((ancestor) {
    final name = _typeName(ancestor.widget);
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
  final inside = _elementsIn(element);
  final surface = inside.where((e) => e.widget is Material).firstOrNull;
  if (surface == null) return;
  final render = surface.renderObject! as RenderBox;
  if (!render.attached || !render.hasSize) return;
  final material = surface.widget as Material;
  final label = inside
      .map((e) => e.widget)
      .whereType<RichText>()
      .map((widget) => widget.text)
      .where((t) => !_isGlyph(t.toPlainText()))
      .toList();
  if ((material.color?.a ?? 0) == 0) return;
  final height = render.size.height;
  if (label.isEmpty) {
    final width = render.size.width;
    if (!_iconSizes.any(
      (s) => (s - width).abs() < 0.5 && (s - height).abs() < 0.5,
    )) {
      found.add(
        '圖示鈕 ${width.toStringAsFixed(0)}×${height.toStringAsFixed(0)}：'
        '${_describe(element)}',
      );
    }
    return;
  }
  final name = label.map((t) => t.toPlainText()).join('／');
  final fontSize = label.first.style?.fontSize;
  if (!_labelSizes.any(
    (s) => (s.height - height).abs() < 0.5 && s.fontSize == fontSize,
  )) {
    found.add('按鈕高 ${height.toStringAsFixed(0)}、字 $fontSize：$name');
  }
  if ((height - 50).abs() < 0.5 &&
      screen.width >= 720 &&
      render.size.width > 360.5) {
    found.add('整寬按鈕寬 ${render.size.width.toStringAsFixed(0)}：$name');
  }
}

const _labelSizes = [
  (height: 44.0, fontSize: 17.0),
  (height: 36.0, fontSize: 15.0),
  (height: 36.0, fontSize: 17.0),
  (height: 50.0, fontSize: 17.0),
];

/// 圓鈕 44；加減鈕看得到的圓是 36，點擊區另由 44pt 檢查守住。
const _iconSizes = [44.0, 36.0];

Color? _solidColor(Widget widget) => switch (widget) {
  ColoredBox(:final color) => color,
  DecoratedBox(decoration: BoxDecoration(:final color)) => color,
  _ => null,
};

/// 色票只有柔褐同色相與紅；綠、藍、橘黃等不屬於色票（日別色只在地圖標記上，
/// 健檢的「低」是唯一的綠字）。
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
  if (_offPalette(color) && color != scheme.calmTone.foreground) {
    found.add('色票外的顏色：$label');
  }
  if (label.startsWith('圖示@')) return;
  if (_isDisabled(element)) return;
  final background = _backgroundOf(element);
  if (background == null) return;
  final ratio = wcagContrast(color, const Color(0x00000000), under: background);
  if (ratio < 4.5) {
    found.add('對比 ${ratio.toStringAsFixed(2)}：$label');
  }
}

/// 停用的控制項不要求對比（WCAG 1.4.3）。
bool _isDisabled(Element element) {
  var disabled = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    disabled = switch (widget) {
      CupertinoDialogAction(:final onPressed) => onPressed == null,
      ListTile(:final enabled) => !enabled,
      TpTapTarget(:final onTap, :final button) => button && onTap == null,
      Semantics(:final properties) => properties.enabled == false,
      _ => false,
    };
    return !disabled;
  });
  return disabled;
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
    final name = _typeName(widget);
    if (name.startsWith('Glass')) skip = true;
    if (skip) return false;
    final color = switch (widget) {
      ColoredBox(:final color) => color,
      DecoratedBox(
        decoration: BoxDecoration(:final color),
        position: DecorationPosition.background,
      ) =>
        color,
      Ink(decoration: ShapeDecoration(:final color)) => color,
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
