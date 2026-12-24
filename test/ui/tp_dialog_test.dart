import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_action_item.dart';

import '../support/look_audit.dart';

Future<void> _open(
  WidgetTester tester,
  FutureOr<Object?> Function(BuildContext context) open, {
  ThemeData? theme,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => open(context),
            child: const Text('開'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('開'));
  await tester.pumpAndSettle();
}

Future<bool> _confirm(
  BuildContext context, {
  String confirmLabel = '刪除',
  String message = '此動作無法復原。',
}) => showAppConfirm(
  context,
  title: '刪除停留點',
  message: message,
  confirmLabel: confirmLabel,
  isDestructive: true,
);

Future<String?> _sheet(BuildContext context) => showAppActionSheet<String>(
  context,
  title: '移除旅伴',
  message: '對方會失去這趟行程。',
  actions: const [
    TpActionItem(value: 'keep', label: '改為檢視'),
    TpActionItem(value: 'x', label: '移除', role: TpActionRole.destructive),
  ],
);

Color _backdropOf(WidgetTester tester, Finder text) {
  Color? color;
  tester.element(text).visitAncestorElements((ancestor) {
    color = switch (ancestor.widget) {
      ColoredBox(:final color) => color,
      DecoratedBox(decoration: BoxDecoration(:final color)) => color,
      _ => null,
    };
    return color == null || color!.a == 0;
  });
  return color!;
}

Color? _colorOf(WidgetTester tester, String label) => tester
    .widget<RichText>(
      find.descendant(of: find.text(label), matching: find.byType(RichText)),
    )
    .text
    .style
    ?.color;

void main() {
  for (final (name, theme, card, text, secondary, tint, red) in [
    (
      '淺色',
      AppTheme.light(),
      0xFFFDF9F2,
      0xFF2A1F18,
      0xFF655241,
      0xFF6A4826,
      0xFFB3261E,
    ),
    (
      '深色',
      AppTheme.dark(),
      0xFF2D231B,
      0xFFF3E9DC,
      0xFFC3B19E,
      0xFFE8CAA6,
      0xFFFF8A7A,
    ),
  ]) {
    testWidgets('$name：確認框的底與文字照色票', (tester) async {
      await _open(tester, _confirm, theme: theme);
      for (final label in ['刪除停留點', '此動作無法復原。', '取消', '刪除']) {
        expect(
          _backdropOf(tester, find.text(label)),
          Color(card),
          reason: label,
        );
      }
      expect(_colorOf(tester, '刪除停留點'), Color(text));
      expect(_colorOf(tester, '此動作無法復原。'), Color(text));
      expect(_colorOf(tester, '取消'), Color(tint));
      expect(_colorOf(tester, '刪除'), Color(red));
      expect(lookViolations(tester, scheme: theme.colorScheme), isEmpty);
    });

    testWidgets('$name：確認框與動作表的字距是 0', (tester) async {
      double? spacing(String label) => tester
          .widget<RichText>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style
          ?.letterSpacing;
      await _open(tester, _confirm, theme: theme);
      for (final label in ['刪除停留點', '此動作無法復原。', '取消', '刪除']) {
        expect(spacing(label) ?? 0, 0, reason: label);
      }
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await _open(tester, _sheet, theme: theme);
      for (final label in ['移除旅伴', '對方會失去這趟行程。', '改為檢視', '取消']) {
        expect(spacing(label) ?? 0, 0, reason: label);
      }
    });

    testWidgets('$name：動作表的底與文字照色票，取消自成一塊', (tester) async {
      await _open(tester, _sheet, theme: theme);
      for (final label in ['移除旅伴', '對方會失去這趟行程。', '改為檢視', '移除', '取消']) {
        expect(
          _backdropOf(tester, find.text(label)),
          Color(card),
          reason: label,
        );
      }
      expect(_colorOf(tester, '移除旅伴'), Color(secondary));
      expect(_colorOf(tester, '對方會失去這趟行程。'), Color(secondary));
      expect(_colorOf(tester, '改為檢視'), Color(tint));
      expect(_colorOf(tester, '取消'), Color(tint));
      expect(_colorOf(tester, '移除'), Color(red));
      expect(
        tester
                .getRect(find.widgetWithText(CupertinoActionSheetAction, '取消'))
                .top -
            tester
                .getRect(find.widgetWithText(CupertinoActionSheetAction, '移除'))
                .bottom,
        closeTo(8, 0.01),
      );
      expect(lookViolations(tester, scheme: theme.colorScheme), isEmpty);
    });
  }

  testWidgets('兩個短動作並排等寬，安全選項加粗；放不下就直排', (tester) async {
    Rect action(String label) =>
        tester.getRect(find.widgetWithText(CupertinoDialogAction, label));

    await _open(tester, _confirm);
    expect(action('取消').top, action('刪除').top);
    expect(action('取消').width, closeTo(action('刪除').width, 0.01));
    expect(action('取消').right, lessThan(action('刪除').left));
    expect(action('取消').height, greaterThanOrEqualTo(44));
    expect(
      tester
          .widget<CupertinoDialogAction>(
            find.widgetWithText(CupertinoDialogAction, '取消'),
          )
          .isDefaultAction,
      isTrue,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    const long = '刪除這一天與所有停留點';
    await _open(tester, (context) => _confirm(context, confirmLabel: long));
    expect(action('取消').bottom, lessThan(action(long).top));
    expect(action('取消').width, 270);
  });

  testWidgets('按下時該格變底色，移開手指不執行', (tester) async {
    bool? result;
    await _open(tester, (context) async => result = await _confirm(context));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('刪除')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      _backdropOf(tester, find.text('刪除')),
      isNot(const Color(0xFFFDF9F2)),
    );
    expect(_backdropOf(tester, find.text('取消')), const Color(0xFFFDF9F2));
    await gesture.moveTo(const Offset(5, 5));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('刪除停留點'), findsOneWidget);
  });

  testWidgets('按住後滑到另一個動作再放開，執行放開的那一個', (tester) async {
    bool? result;
    await _open(tester, (context) async => result = await _confirm(context));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('取消')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveTo(tester.getCenter(find.text('刪除')));
    await tester.pump();
    expect(
      _backdropOf(tester, find.text('刪除')),
      isNot(const Color(0xFFFDF9F2)),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('讀屏讀出提示框與每個按鈕，並能操作', (tester) async {
    final semantics = tester.ensureSemantics();
    bool? result;
    await _open(tester, (context) async => result = await _confirm(context));
    expect(find.bySemanticsLabel('Alert'), findsOneWidget);
    for (final label in ['取消', '刪除']) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    tester.semantics.tap(find.semantics.byLabel('刪除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    semantics.dispose();
  });

  testWidgets('最大字級的長說明可以捲動，動作仍看得到', (tester) async {
    await _open(
      tester,
      (context) => _confirm(context, message: '這段說明很長。' * 30),
      textScale: 3.2,
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);
    final cancel = tester.getRect(find.text('取消'));
    expect(cancel.bottom, lessThanOrEqualTo(568));
    expect(cancel.top, greaterThan(0));
  });
}
