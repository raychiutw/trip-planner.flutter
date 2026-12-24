import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app/root_tabs.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_large_content_viewer.dart';
import '../../theme/button_styles.dart';

/// root tabs；套件負責選取指示、點選與拖曳。
/// App 只整合品牌前景、媒體背景、無障礙與佔位，不隨捲動縮小。
class AppleRootTabBar extends StatefulWidget {
  const AppleRootTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.inline = false,
    this.focusNodes,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool inline;
  final List<FocusNode>? focusNodes;

  @override
  State<AppleRootTabBar> createState() => _AppleRootTabBarState();
}

class _AppleRootTabBarState extends State<AppleRootTabBar> {
  void _select(int index) {
    widget.onSelected(index);
    // branch 的 Navigator 會先接手焦點；導覽完成後留在使用者剛操作的 tab，
    // 讓下一次 Tab／Shift-Tab 繼續走五個 root tabs。
    final node = widget.focusNodes?[index];
    if (node != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (node.context != null) node.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('apple-root-tab-bar'),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TpRootTabGeometry.horizontalMargin,
          0,
          TpRootTabGeometry.horizontalMargin,
          widget.inline
              ? TpSpacing.s2
              : TpRootTabGeometry.bottomOffset(context),
        ),
        child: _buildBar(context),
      ),
    );
  }

  Widget _buildBar(BuildContext context) {
    final inline = widget.inline;
    final selectedIndex = widget.selectedIndex;
    final tabBar = TpNavigationGlassTabBar(
      inline: inline,
      selectedIndex: selectedIndex,
      onSelected: _select,
      tabs: [
        for (final destination in RootTab.values)
          GlassTab(
            icon: Icon(destination.icon),
            activeIcon: Icon(destination.activeIcon),
            label: destination.label,
            semanticLabel: destination.label,
          ),
      ],
    );
    // 1.4.1 的 tab 內容把 onTap 傳成 null，鍵盤與讀屏啟用沒有回呼。
    // 只補可穿透指標的無障礙區域；點選與拖曳仍由底下的套件處理。
    return Stack(
      children: [
        ExcludeFocus(
          child: ExcludeSemantics(
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TpCappedLabel.scaler(context)),
              child: tabBar,
            ),
          ),
        ),
        Positioned.fill(
          child: Row(
            children: [
              for (var index = 0; index < RootTab.values.length; index++)
                Expanded(
                  child: TpLargeContentViewer(
                    label: RootTab.values[index].label,
                    icon: RootTab.values[index].activeIcon,
                    labelFontSize: TpRootTabGeometry.labelFontSize,
                    child: Semantics(
                      key: ValueKey(
                        inline
                            ? 'regular-root-tab-${RootTab.values[index].label}'
                            : 'root-tab-${RootTab.values[index].label}',
                      ),
                      label: RootTab.values[index].label,
                      selected: index == selectedIndex,
                      button: true,
                      onTap: () => _select(index),
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: TextButton(
                            style: tpButtonStyle(
                              Theme.of(context),
                              size: TpButtonSize.capsule,
                              role: TpButtonRole.plain,
                            ),
                            focusNode: widget.focusNodes?[index],
                            onPressed: () => _select(index),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
