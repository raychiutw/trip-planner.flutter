import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/app/app_form_page.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';

const _submitKey = ValueKey('submit');

final _header = find.byKey(const ValueKey('app-form-header'));
final _cancel = find.byTooltip('取消');
final _submit = find.byKey(_submitKey);
final _title = find.descendant(
  of: _header,
  matching: find.byType(TpHeaderTitle),
);
final _viewer = find.byKey(const ValueKey('large-content-viewer'));

Future<void> _loadFont(WidgetTester tester) => tester.runAsync(() async {
  for (final family in ['Roboto', 'CupertinoSystemText', '.SF Pro Text']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Bold']) {
      final font = File(
        'test/fixtures/fonts/noto-sans-tc/NotoSansTC-$weight.ttf',
      );
      loader.addFont(
        Future.value(ByteData.sublistView(font.readAsBytesSync())),
      );
    }
    await loader.load();
  }
});

Future<void> _openFormSheet(
  WidgetTester tester, {
  Size size = const Size(320, 568),
  double textScale = 3.2,
  String title = '新增支出',
  AppFormAction Function(VoidCallback? onPressed) action = _textAction,
  bool canSubmit = true,
  VoidCallback? onSubmit,
}) async {
  await _loadFont(tester);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          key: const ValueKey('open'),
          onPressed: () => showAppTaskSheet<void>(
            context,
            builder: (_) => AppFormPage(
              title: title,
              action: action(canSubmit ? onSubmit ?? () {} : null),
              hasChanges: false,
            ),
          ),
          child: const Text('開啟'),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

AppFormAction _textAction(VoidCallback? onPressed) =>
    AppFormAction.text(key: _submitKey, label: '移動', onPressed: onPressed);

AppFormAction _confirmAction(VoidCallback? onPressed) =>
    AppFormAction(key: _submitKey, label: '加入', onPressed: onPressed);

void main() {
  for (final (name, action) in [('✓', _confirmAction), ('「移動」', _textAction)]) {
    testWidgets('320pt 與最大字級時 ✕、標題、$name互不重疊且按鈕至少 44pt', (tester) async {
      await _openFormSheet(tester, action: action);

      final header = tester.getRect(_header);
      final cancel = tester.getRect(_cancel);
      final title = tester.getRect(_title);
      final submit = tester.getRect(_submit);
      expect(title.width, greaterThan(0));
      expect(cancel.right, lessThanOrEqualTo(title.left));
      expect(title.right, lessThanOrEqualTo(submit.left));
      for (final button in [cancel, submit]) {
        expect(button.width, greaterThanOrEqualTo(44));
        expect(button.height, greaterThanOrEqualTo(44));
        expect(button.top, greaterThanOrEqualTo(header.top));
        expect(button.bottom, lessThanOrEqualTo(header.bottom));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(_cancel);
      await tester.pumpAndSettle();
      expect(_header, findsNothing);
    });
  }

  testWidgets('最大字級時按鈕文字封頂 1.35 倍且完整顯示', (tester) async {
    await _openFormSheet(tester);
    final text = tester.renderObject<RenderParagraph>(find.text('移動'));
    expect(text.textScaler.scale(10), closeTo(13.5, 0.001));
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('標題放不下時以省略號截斷，不蓋到按鈕', (tester) async {
    await _openFormSheet(tester, title: '這是一個放不下標題列的很長標題');
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(of: _title, matching: find.byType(RichText)),
    );
    expect(title.didExceedMaxLines, isTrue);
    expect(
      tester.getRect(_title).left,
      greaterThanOrEqualTo(tester.getRect(_cancel).right),
    );
    expect(
      tester.getRect(_title).right,
      lessThanOrEqualTo(tester.getRect(_submit).left),
    );
  });

  testWidgets('帳號與切換行程的標題列放不下時同樣截斷，不蓋到 ✕', (tester) async {
    await _loadFont(tester);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3.2)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAppSelectionSheet<void>(
              context,
              title: '這是一個放不下標題列的很長標題',
              builder: (_, _) => const SizedBox.expand(),
            ),
            child: const Text('開啟'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    final title = find.descendant(
      of: find.byType(TpSheetHeader),
      matching: find.byType(TpHeaderTitle),
    );
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: title, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isTrue,
    );
    expect(
      tester.getRect(title).left,
      greaterThanOrEqualTo(tester.getRect(_cancel).right),
    );
    expect(tester.takeException(), isNull);
  });

  for (final (title, titleRect) in [
    ('新增支出', const Rect.fromLTRB(161, 23, 229, 45)),
    ('這是一個放不下標題列的很長標題', const Rect.fromLTRB(68, 23, 300, 45)),
  ]) {
    testWidgets('一般字級的標題列位置與尺寸不變：$title', (tester) async {
      await _openFormSheet(
        tester,
        size: const Size(390, 844),
        textScale: 1,
        title: title,
      );
      final origin = tester.getTopLeft(_header);
      for (final (finder, expected) in [
        (_cancel, const Rect.fromLTRB(16, 12, 60, 56)),
        (_title, titleRect),
        (_submit, const Rect.fromLTRB(308, 12, 374, 56)),
      ]) {
        expect(
          tester.getRect(finder).shift(-origin),
          rectMoreOrLessEquals(expected, epsilon: 0.01),
        );
      }
    });
  }

  for (final (submitLabel, action, icon) in [
    ('移動', _textAction, null),
    ('加入', _confirmAction, CupertinoIcons.checkmark_alt),
  ]) {
    testWidgets('字級被封頂時長按「$submitLabel」顯示放大提示，放開後消失並執行', (tester) async {
      var submitted = 0;
      await _openFormSheet(tester, action: action, onSubmit: () => submitted++);
      expect(_viewer, findsNothing);

      final gesture = await tester.startGesture(tester.getCenter(_submit));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      final label = find.descendant(
        of: _viewer,
        matching: find.text(submitLabel),
      );
      expect(label, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(label).text.style?.fontSize,
        34,
      );
      if (icon != null) {
        expect(
          find.descendant(of: _viewer, matching: find.byIcon(icon)),
          findsOneWidget,
        );
      }
      expect(submitted, 0);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(_viewer, findsNothing);
      expect(submitted, 1);
    });
  }

  testWidgets('長按後移出按鈕再放開只收起提示，不執行', (tester) async {
    var submitted = 0;
    await _openFormSheet(tester, onSubmit: () => submitted++);
    final gesture = await tester.startGesture(tester.getCenter(_submit));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(_viewer, findsOneWidget);
    await gesture.moveBy(const Offset(0, 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_viewer, findsNothing);
    expect(submitted, 0);
  });

  testWidgets('停用的按鈕仍可長按看放大提示，放開不執行', (tester) async {
    var submitted = 0;
    await _openFormSheet(tester, canSubmit: false, onSubmit: () => submitted++);
    final gesture = await tester.startGesture(tester.getCenter(_submit));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(
      find.descendant(of: _viewer, matching: find.text('移動')),
      findsOneWidget,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(submitted, 0);
  });

  testWidgets('字級未被封頂時長按不顯示放大提示', (tester) async {
    await _openFormSheet(tester, textScale: 1.2);
    final gesture = await tester.startGesture(tester.getCenter(_submit));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(_viewer, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
