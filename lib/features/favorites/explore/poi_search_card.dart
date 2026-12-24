import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;

import '../../../models/poi_search_result.dart';
import '../../../models/poi_type.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_tag.dart';
import '../poi_rating_label.dart';

/// 探索結果的一列：類型色塊＋名稱、分類、評分、地址，右側是加入行程與收藏。
/// 外層由 `TpFormSection` 給共用的圓角卡片。
class PoiSearchCard extends StatelessWidget {
  const PoiSearchCard({
    super.key,
    required this.poi,
    required this.isSaved,
    required this.isSaving,
    required this.onToggleFavorite,
    this.onAddToTrip,
  });

  final PoiSearchResult poi;
  final bool isSaved;
  final bool isSaving;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onAddToTrip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    final poiType = mapGooglePrimaryTypeToPoiType(poi.category);
    final categoryLabel =
        poiCategoryLabel(poi.category) ?? kPoiTypeLabels[poiType] ?? 'POI';
    final tone = TpTone.forPoiType(poiType);
    final colors = theme.colorScheme.tone(tone);
    final leading = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Icon(
        CupertinoIcons.location_solid,
        size: 20,
        color: colors.foreground,
      ),
    );
    final details = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TpSpacing.s1,
        children: [
          Text(
            poi.name,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Wrap(
            spacing: TpSpacing.s2,
            runSpacing: TpSpacing.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TpTag(label: categoryLabel, tone: tone),
              if (poi.rating case final rating?) PoiRatingLabel(rating: rating),
            ],
          ),
          if (poi.address case final address? when address.isNotEmpty)
            Text(
              address,
              maxLines: large ? null : 2,
              overflow: large ? null : TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    final actions = [
      if (onAddToTrip != null)
        IconButton(
          key: ValueKey('poi-add-to-trip-${poi.placeId}'),
          tooltip: '加入行程',
          icon: const Icon(CupertinoIcons.add),
          onPressed: onAddToTrip,
        ),
      MergeSemantics(
        child: Semantics(
          toggled: isSaved,
          child: IconButton(
            key: ValueKey('poi-heart-${poi.placeId}'),
            tooltip: isSaved ? '已收藏 · 點擊取消' : '加入收藏',
            onPressed: isSaving ? null : onToggleFavorite,
            icon: Icon(
              isSaved ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    ];

    return Padding(
      key: ValueKey('poi-card-${poi.placeId}'),
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s3,
        TpSpacing.s1,
        TpSpacing.s3,
      ),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [leading, const Spacer(), ...actions]),
                const SizedBox(height: TpSpacing.s1),
                details,
              ],
            )
          : Row(
              children: [
                leading,
                const SizedBox(width: TpSpacing.s3),
                Expanded(child: details),
                ...actions,
              ],
            ),
    );
  }
}
