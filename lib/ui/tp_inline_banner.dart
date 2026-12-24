import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 內容裡的橫幅：預設紅底（`errorContainer`），衝突、載入失敗等需要使用者留意的訊息；
/// [TpInlineBanner.info] 是中性底色加圖示，說明目前狀態。
///
/// 是 `liveRegion`，出現時輔助技術會朗讀。[action] 靠右放在文字下方（重試、另存等）。
/// 筆記、交通、停留點編輯 sheet 共用；帶邊框與圖示的頁面級面板是另一種元件，不用這個。
class TpInlineBanner extends StatelessWidget {
  const TpInlineBanner({super.key, required this.message, this.action})
    : icon = null;

  const TpInlineBanner.info({
    super.key,
    required this.message,
    this.action,
    this.icon = CupertinoIcons.info_circle_fill,
  });

  final String message;
  final Widget? action;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(TpSpacing.s3),
        decoration: BoxDecoration(
          color: icon == null
              ? scheme.errorContainer
              : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(TpSpacing.s3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (icon case final icon?)
              Row(
                children: [
                  ExcludeSemantics(child: Icon(icon, color: scheme.primary)),
                  const SizedBox(width: TpSpacing.s3),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(message, style: TextStyle(color: scheme.onErrorContainer)),
            if (action != null)
              Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ],
        ),
      ),
    );
  }
}
