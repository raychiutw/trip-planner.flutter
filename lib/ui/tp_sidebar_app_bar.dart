import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'tp_app_bar.dart';
import 'tp_root_scaffold.dart';

/// 側欄收起時，在子頁標題列的返回鈕前面加上叫出側欄的按鈕。
class TpSidebarAppBar extends StatelessWidget implements PreferredSizeWidget {
  const TpSidebarAppBar(this.child, {super.key});

  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) {
    final openSidebar = TpRootSidebarScope.openerOf(context);
    return ColoredBox(
      color: openSidebar == null
          ? Colors.transparent
          : Theme.of(context).scaffoldBackgroundColor,
      child: Row(
        children: [
          if (openSidebar != null)
            SafeArea(
              right: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(left: TpSpacing.s4),
                child: Center(
                  widthFactor: 1,
                  child: TpToolbarIconButton(
                    key: const ValueKey('app-sidebar-open'),
                    icon: CupertinoIcons.sidebar_left,
                    tooltip: '顯示側欄',
                    onPressed: openSidebar,
                  ),
                ),
              ),
            ),
          Expanded(
            key: const ValueKey('tp-sidebar-app-bar-content'),
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: openSidebar != null,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

extension TpSidebarAppBarX on PreferredSizeWidget {
  PreferredSizeWidget withSidebarButton() => TpSidebarAppBar(this);
}
