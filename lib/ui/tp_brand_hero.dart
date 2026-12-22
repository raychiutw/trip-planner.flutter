import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'dynamic_type.dart';
import 'tp_amount_text.dart';

LinearGradient tpBrandGradient(
  ColorScheme scheme, {
  Alignment begin = const Alignment(-0.34, -0.94),
  Alignment end = const Alignment(0.34, 0.94),
}) => LinearGradient(
  begin: begin,
  end: end,
  colors: [scheme.primaryContainer, scheme.tintSubtle],
);

class TpBrandHeroStat {
  const TpBrandHeroStat({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;
}

class TpBrandHero extends StatelessWidget {
  const TpBrandHero({
    super.key,
    required this.title,
    this.eyebrow,
    this.eyebrowIcon,
    this.subtitle,
    this.stats = const [],
    this.stackStatsAtLargeText = false,
    this.action,
    this.titleTrailing,
  });

  final String title;
  final String? eyebrow;
  final IconData? eyebrowIcon;
  final String? subtitle;
  final List<TpBrandHeroStat> stats;
  final bool stackStatsAtLargeText;
  final Widget? action;
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    assert(stats.where((s) => s.emphasized).length <= 1, '統計格最多一格實心');
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final eyebrow = this.eyebrow;
    final subtitle = this.subtitle;
    final action = this.action;
    final titleTrailing = this.titleTrailing;
    final titleText = Semantics(
      header: true,
      child: TpAmountText(
        title,
        style: text.displaySmall?.copyWith(color: scheme.onSurface),
      ),
    );
    return TpBrandHeroSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (eyebrow != null)
            Row(
              children: [
                if (eyebrowIcon != null) ...[
                  ExcludeSemantics(
                    child: Icon(
                      eyebrowIcon,
                      size: 16,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    eyebrow,
                    style: text.titleSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          Padding(
            padding: EdgeInsets.only(top: eyebrow == null ? 0 : 6, bottom: 2),
            child: titleTrailing == null
                ? titleText
                : Row(
                    children: [
                      Flexible(child: titleText),
                      titleTrailing,
                    ],
                  ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          if (stats.isNotEmpty)
            TpBrandHeroStats(
              stats: stats,
              stackAtLargeText: stackStatsAtLargeText,
            ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: TpSpacing.s4),
              child: action,
            ),
        ],
      ),
    );
  }
}

class TpBrandHeroStats extends StatelessWidget {
  const TpBrandHeroStats({
    super.key,
    required this.stats,
    this.stackAtLargeText = false,
  });

  final List<TpBrandHeroStat> stats;
  final bool stackAtLargeText;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('tp-brand-hero-stats'),
    padding: const EdgeInsets.only(top: TpSpacing.s4),
    child: stackAtLargeText && isLargeTextScale(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TpSpacing.s2,
            children: [
              for (final stat in stats) _StatCell(stat: stat, stacked: true),
            ],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, stat) in stats.indexed) ...[
                  if (i > 0) const SizedBox(width: TpSpacing.s2),
                  Expanded(child: _StatCell(stat: stat)),
                ],
              ],
            ),
          ),
  );
}

class TpBrandHeroSurface extends StatelessWidget {
  const TpBrandHeroSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(TpRadius.hero),
      child: DecoratedBox(
        decoration: BoxDecoration(color: scheme.surface),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: tpBrandGradient(scheme)),
          child: Stack(
            children: [
              Positioned(
                right: -30,
                top: -30,
                child: const ExcludeSemantics(
                  child: TpBrandRings(
                    key: ValueKey('tp-brand-hero-decoration'),
                    size: 160,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(TpSpacing.s5),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.stat, this.stacked = false});

  final TpBrandHeroStat stat;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final solid = stat.emphasized;
    final background = solid
        ? scheme.tintFill
        : scheme.brightness == Brightness.light
        ? scheme.surface
        : scheme.surfaceContainerHigh;
    final labelColor = solid ? scheme.onPrimary : scheme.onSurfaceVariant;
    final valueColor = solid ? scheme.onPrimary : scheme.onSurface;
    final label = Text(
      stat.label,
      style: theme.textTheme.labelSmall?.copyWith(
        color: labelColor,
        fontWeight: FontWeight.w400,
      ),
    );
    final valueStyle = theme.textTheme.headlineSmall?.copyWith(
      color: valueColor,
    );
    return Semantics(
      label: '${stat.label} ${stat.value}',
      excludeSemantics: true,
      child: DecoratedBox(
        key: ValueKey('tp-brand-hero-stat-${stat.label}'),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(TpRadius.cell),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s3,
            vertical: 10,
          ),
          child: stacked
              ? Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: TpSpacing.s3,
                  children: [
                    label,
                    TpAmountText(stat.value, style: valueStyle),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    label,
                    Text(stat.value, style: valueStyle),
                  ],
                ),
        ),
      ),
    );
  }
}

class TpBrandRings extends StatelessWidget {
  const TpBrandRings({super.key, required this.size, this.opacity = 1});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _RingsPainter(
      Theme.of(context).colorScheme.tintFill,
      opacity: opacity,
    ),
  );
}

class _RingsPainter extends CustomPainter {
  const _RingsPainter(this.color, {this.opacity = 1});

  final Color color;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final scale = size.width / 160;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: 0.5 * opacity);
    canvas
      ..drawCircle(center, 70 * scale, stroke)
      ..drawCircle(center, 46 * scale, stroke)
      ..drawCircle(
        center,
        22 * scale,
        Paint()..color = color.withValues(alpha: 0.125 * opacity),
      );
  }

  @override
  bool shouldRepaint(_RingsPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.opacity != opacity;
}
