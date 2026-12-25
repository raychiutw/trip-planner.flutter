import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/tap_target_audit.dart';

/// 守住檢查本身：露出一截的完整按鈕不誤報，真的太小的不管停在哪裡都抓得到。
void main() {
  Widget button(double height) => Align(
    alignment: Alignment.topLeft,
    child: Semantics(
      container: true,
      label: '目標',
      button: true,
      child: GestureDetector(
        onTap: () {},
        child: SizedBox(width: 120, height: height),
      ),
    ),
  );

  Future<List<String>> audit(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    return tapTargetViolations(tester, 'test');
  }

  Widget scrolled(double offset, Widget target, {bool header = false}) =>
      CustomScrollView(
        controller: ScrollController(initialScrollOffset: offset),
        slivers: [
          if (header)
            const SliverAppBar(
              pinned: true,
              toolbarHeight: 60,
              automaticallyImplyLeading: false,
            ),
          SliverList.list(
            children: [
              const SizedBox(height: 200),
              target,
              const SizedBox(height: 1600),
            ],
          ),
        ],
      );

  for (final (name, offset, header) in [
    ('捲動區上緣', 230.0, false),
    ('浮動標題列', 230.0, true),
  ]) {
    testWidgets('被$name遮住一截：44 不誤報，30 抓得到', (tester) async {
      expect(
        await audit(tester, scrolled(offset, button(44), header: header)),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
      expect(
        await audit(tester, scrolled(offset - 12, button(30), header: header)),
        ['點擊區小於 44×44：目標 120x30'],
      );
    });
  }

  testWidgets('巢狀捲動：44 不誤報，30 抓得到', (tester) async {
    Widget nested(double height) => SingleChildScrollView(
      controller: ScrollController(initialScrollOffset: 20),
      child: Column(
        children: [
          SizedBox(
            height: 300,
            child: scrolled(190, button(height), header: false),
          ),
          const SizedBox(height: 1600),
        ],
      ),
    );
    expect(await audit(tester, nested(44)), isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(await audit(tester, nested(30)), ['點擊區小於 44×44：目標 120x30']);
  });

  testWidgets('捲動區裡被固定裁小的按鈕抓得到', (tester) async {
    expect(
      await audit(
        tester,
        scrolled(
          0,
          Align(
            alignment: Alignment.topLeft,
            child: ClipRect(
              child: SizedBox(
                width: 120,
                height: 30,
                child: OverflowBox(
                  maxHeight: 44,
                  alignment: Alignment.topLeft,
                  child: button(44),
                ),
              ),
            ),
          ),
        ),
      ),
      ['點擊區小於 44×44：目標 120x30'],
    );
  });

  testWidgets('不能捲動、被螢幕下緣切掉的按鈕抓得到', (tester) async {
    expect(
      await audit(
        tester,
        Stack(children: [Positioned(left: 0, top: 832, child: button(44))]),
      ),
      ['點擊區小於 44×44：目標 120x20'],
    );
  });
}
