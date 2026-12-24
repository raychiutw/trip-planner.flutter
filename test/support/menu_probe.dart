import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 打開中的選單，由上到下：項目文字，`｜` 是分組線，變淡的項目前面加 `×`。
///
/// 順便守「圖示整組有或整組沒有」。
List<String> openMenuEntries(WidgetTester tester) {
  final entries = <String>[];
  final groupIcons = <bool>{};
  void endGroup() {
    expect(groupIcons.length, lessThan(2), reason: '圖示要整組有或整組沒有：$entries');
    groupIcons.clear();
  }

  final widgets = find.byWidgetPredicate(
    (widget) =>
        widget is GlassMenuItem ||
        widget is GlassMenuDivider ||
        widget is GlassMenuLabel,
  );
  for (final element in widgets.evaluate()) {
    switch (element.widget) {
      case GlassMenuDivider():
        endGroup();
        entries.add('｜');
      case GlassMenuItem(:final title, :final icon, :final enabled):
        groupIcons.add(icon != null);
        entries.add(enabled ? title : '×$title');
      default:
        final inside = find.byElementPredicate((e) => e == element);
        if (find
            .descendant(of: inside, matching: find.byType(GlassMenuItem))
            .evaluate()
            .isNotEmpty) {
          continue;
        }
        entries.addAll(
          tester
              .widgetList<Text>(
                find.descendant(of: inside, matching: find.byType(Text)),
              )
              .map((text) => text.data!),
        );
    }
  }
  endGroup();
  return entries;
}
