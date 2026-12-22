import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';

const _cancelKey = ValueKey('cancel');
const _submitKey = ValueKey('submit');
const _titleKey = ValueKey('title');

final _cancel = find.byKey(_cancelKey);
final _submit = find.byKey(_submitKey);
final _title = find.byKey(_titleKey);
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
  String submitLabel = '加入',
  bool canSubmit = true,
  Future<bool> Function()? onSubmit,
}) async {
  await _loadFont(tester);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final form = AppSheetFormController();
  addTearDown(form.dispose);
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
          onPressed: () => showAppFormSheet(
            context,
            title: title,
            titleKey: _titleKey,
            cancelKey: _cancelKey,
            submitKey: _submitKey,
            submitLabel: submitLabel,
            controller: form,
            builder: (_) => const SizedBox.expand(),
          ),
          child: const Text('開啟'),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
  form.attach(onSubmit ?? () async => false);
  form.update(canSubmit: canSubmit);
  await tester.pumpAndSettle();
}

void main() {
  for (final submitLabel in ['加入', '完成', '建立行程']) {
    testWidgets('320pt 與最大字級時「取消」、標題、「$submitLabel」互不重疊且按鈕至少 44pt', (
      tester,
    ) async {
      await _openFormSheet(tester, submitLabel: submitLabel);

      final header = tester.getRect(find.byType(TpSheetHeader));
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
      expect(find.byType(TpSheetHeader), findsNothing);
    });
  }

  testWidgets('最大字級時按鈕文字封頂 1.35 倍且完整顯示', (tester) async {
    await _openFormSheet(tester);
    for (final label in ['取消', '加入']) {
      final text = tester.renderObject<RenderParagraph>(find.text(label));
      expect(text.textScaler.scale(10), closeTo(13.5, 0.001));
      expect(text.didExceedMaxLines, isFalse);
    }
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

  for (final (title, titleRect) in [
    ('新增支出', const Rect.fromLTRB(155, 15.5, 235, 40.5)),
    ('這是一個放不下標題列的很長標題', const Rect.fromLTRB(88, 15.5, 302, 40.5)),
  ]) {
    testWidgets('一般字級的標題列位置與尺寸不變：$title', (tester) async {
      await _openFormSheet(
        tester,
        size: const Size(390, 844),
        textScale: 1,
        title: title,
      );
      final origin = tester.getTopLeft(find.byType(TpSheetHeader));
      for (final (finder, expected) in [
        (_cancel, const Rect.fromLTRB(16, 4, 66, 52)),
        (_title, titleRect),
        (_submit, const Rect.fromLTRB(324, 4, 374, 52)),
      ]) {
        expect(
          tester.getRect(finder).shift(-origin),
          rectMoreOrLessEquals(expected, epsilon: 0.01),
        );
      }
    });
  }

  for (final (submitLabel, icon) in [
    ('加入', null),
    ('完成', CupertinoIcons.checkmark_alt),
  ]) {
    testWidgets('字級被封頂時長按「$submitLabel」顯示放大提示，放開後消失並執行', (tester) async {
      var submitted = 0;
      await _openFormSheet(
        tester,
        submitLabel: submitLabel,
        onSubmit: () async {
          submitted++;
          return false;
        },
      );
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
    await _openFormSheet(tester);
    final gesture = await tester.startGesture(tester.getCenter(_cancel));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(_viewer, findsOneWidget);
    await gesture.moveBy(const Offset(0, 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_viewer, findsNothing);
    expect(find.byType(TpSheetHeader), findsOneWidget);
  });

  testWidgets('停用的按鈕仍可長按看放大提示，放開不執行', (tester) async {
    var submitted = 0;
    await _openFormSheet(
      tester,
      canSubmit: false,
      onSubmit: () async {
        submitted++;
        return false;
      },
    );
    final gesture = await tester.startGesture(tester.getCenter(_submit));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(
      find.descendant(of: _viewer, matching: find.text('加入')),
      findsOneWidget,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(submitted, 0);
  });

  testWidgets('字級未被封頂時長按不顯示放大提示', (tester) async {
    await _openFormSheet(tester, textScale: 1.2);
    final gesture = await tester.startGesture(tester.getCenter(_cancel));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(_viewer, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
