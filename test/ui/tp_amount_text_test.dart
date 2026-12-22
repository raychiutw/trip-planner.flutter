import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_amount_text.dart';

const _style = TextStyle(fontSize: 20, height: 1, letterSpacing: 0);

Future<RenderParagraph> _pump(
  WidgetTester tester,
  String text, {
  required double width,
  double scale = 3.2,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: TpAmountText(text, style: _style),
          ),
        ),
      ),
    ),
  );
  return tester.renderObject<RenderParagraph>(find.text(text));
}

double _size(RenderParagraph paragraph) => paragraph.textScaler.scale(20);

void main() {
  testWidgets('放得下時維持系統字級', (tester) async {
    final paragraph = await _pump(tester, 'NT\$600', width: 400);
    expect(_size(paragraph), closeTo(64, 0.01));
    expect(paragraph.size.height, closeTo(64, 1));
  });

  testWidgets('放不下時縮到剛好一行', (tester) async {
    final paragraph = await _pump(tester, 'NT\$6,000', width: 256);
    expect(_size(paragraph), closeTo(32, 0.5));
    expect(_size(paragraph), lessThanOrEqualTo(32));
    expect(paragraph.size.height, closeTo(32, 1));
  });

  testWidgets('縮小不低於一般字級', (tester) async {
    final paragraph = await _pump(tester, 'NT\$6,000,000', width: 100);
    expect(_size(paragraph), closeTo(20, 0.01));
  });

  testWidgets('說明文字照常換行，只讓最寬的金額決定字級，標點跟著金額', (tester) async {
    const text = '你應付 ¥2,400、應收 NT\$30';
    final paragraph = await _pump(tester, text, width: 280);
    expect(_size(paragraph), closeTo(40, 0.5));
    for (final amount in ['¥2,400、', 'NT\$30']) {
      final start = text.indexOf(amount);
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + amount.length),
      );
      expect({for (final box in boxes) box.top}, hasLength(1), reason: amount);
    }
  });

  testWidgets('後面的金額較寬時以它決定字級', (tester) async {
    final paragraph = await _pump(tester, '¥24 + NT\$3,000', width: 256);
    expect(_size(paragraph), closeTo(32, 0.5));
  });

  testWidgets('一般字級不縮', (tester) async {
    final paragraph = await _pump(tester, 'NT\$6,000', width: 100, scale: 1);
    expect(_size(paragraph), 20);
  });

  testWidgets('讀屏讀到完整金額', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, 'NT\$6,000', width: 256);
    expect(find.bySemanticsLabel('NT\$6,000'), findsOneWidget);
    semantics.dispose();
  });
}
