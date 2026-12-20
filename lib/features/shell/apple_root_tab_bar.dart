import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app/root_tabs.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_glass_surface.dart';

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
  final _largeContentViewer = OverlayPortalController();
  RootTab? _largeContentTab;

  void _showLargeContent(RootTab tab) {
    setState(() => _largeContentTab = tab);
    _largeContentViewer.show();
  }

  void _hideLargeContent() {
    if (_largeContentTab == null) return;
    _largeContentViewer.hide();
    setState(() => _largeContentTab = null);
  }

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
    final capped = TpRootTabGeometry.labelScaleCapped(context);
    return OverlayPortal(
      controller: _largeContentViewer,
      overlayChildBuilder: (context) => switch (_largeContentTab) {
        final RootTab tab => _LargeContentViewer(tab: tab),
        null => const SizedBox.shrink(),
      },
      child: KeyedSubtree(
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
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TpRootTabGeometry.labelScaler(context)),
            child: _buildBar(capped: capped),
          ),
        ),
      ),
    );
  }

  Widget _buildBar({required bool capped}) {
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
        ExcludeFocus(child: ExcludeSemantics(child: tabBar)),
        Positioned.fill(
          child: Row(
            children: [
              for (var index = 0; index < RootTab.values.length; index++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    excludeFromSemantics: true,
                    onLongPressStart: capped
                        ? (_) => _showLargeContent(RootTab.values[index])
                        : null,
                    onLongPressEnd: capped ? (_) => _hideLargeContent() : null,
                    onLongPressCancel: capped ? _hideLargeContent : null,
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
                            style: TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              padding: EdgeInsets.zero,
                              shape: const StadiumBorder(),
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

class _LargeContentViewer extends StatelessWidget {
  const _LargeContentViewer({required this.tab});

  final RootTab tab;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Center(
        child: ExcludeSemantics(
          child: Container(
            key: const ValueKey('root-tab-large-content-viewer'),
            width: 180,
            padding: const EdgeInsets.all(TpSpacing.s5),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(TpRadius.lg),
              boxShadow: [
                BoxShadow(
                  blurRadius: 24,
                  color: colors.shadow.withValues(alpha: 0.26),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(tab.activeIcon, size: 64, color: colors.primary),
                const SizedBox(height: TpSpacing.s2),
                MediaQuery.withNoTextScaling(
                  child: Text(
                    tab.label,
                    style: TextStyle(fontSize: 34, color: colors.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
