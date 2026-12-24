import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// 地點列左側的類型色塊；[poiType] 是 `mapGooglePrimaryTypeToPoiType` 的結果。
class PoiTypeBadge extends StatelessWidget {
  const PoiTypeBadge({super.key, required this.poiType});

  final String poiType;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(
      context,
    ).colorScheme.tone(TpTone.forPoiType(poiType));
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Icon(
        switch (poiType) {
          'restaurant' => Icons.restaurant,
          'shopping' => CupertinoIcons.bag_fill,
          'hotel' => CupertinoIcons.bed_double_fill,
          _ => CupertinoIcons.location_solid,
        },
        size: 20,
        color: colors.foreground,
      ),
    );
  }
}
