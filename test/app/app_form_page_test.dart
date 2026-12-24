import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/accessibility_scope.dart';
import 'package:tripline/app/adaptive.dart';
import 'package:tripline/app/app_form_page.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_dialog.dart';

const _phone = Size(390, 844);
const _pad = Size(1024, 768);

class _Form extends StatefulWidget {
  const _Form({this.submit});

  final Future<bool> Function(String text)? submit;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final ok = await widget.submit!(_text.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = ok ? null : '建立失敗，請稍後再試';
    });
  }

  @override
  Widget build(BuildContext context) => AppFormPage(
    title: '新增東西',
    action: AppFormAction(
      label: '建立',
      busyLabel: '建立中',
      onPressed: _text.text.isEmpty ? null : _submit,
    ),
    hasChanges: _text.text.isNotEmpty,
    busy: _busy,
    error: _error,
    onRetry: _submit,
    children: [
      Material(
        type: MaterialType.transparency,
        child: TextField(
          key: const ValueKey('field'),
          controller: _text,
          onChanged: (_) => setState(() {}),
        ),
      ),
      TextButton(
        onPressed: () => pushAppFormStep(
          context,
          (_) =>
              const AppFormPage.step(title: '下一步', children: [Text('下一步的內容')]),
        ),
        child: const Text('往下一步'),
      ),
      const SizedBox(height: 1200),
    ],
  );
}

Future<void> _open(
  WidgetTester tester, {
  Size size = _phone,
  WidgetBuilder? builder,
  TextScaler textScaler = TextScaler.noScaling,
  bool highContrast = false,
  bool reduceTransparency = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(highContrast: highContrast),
      builder: (context, child) => AppAccessibilityScope(
        reduceTransparency: reduceTransparency,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: textScaler, highContrast: highContrast),
          child: child!,
        ),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showAppTaskSheet<void>(
                context,
                builder: builder ?? (_) => const _Form(),
              ),
              child: const Text('開啟'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('開啟'));
  await tester.pumpAndSettle();
}

Finder _button(String label) =>
    find.descendant(of: _header, matching: find.byTooltip(label));
final _header = find.byKey(const ValueKey('app-form-header'));
final _discard = find.text('捨棄變更');

Future<void> _type(WidgetTester tester, [String text = '京都']) async {
  await tester.enterText(find.byKey(const ValueKey('field')), text);
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [('手機', _phone), ('iPad', _pad)]) {
    group(name, () {
      testWidgets('左 ✕ 右 ✓ 都是 44pt，標題置中；必填未完成時 ✓ 停用且留在原位', (tester) async {
        final handle = tester.ensureSemantics();
        await _open(tester, size: size);

        final cancel = tester.getRect(_button('取消'));
        final confirm = tester.getRect(_button('建立'));
        final title = tester.getRect(find.text('新增東西'));
        final window = tester.getRect(_header);
        expect(cancel.width, closeTo(44, 0.1));
        expect(cancel.height, closeTo(44, 0.1));
        expect(confirm.width, closeTo(44, 0.1));
        expect(confirm.height, closeTo(44, 0.1));
        expect(cancel.left - window.left, closeTo(16, 0.01));
        expect(window.right - confirm.right, closeTo(16, 0.01));
        expect(title.center.dx, closeTo(window.center.dx, 0.5));
        expect(title.center.dy, closeTo(confirm.center.dy, 1));
        expect(find.text('取消'), findsNothing);
        expect(find.text('建立'), findsNothing);
        expect(
          tester.getSemantics(find.bySemanticsLabel('建立')),
          isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
        );

        await _type(tester);

        expect(tester.getRect(_button('建立')), confirm);
        expect(
          tester.getSemantics(find.bySemanticsLabel('建立')),
          isSemantics(isButton: true, hasEnabledState: true, isEnabled: true),
        );
        handle.dispose();
      });

      testWidgets('沒改過按 ✕ 直接關閉', (tester) async {
        await _open(tester, size: size);
        await tester.tap(_button('取消'));
        await tester.pumpAndSettle();
        expect(_discard, findsNothing);
        expect(_header, findsNothing);
      });

      testWidgets('改過按 ✕ 只問「捨棄變更」，點旁邊回到編輯，選了才關閉', (tester) async {
        await _open(tester, size: size);
        await _type(tester);

        final cancel = tester.getRect(_button('取消'));
        await tester.tap(_button('取消'));
        await tester.pumpAndSettle();
        expect(_discard, findsOneWidget);
        expect(find.byType(TpAlertDialog), findsNothing);
        expect(
          (tester.getTopLeft(_discard) - cancel.topLeft).distance,
          lessThan(120),
          reason: '確認從按鈕位置展開',
        );

        await tester.tapAt(
          tester.getRect(_header).bottomCenter + const Offset(0, 300),
        );
        await tester.pumpAndSettle();
        expect(_discard, findsNothing);
        expect(find.text('京都'), findsOneWidget);

        await tester.tap(_button('取消'));
        await tester.pumpAndSettle();
        await tester.tap(_discard);
        await tester.pumpAndSettle();
        expect(_header, findsNothing);
      });

      testWidgets('往下滑：沒改過就關閉，改過先問並留在原位', (tester) async {
        await _open(tester, size: size);
        final top = tester.getTopLeft(_header);
        await _type(tester);
        await tester.fling(find.text('新增東西'), const Offset(0, 500), 1500);
        await tester.pumpAndSettle();
        expect(_discard, findsOneWidget);
        expect(tester.getTopLeft(_header), top);
        await tester.tap(_discard);
        await tester.pumpAndSettle();
        expect(_header, findsNothing);

        await tester.tap(find.text('開啟'));
        await tester.pumpAndSettle();
        await tester.fling(find.text('新增東西'), const Offset(0, 500), 1500);
        await tester.pumpAndSettle();
        expect(_header, findsNothing);
      });

      testWidgets('系統返回與 Esc：改過先問，再按一次只收起詢問', (tester) async {
        await _open(tester, size: size);
        await _type(tester);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_discard, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_discard, findsNothing);
        expect(find.text('京都'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_discard, findsOneWidget);
      });

      testWidgets('送出中：✓ 換成進度、✕ 停用、關不掉也不會送第二次；失敗保留輸入並可重試', (tester) async {
        final handle = tester.ensureSemantics();
        final sent = <String>[];
        var pending = Completer<bool>();
        await _open(
          tester,
          size: size,
          builder: (_) => _Form(
            submit: (text) {
              sent.add(text);
              return pending.future;
            },
          ),
        );
        await _type(tester);
        await tester.tap(_button('建立'));
        await tester.pump();
        await tester.tap(_button('建立'), warnIfMissed: false);
        await tester.tap(_button('取消'), warnIfMissed: false);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 400));

        expect(sent, ['京都']);
        expect(_discard, findsNothing);
        expect(find.bySemanticsLabel('建立中'), findsOneWidget);
        expect(
          tester.getSemantics(find.bySemanticsLabel('取消')),
          isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
        );

        pending.complete(false);
        await tester.pumpAndSettle();
        expect(find.text('建立失敗，請稍後再試'), findsOneWidget);
        expect(find.text('京都'), findsOneWidget);

        pending = Completer<bool>()..complete(true);
        await tester.tap(find.text('重試'));
        await tester.pumpAndSettle();
        expect(sent, ['京都', '京都']);
        handle.dispose();
      });

      testWidgets('下一步在同一個視窗裡推入，左上是 ‹，返回後輸入還在', (tester) async {
        await _open(tester, size: size);
        await _type(tester);
        final window = tester.getRect(_header);
        await tester.tap(find.text('往下一步'));
        await tester.pumpAndSettle();

        expect(find.text('下一步的內容'), findsOneWidget);
        expect(tester.getRect(_header), window);
        expect(_button('取消'), findsNothing);
        await tester.tap(_button('Back'));
        await tester.pumpAndSettle();
        expect(find.text('京都'), findsOneWidget);
        expect(_discard, findsNothing);
      });
    });
  }

  testWidgets('手機貼底、iPad 置中；調整大小換版面時輸入不會消失', (tester) async {
    await _open(tester);
    await _type(tester);
    expect(tester.getRect(_header).width, greaterThan(360));
    expect(tester.getRect(_header).top, lessThan(40));

    tester.view.physicalSize = _pad;
    await tester.pumpAndSettle();
    final pad = tester.getRect(_header);
    expect(pad.width, 560);
    expect(pad.center.dx, 512);
    expect(find.text('京都'), findsOneWidget);

    tester.view.physicalSize = _phone;
    await tester.pumpAndSettle();
    expect(find.text('京都'), findsOneWidget);
    await tester.tap(_button('取消'));
    await tester.pumpAndSettle();
    await tester.tap(_discard);
    await tester.pumpAndSettle();
    expect(_header, findsNothing);
  });

  testWidgets('自動儲存只有 ✓「完成」', (tester) async {
    var done = 0;
    await _open(
      tester,
      builder: (_) => AppFormPage.autoSave(
        title: '編輯東西',
        onDone: () => done++,
        children: const [Text('內容')],
      ),
    );
    expect(_button('取消'), findsNothing);
    await tester.tap(_button('完成'));
    expect(done, 1);
  });

  testWidgets('只供檢視只有 ✕「關閉」', (tester) async {
    await _open(
      tester,
      builder: (_) =>
          const AppFormPage.viewer(title: '看東西', children: [Text('內容')]),
    );
    expect(_button('取消'), findsNothing);
    await tester.tap(_button('關閉'));
    await tester.pumpAndSettle();
    expect(_header, findsNothing);
  });

  testWidgets('沒有清楚符號的動作用文字膠囊，外形仍高 44', (tester) async {
    await _open(
      tester,
      builder: (_) => AppFormPage(
        title: '移動停留點',
        hasChanges: false,
        action: AppFormAction.text(label: '移動', onPressed: () {}),
        children: const [Text('內容')],
      ),
    );
    expect(tester.getSize(find.widgetWithText(TextButton, '移動')).height, 44);
  });

  for (final (name, contrast, reduce) in [
    ('提高對比', true, false),
    ('降低透明度', false, true),
  ]) {
    testWidgets('最大字級與$name：標題不壓按鈕，仍可詢問捨棄', (tester) async {
      await _open(
        tester,
        textScaler: const TextScaler.linear(3.1),
        highContrast: contrast,
        reduceTransparency: reduce,
      );
      await _type(tester);
      expect(tester.takeException(), isNull);
      final title = tester.getRect(find.text('新增東西'));
      expect(title.overlaps(tester.getRect(_button('取消'))), isFalse);
      expect(title.overlaps(tester.getRect(_button('建立'))), isFalse);
      await tester.tap(_button('取消'));
      await tester.pumpAndSettle();
      expect(_discard, findsOneWidget);
    });
  }

  testWidgets('內容從標題列底下捲過，標題後方仍是頁面色，沒有分隔線', (tester) async {
    await _open(
      tester,
      builder: (_) => const AppFormPage.viewer(
        title: '長內容',
        children: [
          ColoredBox(
            color: Color(0xFF123456),
            child: SizedBox(height: 3000, child: Text('內容')),
          ),
        ],
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final header = tester.getRect(_header);
    final surface = AppTheme.light().colorScheme.surface;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    late ByteData bytes;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & _phone);
      bytes = (await image.toByteData())!;
      image.dispose();
    });
    Color at(Offset p) {
      final i = (p.dy.round() * _phone.width.round() + p.dx.round()) * 4;
      return Color.fromARGB(
        255,
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
    }

    expect(at(header.topLeft + const Offset(80, 34)), surface);
    expect(at(header.bottomLeft + const Offset(80, -2)), surface);
    expect(
      at(header.bottomLeft + const Offset(80, 40)),
      const Color(0xFF123456),
    );
  });

  testWidgets('捲到某一列時停在標題列下方，不會被蓋住', (tester) async {
    await _open(
      tester,
      builder: (_) => AppFormPage.viewer(
        title: '長內容',
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 60, child: Text('第$i列')),
        ],
      ),
    );
    await tester.ensureVisible(find.text('第5列'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('第5列')).top,
      greaterThanOrEqualTo(tester.getRect(_header).bottom - 0.01),
    );
  });
}
