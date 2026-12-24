import 'package:flutter/material.dart';

import '../app/adaptive.dart' show appIsRegularSizeClass;
import '../theme/button_styles.dart';
import 'tp_activity_indicator.dart';

export '../theme/button_styles.dart' show TpButtonRole, TpButtonSize;

/// 內容裡的文字按鈕共用做法：只選尺寸與主次，高度、字級、顏色與點擊區由
/// [tpButtonStyle] 決定。沒指定時 `FilledButton`／`OutlinedButton`／`TextButton`
/// 也走同一份樣式（主要膠囊／灰底膠囊／內容裡的膠囊）。
class TpButton extends StatelessWidget {
  const TpButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = TpButtonSize.capsule,
    this.role = TpButtonRole.primary,
    this.icon,
    this.busy = false,
    this.busyLabel,
  });

  final String label;

  /// 為 null 時停用。
  final VoidCallback? onPressed;
  final TpButtonSize size;
  final TpButtonRole role;
  final IconData? icon;

  /// 進行中：停用並把圖示換成進度圈，文字與寬度不跳動。
  final bool busy;

  /// 進行中由讀屏宣告的名稱；[label] 已經說明進度時不用給。
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = tpButtonStyle(Theme.of(context), size: size, role: role);
    final action = busy ? null : onPressed;
    final text = Text(label, textAlign: TextAlign.center);
    final leading = busy
        ? Semantics(
            liveRegion: busyLabel != null,
            label: busyLabel,
            child: TpActivityIndicator(
              color: scheme.onSurfaceVariant,
              dimension: 17,
            ),
          )
        : icon == null
        ? null
        : Icon(icon);
    final button = switch (role) {
      TpButtonRole.primary => FilledButton.icon(
        style: style,
        onPressed: action,
        icon: leading,
        label: text,
      ),
      TpButtonRole.secondary => OutlinedButton.icon(
        style: style,
        onPressed: action,
        icon: leading,
        label: text,
      ),
      TpButtonRole.destructive || TpButtonRole.plain => TextButton.icon(
        style: style,
        onPressed: action,
        icon: leading,
        label: text,
      ),
    };
    if (size != TpButtonSize.wide) return button;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: appIsRegularSizeClass(context)
              ? TpButtonSize.wideMaxWidth
              : double.infinity,
        ),
        child: SizedBox(width: double.infinity, child: button),
      ),
    );
  }
}
