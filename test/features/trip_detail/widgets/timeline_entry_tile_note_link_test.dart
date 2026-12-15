import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trip_detail/widgets/timeline_entry_tile.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/theme/app_theme.dart';

const _pdfUrl = 'https://www.yamakobus.jp/timetable/sample.pdf';

const _entry = TimelineEntry(
  id: 70,
  sortOrder: 0,
  version: 1,
  title: '那霸巴士總站',
  description: '搭 120 號公車，時刻表見 $_pdfUrl 。末班 21:30',
);

List<Map<Object?, Object?>> _mockLauncher(WidgetTester tester) {
  final calls = <Map<Object?, Object?>>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      calls.add(call.arguments as Map<Object?, Object?>);
    }
    return true;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
  return calls;
}

Future<int> _pumpExpanded(
  WidgetTester tester, {
  TimelineEntry entry = _entry,
  ThemeData? theme,
}) async {
  var cardTaps = 0;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(
        body: TimelineEntryTile(
          entry: entry,
          number: 1,
          expanded: true,
          onTap: () => cardTaps++,
        ),
      ),
    ),
  );
  return cardTaps;
}

Finder _details(int id) => find.byKey(ValueKey('entry-details-$id'));

Offset _urlOffset(WidgetTester tester, int id) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: _details(id), matching: find.byType(RichText)),
  );
  final plain = paragraph.text.toPlainText();
  final start = plain.indexOf(_pdfUrl);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start + 4, extentOffset: start + 5),
  );
  return paragraph.localToGlobal(boxes.first.toRect().center);
}

void main() {
  testWidgets('點備註裡的網址以外部瀏覽器開啟，不觸發卡片點擊', (tester) async {
    final calls = _mockLauncher(tester);
    var cardTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TimelineEntryTile(
            entry: _entry,
            number: 1,
            expanded: true,
            onTap: () => cardTaps++,
          ),
        ),
      ),
    );

    await tester.tapAt(_urlOffset(tester, 70));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single['url'], _pdfUrl);
    expect(calls.single['universalLinksOnly'], isFalse);
    expect(calls.single['useSafariVC'], isFalse);
    expect(cardTaps, 0);
  });

  testWidgets('長按備註出現系統選取選單，全選後可複製全文；長按網址不會開啟', (tester) async {
    final calls = _mockLauncher(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final cardTaps = await _pumpExpanded(tester);

    await tester.longPressAt(_urlOffset(tester, 70));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(cardTaps, 0);
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();

    expect(copied, _entry.description);
  });

  testWidgets('讀屏辨識網址為連結，啟用後以外部瀏覽器開啟', (tester) async {
    final semantics = tester.ensureSemantics();
    final calls = _mockLauncher(tester);
    await _pumpExpanded(tester);

    final link = find.semantics.byPredicate(
      (node) =>
          node.label == _pdfUrl &&
          node.flagsCollection.isLink &&
          node.getSemanticsData().hasAction(SemanticsAction.tap),
    );
    expect(link, findsOne);
    tester.semantics.tap(link);
    await tester.pumpAndSettle();

    expect(calls.single['url'], _pdfUrl);
    semantics.dispose();
  });

  for (final (name, theme) in [
    ('淺色', AppTheme.light()),
    ('深色', AppTheme.dark()),
  ]) {
    testWidgets('$name模式網址用品牌前景色加底線，其餘文字維持原色', (tester) async {
      await _pumpExpanded(tester, theme: theme);

      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: _details(70), matching: find.byType(RichText)),
      );
      final spans = <TextSpan>[];
      paragraph.text.visitChildren((span) {
        if (span is TextSpan && span.text != null) spans.add(span);
        return true;
      });
      final link = spans.singleWhere((span) => span.text == _pdfUrl);
      expect(link.style?.color, theme.colorScheme.primary);
      expect(link.style?.decoration, TextDecoration.underline);
      final rest = spans.where((span) => span.text != _pdfUrl);
      expect(rest.map((span) => span.text).join(), '搭 120 號公車，時刻表見  。末班 21:30');
      expect(rest.every((span) => span.style?.color == null), isTrue);
    });
  }

  testWidgets('網址後緊接中文標點時不把標點算進連結', (tester) async {
    final calls = _mockLauncher(tester);
    await _pumpExpanded(
      tester,
      entry: const TimelineEntry(
        id: 71,
        sortOrder: 0,
        version: 1,
        title: '首里城',
        note: '官網https://example.com/a?b=1，請先預約',
      ),
    );

    final link = find.semantics.byPredicate(
      (node) => node.flagsCollection.isLink,
    );
    expect(link, findsOne);
    tester.semantics.tap(link);
    await tester.pumpAndSettle();
    expect(calls.single['url'], 'https://example.com/a?b=1');
  });
}
