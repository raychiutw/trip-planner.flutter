import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_compact_date_field.dart';
import 'package:tripline/ui/tp_compact_time_field.dart';
import 'package:tripline/ui/tp_form.dart';
import 'package:tripline/ui/tp_picker_field.dart';

Future<void> _pump(
  WidgetTester tester,
  List<Widget> children, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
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
      home: Scaffold(
        body: ListView(padding: const EdgeInsets.all(16), children: children),
      ),
    ),
  );
}

void main() {
  testWidgets('一組欄位是一張圓角卡片：名稱在左、目前值在右，讀屏一次念完', (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    await _pump(tester, [
      TpFormSection(
        title: '日期',
        footer: '共 5 天',
        children: [
          TpFormRow(label: '目的地', value: '沖繩', onTap: () => opened++),
          TpFormRow(label: '國家', value: '日本'),
        ],
      ),
    ]);

    final card = tester.widget<Material>(
      find.ancestor(of: find.text('目的地'), matching: find.byType(Material)).last,
    );
    expect(card, isNotNull);
    expect(tester.getRect(find.text('目的地')).left, 32);
    expect(
      tester.getRect(find.text('沖繩')).left,
      greaterThan(tester.getRect(find.text('目的地')).right),
    );
    expect(tester.getRect(find.text('日本')).right, 358);
    expect(tester.getSize(find.byType(TpFormRow).first).height, 52);
    expect(
      tester.getSemantics(find.bySemanticsLabel('目的地')),
      isSemantics(label: '目的地', value: '沖繩', isButton: true),
    );
    await tester.tap(find.text('沖繩'));
    expect(opened, 1);
    handle.dispose();
  });

  testWidgets('日期在欄位下方展開，選了就更新；同一組只展開一個', (tester) async {
    final group = TpTimeFieldGroup();
    addTearDown(group.dispose);
    DateTime? start = DateTime(2026, 7, 1);
    await _pump(tester, [
      StatefulBuilder(
        builder: (context, setState) => TpFormSection(
          children: [
            TpCompactDateField(
              label: '開始',
              value: start,
              firstDate: DateTime(2026, 7),
              lastDate: DateTime(2027, 7, 31),
              group: group,
              buttonKey: const ValueKey('start'),
              onChanged: (value) => setState(() => start = value),
            ),
            TpCompactDateField(
              label: '結束',
              value: null,
              firstDate: DateTime(2026, 7),
              lastDate: DateTime(2027, 7, 31),
              group: group,
              buttonKey: const ValueKey('end'),
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    ]);

    await tester.tap(find.byKey(const ValueKey('start')));
    await tester.pumpAndSettle();
    final calendar = tester.getRect(find.byType(CalendarDatePicker));
    expect(
      calendar.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('start'))).bottom,
      ),
    );
    expect(
      calendar.bottom,
      lessThanOrEqualTo(tester.getRect(find.text('結束')).top),
    );
    expect(start, DateTime(2026, 7, 1));

    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    expect(start, DateTime(2026, 7, 15));
    expect(find.textContaining('July 15, 2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('end')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
  });

  testWidgets('只換年份是在翻頁，不算選了日期', (tester) async {
    final picked = <DateTime>[];
    await _pump(tester, [
      TpCompactDateField(
        label: '開始',
        value: DateTime(2026, 7, 1),
        firstDate: DateTime(2020),
        lastDate: DateTime(2030, 12, 31),
        buttonKey: const ValueKey('start'),
        onChanged: picked.add,
      ),
    ]);
    await tester.tap(find.byKey(const ValueKey('start')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('July 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2027'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
    await tester.tap(find.text('1'));
    expect(picked, [DateTime(2027, 7, 1)]);
  });

  testWidgets('輸入列有字之後讀屏仍念得出欄位名稱', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = TextEditingController(text: '沖繩五日');
    addTearDown(controller.dispose);
    await _pump(tester, [
      TpFormSection(
        children: [
          TpFormTextField(
            controller: controller,
            label: '行程名稱',
            fieldKey: const ValueKey('name'),
          ),
        ],
      ),
    ]);
    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(label: '行程名稱', value: '沖繩五日', isTextField: true),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('name'))).height,
      greaterThanOrEqualTo(44),
    );
    handle.dispose();
  });

  testWidgets('最大字級：名稱與值上下排，不溢位', (tester) async {
    await _pump(textScale: 3.1, tester, [
      TpFormSection(
        title: '預設',
        children: [
          TpFormRow(label: '目的地', value: '沖繩、東京、京都', onTap: () {}),
          TpPickerField<String>(
            label: '本國幣別',
            grouped: true,
            value: 'TWD',
            options: const {'TWD': '新臺幣 TWD'},
            onChanged: (_) {},
          ),
          TpFormCheckRow(
            label: 'JPY',
            subtitle: '日圓',
            checked: true,
            onChanged: (_) {},
          ),
        ],
      ),
    ]);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.text('沖繩、東京、京都')).top,
      greaterThanOrEqualTo(tester.getRect(find.text('目的地')).bottom),
    );
  });
}
