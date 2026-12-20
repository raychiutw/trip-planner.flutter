import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 行程、地圖、分帳、收藏兩態都用實心字符，靠 tint 區分。Bot 沒有對應的
/// Cupertino 字符，用登記例外的 Material `smart_toy`：未選取外框、選取實心。
enum RootTab {
  // 前三個用 `CupertinoIcons`。`SFIcons` 的 glyph 墨跡沒有置中在字框裡
  // ——模擬器實測 60pt 下 `sf_suitcase_fill` 偏右 +9.7pt、`sf_suitcase`
  // +8.8pt,而三個 `CupertinoIcons` 都在 ±0.3pt 內;換算到 24pt 字符約偏
  // 4.8pt,與真機截圖量到的 5pt 吻合。混用兩個字型家族就會有一個對不齊。
  trips(
    label: '行程',
    path: '/trips',
    icon: CupertinoIcons.briefcase_fill,
    activeIcon: CupertinoIcons.briefcase_fill,
    hasSubpages: true,
  ),
  map(
    label: '地圖',
    path: '/map',
    icon: CupertinoIcons.map_fill,
    activeIcon: CupertinoIcons.map_fill,
  ),
  expense(
    label: '分帳',
    path: '/expense',
    icon: CupertinoIcons.arrow_right_arrow_left_circle_fill,
    activeIcon: CupertinoIcons.arrow_right_arrow_left_circle_fill,
  ),
  favorites(
    label: '收藏',
    path: '/favorites',
    icon: CupertinoIcons.heart_fill,
    activeIcon: CupertinoIcons.heart_fill,
    hasSubpages: true,
  ),
  bot(
    label: 'Bot',
    path: '/bot',
    icon: Icons.smart_toy_outlined,
    activeIcon: Icons.smart_toy,
  );

  const RootTab({
    required this.label,
    required this.path,
    required this.icon,
    required this.activeIcon,
    this.hasSubpages = false,
  });

  final String label;
  final String path;
  final IconData icon;
  final IconData activeIcon;
  final bool hasSubpages;
}
