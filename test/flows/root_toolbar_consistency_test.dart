/// 主分頁標題列的共同契約（#716）：右上「＋｜…或篩選」一顆膠囊加獨立帳號鈕，
/// 沒有可見頁面標題，分帳與地圖用同一顆玻璃膠囊切換行程。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_glass_surface.dart';

import '../support/hig_screenshot_scenes.dart';

final _header = find.byKey(const ValueKey('tp-root-glass-header'));
final _group = find.descendant(
  of: _header,
  matching: find.byType(TpToolbarActionGroup),
);
final _account = find.descendant(
  of: _header,
  matching: find.byType(TpAccountAvatarButton),
);
final _capsule = find.descendant(
  of: _header,
  matching: find.byType(TpNavigationGlassTitleSurface),
);

typedef _Page = ({String name, String location, String add, String menu});

const _toolbarPages = <_Page>[
  (
    name: '我的行程',
    location: '/trips',
    add: 'trips-create-button',
    menu: 'trips-sort-button',
  ),
  (
    name: '分帳',
    location: '/expense?tripId=okinawa',
    add: 'expense-add',
    menu: 'expense-more',
  ),
  (
    name: '收藏',
    location: '/favorites',
    add: 'favorites-add-action',
    menu: 'favorites-sort-action',
  ),
];

Future<void> _pumpPage(
  WidgetTester tester,
  String location, {
  Size size = const Size(393, 852),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await runHigScene(
    tester,
    HigScene('root-toolbar', '#716', location: location, textScale: textScale),
    ThemeMode.light,
    (_) async {},
  );
}

void main() {
  for (final page in _toolbarPages) {
    for (final layout in [
      (size: const Size(393, 852), textScale: 1.0),
      (size: const Size(320, 568), textScale: 3.2),
    ]) {
      testWidgets('${page.name}：右上是「＋、選單」一顆膠囊與獨立帳號鈕'
          '（${layout.size.width.round()}pt、${layout.textScale} 倍字級）', (
        tester,
      ) async {
        await _pumpPage(
          tester,
          page.location,
          size: layout.size,
          textScale: layout.textScale,
        );

        final add = find.descendant(
          of: _group,
          matching: find.byKey(ValueKey(page.add)),
        );
        final menu = find.descendant(
          of: _group,
          matching: find.byKey(ValueKey(page.menu)),
        );
        expect(_group, findsOneWidget);
        expect(
          find.descendant(of: add, matching: find.byIcon(CupertinoIcons.add)),
          findsOneWidget,
        );
        final addRect = tester.getRect(add);
        final menuRect = tester.getRect(menu);
        final accountRect = tester.getRect(_account);
        expect(addRect.right, lessThanOrEqualTo(menuRect.left));
        expect(
          tester.getRect(_group).right,
          lessThanOrEqualTo(accountRect.left),
        );
        expect(
          find.ancestor(of: _account, matching: _group),
          findsNothing,
          reason: '帳號鈕獨立一顆',
        );
        for (final rect in [addRect, menuRect, accountRect]) {
          expect(rect.width, greaterThanOrEqualTo(44));
          expect(rect.height, greaterThanOrEqualTo(44));
        }
        expect(accountRect.right, tester.getRect(_header).right);
        if (_capsule.evaluate().isNotEmpty) {
          expect(
            tester.getRect(_capsule).right,
            lessThanOrEqualTo(tester.getRect(_group).left),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('${page.name}：選單裡不再重複新增', (tester) async {
      await _pumpPage(tester, page.location);
      await tester.tap(find.byKey(ValueKey(page.menu)));
      await higSettle(tester);

      expect(find.text('新增行程'), findsNothing);
      expect(find.text('新增支出'), findsNothing);
      expect(find.text('新增景點'), findsNothing);
      expect(
        find.byIcon(CupertinoIcons.add),
        findsOneWidget,
        reason: '只剩標題列那一顆',
      );
    });
  }

  for (final (name, location, firstContent) in [
    ('我的行程', '/trips', const ValueKey('trips-search-field')),
    ('分帳', '/expense?tripId=okinawa', const ValueKey('expense-empty')),
    ('收藏', '/favorites', const ValueKey('favorites-search-input')),
    ('Bot', '/bot', const ValueKey('bot-intro')),
  ]) {
    testWidgets('$name：沒有可見標題、內容往上補滿，讀屏仍有頁面標題', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpPage(tester, location);

      void expectOnlySemanticTitle() {
        expect(
          find.descendant(of: _header, matching: find.text(name)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.text(name),
          ),
          findsNothing,
        );
        expect(
          tester.getSemantics(
            find.descendant(of: _header, matching: find.bySemanticsLabel(name)),
          ),
          matchesSemantics(label: name, isHeader: true),
        );
      }

      expectOnlySemanticTitle();
      expect(
        tester.getRect(find.byKey(firstContent)).top -
            tester.getRect(_header).bottom,
        inInclusiveRange(0, TpSpacing.s5 + 1),
      );

      await tester.drag(
        find.byKey(const ValueKey('tp-root-scroll-view')),
        const Offset(0, -400),
      );
      await higSettle(tester);
      expectOnlySemanticTitle();
      semantics.dispose();
    });
  }

  for (final (name, location) in [
    ('分帳', '/expense?tripId=okinawa'),
    ('地圖', '/map?tripId=okinawa'),
  ]) {
    testWidgets('$name：行程下拉是標題列左側的玻璃膠囊', (tester) async {
      await _pumpPage(tester, location);

      expect(_capsule, findsOneWidget);
      expect(
        find.descendant(
          of: _capsule,
          matching: find.byKey(const ValueKey('trip-title-button')),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(_capsule).left, tester.getRect(_header).left);
      expect(tester.getRect(_capsule).height, 44);
    });
  }

  testWidgets('分帳捲動後仍可從標題列切換行程', (tester) async {
    await _pumpPage(tester, '/expense?tripId=okinawa');
    await tester.drag(
      find.byKey(const ValueKey('tp-root-scroll-view')),
      const Offset(0, -400),
    );
    await higSettle(tester);

    await tester.tap(find.byKey(const ValueKey('trip-title-button')));
    await higSettle(tester);
    expect(find.byKey(const ValueKey('trip-picker-sheet')), findsOneWidget);
  });

  for (final location in ['/trips', '/favorites', '/bot']) {
    testWidgets('$location 沒有行程下拉', (tester) async {
      await _pumpPage(tester, location);
      expect(_capsule, findsNothing);
      expect(find.byKey(const ValueKey('trip-title-button')), findsNothing);
    });
  }
}
