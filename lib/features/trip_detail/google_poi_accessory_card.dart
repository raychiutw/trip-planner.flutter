import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../ui/tp_glass_surface.dart';
import '../map/map_adapter.dart';
import '../../theme/button_styles.dart';

class GooglePoiAccessoryCard extends StatelessWidget {
  const GooglePoiAccessoryCard({
    super.key,
    required this.selection,
    required this.onClose,
    required this.onOpen,
  });

  final GoogleMapPoiSelection selection;
  final VoidCallback onClose;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = tpBarForeground(context);
    final name = selection.name.trim().isEmpty
        ? 'Google 地圖地點'
        : selection.name.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s2),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.location_solid,
                  size: 20,
                  color: foreground,
                ),
                const SizedBox(width: TpSpacing.s2),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    // 與行程 POI 卡同為緊湊的底部 accessory：高度固定 88，扣掉 44 的開啟鈕只剩 44，
                    // 兩行 17pt（22 行高）剛好 44 沒有餘裕；維持 15pt 兩行（40）。
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('google-poi-close'),
                  constraints: const BoxConstraints.tightFor(
                    width: TpSpacing.tapMin,
                    height: TpSpacing.tapMin,
                  ),
                  tooltip: '關閉 Google 地圖地點',
                  onPressed: onClose,
                  icon: Icon(CupertinoIcons.xmark, color: foreground),
                ),
              ],
            ),
          ),
          SizedBox(
            height: TpSpacing.tapMin,
            child: Align(
              alignment: Alignment.centerRight,
              child: Semantics(
                button: true,
                label: '在 Google 地圖開啟$name，將離開 Tripline',
                excludeSemantics: true,
                child: TextButton.icon(
                  key: const ValueKey('google-poi-open'),
                  style:
                      tpButtonStyle(
                        Theme.of(context),
                        size: TpButtonSize.inline,
                        role: TpButtonRole.plain,
                      ).copyWith(
                        foregroundColor: WidgetStatePropertyAll(foreground),
                      ),
                  onPressed: onOpen,
                  icon: const Icon(CupertinoIcons.arrow_up_right, size: 18),
                  label: const Text('在 Google 地圖開啟'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
