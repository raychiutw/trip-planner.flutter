import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;

import '../../models/display_format.dart';
import '../../models/trip.dart';
import '../../models/trip_countries.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_content_surface.dart';

/// TripSummary 顯示名稱：title 優先（人類可讀），空值退回 name。
extension TripSummaryDisplay on TripSummary {
  String get displayTitle {
    final trimmedTitle = title?.trim();
    if (trimmedTitle == null || trimmedTitle.isEmpty) return name;
    return trimmedTitle;
  }
}

/// 行程清單卡片：緊湊的目的地圖示 + eyebrow（{countries} · N 天）+ 標題
/// + 建立者列 + 日期範圍 + chevron。內容層使用實色 surface，不使用玻璃材質。
class TripCard extends StatelessWidget {
  const TripCard({
    super.key,
    required this.trip,
    this.currentUserId,
    this.ended = false,
    this.onTap,
    this.onLongPress,
    this.moreMenu,
  });

  final TripSummary trip;

  /// 當前登入使用者 id；用於判斷是否「由你建立」。null 時一律當作他人行程。
  final String? currentUserId;
  final bool ended;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 卡片尾端的「⋯」選單入口；省略時改顯示 chevron。
  final Widget? moreMenu;

  /// eyebrow 文字：「{countries} · {N} 天」，任一缺漏只顯示有值的部分；皆缺則 null。
  String? get _eyebrowText {
    final parts = <String>[
      ...parseTripCountries(trip.countries).map(countryName),
      if (trip.totalDays != null) '${trip.totalDays} 天',
    ];
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dateRangeText = formatTripDateRange(trip.startDate, trip.endDate);

    return TpContentSurface(
      semanticLabel: trip.displayTitle,
      onTap: onTap,
      onLongPress: onLongPress,
      padding: EdgeInsets.zero,
      radius: TpRadius.grouped,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildBand(theme),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              TpSpacing.s3,
              TpSpacing.s2,
              14,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.displayTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (dateRangeText != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          dateRangeText,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      _buildOwnerRow(
                        theme,
                        scheme.surfaceContainerHigh,
                        scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TpSpacing.s2),
                if (moreMenu != null)
                  moreMenu!
                else
                  Padding(
                    padding: const EdgeInsets.only(right: TpSpacing.s2),
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBand(ThemeData theme) {
    final scheme = theme.colorScheme;
    final eyebrowText = _eyebrowText;
    final foreground = ended
        ? scheme.onSurfaceVariant
        : scheme.onPrimaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surface),
      child: DecoratedBox(
        key: ValueKey('trip-card-band-${trip.tripId}'),
        decoration: ended
            ? BoxDecoration(color: scheme.surfaceContainerHigh)
            : BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [scheme.primaryContainer, scheme.tintSubtle],
                ),
              ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            if (!ended)
              const Positioned(
                right: -16,
                top: -40,
                child: ExcludeSemantics(
                  child: TpBrandRings(size: 110, opacity: 0.9),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s4,
                  vertical: TpSpacing.s3,
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        CupertinoIcons.location_solid,
                        size: 16,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: eyebrowText == null
                          ? const SizedBox.shrink()
                          : Text(
                              eyebrowText,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: foreground,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                    ),
                    if (ended)
                      DecoratedBox(
                        key: ValueKey('trip-card-status-${trip.tripId}'),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(TpRadius.pill),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TpSpacing.s2,
                            vertical: 2,
                          ),
                          child: Text(
                            '已結束',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 建立者列：自己建立 → 「由你建立」；他人 → 首字 avatar + ownerDisplayName。
  /// ownerUserId / ownerDisplayName 皆缺時不顯示（回傳零高度）。
  Widget _buildOwnerRow(
    ThemeData theme,
    Color avatarBackground,
    Color avatarForeground,
  ) {
    final isMine = currentUserId != null && trip.ownerUserId == currentUserId;
    if (isMine) {
      return Padding(
        padding: const EdgeInsets.only(top: TpSpacing.s2),
        child: Text(
          '由你建立',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    final displayName = trip.ownerDisplayName?.trim();
    if (displayName == null || displayName.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: TpSpacing.s2),
      child: Row(
        children: [
          CircleAvatar(
            radius: 9,
            backgroundColor: avatarBackground,
            child: Text(
              displayName.characters.first.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: avatarForeground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: TpSpacing.s2),
          Flexible(
            child: Text(
              displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
