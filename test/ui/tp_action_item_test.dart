import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_action_item.dart';

void main() {
  const sharedActions = <TpActionItem<String>>[
    TpActionItem(value: 'edit', label: '行程資料', icon: CupertinoIcons.pencil),
    TpActionItem(
      value: 'delete',
      label: '刪除行程',
      icon: CupertinoIcons.delete,
      selected: true,
      dividerBefore: true,
      role: TpActionRole.destructive,
    ),
  ];

  test('one action list carries renderer-independent semantics', () {
    expect(sharedActions.last.role, TpActionRole.destructive);
    expect(sharedActions.first.selected, isFalse);
    expect(sharedActions.last.selected, isTrue);
    expect(sharedActions.last.dividerBefore, isTrue);
    expect(sharedActions.map((action) => action.value), ['edit', 'delete']);
  });

  test('分組線只在兩個有內容的組之間；空的組連分組線一起拿掉', () {
    const a = TpActionItem(value: 'a', label: 'A');
    const b = TpActionItem(value: 'b', label: 'B', enabled: false);
    const c = TpActionItem(
      value: 'c',
      label: 'C',
      icon: CupertinoIcons.delete,
      role: TpActionRole.destructive,
    );
    final joined = joinActionGroups([
      const <TpActionItem<String>>[],
      [a, b],
      const <TpActionItem<String>>[],
      [c],
    ]);
    expect(joined.map((item) => item.value), ['a', 'b', 'c']);
    expect(joined.map((item) => item.dividerBefore), [false, false, true]);
    expect(joined[1].enabled, isFalse);
    expect(joined[2].icon, CupertinoIcons.delete);
    expect(joined[2].role, TpActionRole.destructive);
  });
}
