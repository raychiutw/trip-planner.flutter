import 'package:flutter/material.dart';

import '../../models/poi_favorite.dart';
import '../../models/poi_type.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_selection_circle.dart';
import '../../ui/tp_tag.dart';
import 'poi_rating_label.dart';
import 'poi_type_badge.dart';

/// 收藏清單的一列：類型色塊、名稱、地址、分類與評分、備註，右側是「⋯」。
/// 多選時換成圓形勾選，整列都能點。
class PoiFavoriteCard extends StatelessWidget {
  const PoiFavoriteCard({
    super.key,
    required this.favorite,
    this.onLongPress,
    this.moreMenu,
    this.selected = false,
    this.selectionMode = false,
    this.onSelectedChanged,
    this.matchQuery = '',
  });

  final PoiFavorite favorite;

  /// 長按卡片的入口；畫面接的是 [moreMenu] 那顆選單的 controller。
  final VoidCallback? onLongPress;

  final Widget? moreMenu;
  final bool selected;
  final bool selectionMode;
  final ValueChanged<bool>? onSelectedChanged;
  final String matchQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    final poiType = mapGooglePrimaryTypeToPoiType(favorite.poiType ?? 'other');
    final toggle = onSelectedChanged == null
        ? null
        : () => onSelectedChanged!(!selected);
    final leading = selectionMode
        ? TpSelectionCircle(
            key: ValueKey('favorite-select-${favorite.id}'),
            selected: selected,
            semanticLabel: '選取 ${favorite.displayName}',
            onChanged: onSelectedChanged,
          )
        : PoiTypeBadge(
            key: ValueKey('favorite-leading-${favorite.id}'),
            poiType: poiType,
          );
    // 不再用 MergeSemantics 另立一個節點：外層 SwipeToDelete 的「移除」自訂動作與
    // 長按會合併成「列」節點，文字若在另一個節點，列節點就沒有名稱，VoiceOver 會停在
    // 一個讀不出內容的元素上（#544 A11）。讓文字併入列節點，更多選單仍是獨立按鈕。
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: TpSpacing.s1,
      children: [
        _FavoriteHighlightedText(
          textKey: ValueKey('favorite-title-${favorite.id}'),
          text: favorite.displayName,
          matchQuery: matchQuery,
          primary: true,
          maxLines: large ? null : 1,
        ),
        if (favorite.poiAddress case final address? when address.isNotEmpty)
          _FavoriteHighlightedText(
            textKey: ValueKey('favorite-address-${favorite.id}'),
            text: address,
            matchQuery: matchQuery,
            maxLines: large ? null : 1,
          ),
        Wrap(
          spacing: TpSpacing.s2,
          runSpacing: TpSpacing.s1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TpTag(
              label: kPoiTypeLabels[poiType] ?? '其他',
              tone: TpTone.forPoiType(poiType),
            ),
            if (favorite.poiRating case final rating?)
              PoiRatingLabel(rating: rating),
            if (favorite.usages.isNotEmpty)
              Text(
                '用於 ${favorite.usages.length} 個行程',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        if (favorite.note case final note? when note.isNotEmpty)
          _FavoriteHighlightedText(
            textKey: ValueKey('favorite-note-${favorite.id}'),
            text: note,
            matchQuery: matchQuery,
            maxLines: 2,
          ),
      ],
    );
    return GestureDetector(
      key: ValueKey('favorite-card-${favorite.id}'),
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: selectionMode,
      onTap: selectionMode ? toggle : null,
      onLongPress: selectionMode ? null : onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s3,
          TpSpacing.s3,
          TpSpacing.s1,
          TpSpacing.s3,
        ),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: TpSpacing.s1,
                children: [
                  Row(children: [leading, const Spacer(), ?moreMenu]),
                  details,
                ],
              )
            : Row(
                children: [
                  leading,
                  const SizedBox(width: TpSpacing.s3),
                  Expanded(child: details),
                  ?moreMenu,
                ],
              ),
      ),
    );
  }
}

class _FavoriteHighlightedText extends StatelessWidget {
  const _FavoriteHighlightedText({
    required this.textKey,
    required this.text,
    required this.matchQuery,
    required this.maxLines,
    this.primary = false,
  });

  final Key textKey;
  final String text;
  final String matchQuery;
  final int? maxLines;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = primary
        ? theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.4,
          )
        : theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    final query = matchQuery.trim();
    final matchIndex = query.isEmpty
        ? -1
        : text.toLowerCase().indexOf(query.toLowerCase());
    if (matchIndex < 0) {
      return Text(
        text,
        key: textKey,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final matchEnd = matchIndex + query.length;
    return Text.rich(
      TextSpan(
        style: primary
            ? baseStyle?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              )
            : baseStyle,
        children: [
          if (matchIndex > 0) TextSpan(text: text.substring(0, matchIndex)),
          TextSpan(
            text: text.substring(matchIndex, matchEnd),
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (matchEnd < text.length) TextSpan(text: text.substring(matchEnd)),
        ],
      ),
      key: textKey,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
