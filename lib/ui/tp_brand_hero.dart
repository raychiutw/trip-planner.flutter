import 'package:flutter/material.dart';

import '../theme/tokens.dart';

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
    this.action,
  });

  final String title;
  final String? eyebrow;
  final IconData? eyebrowIcon;
  final String? subtitle;
  final List<TpBrandHeroStat> stats;
  final Widget? action;

  static const radius = 28.0;

  @override
  Widget build(BuildContext context) {
    assert(stats.where((s) => s.emphasized).length <= 1, '統計格最多一格實心');
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final eyebrow = this.eyebrow;
    final subtitle = this.subtitle;
    final action = this.action;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(color: scheme.surface),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: const Alignment(-0.34, -0.94),
              end: const Alignment(0.34, 0.94),
              colors: [scheme.primaryContainer, scheme.tintSubtle],
            ),
          ),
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
                      padding: EdgeInsets.only(
                        top: eyebrow == null ? 0 : 6,
                        bottom: 2,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: text.displaySmall?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (stats.isNotEmpty)
                      Padding(
                        key: const ValueKey('tp-brand-hero-stats'),
                        padding: const EdgeInsets.only(top: TpSpacing.s4),
                        child: IntrinsicHeight(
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
                      ),
                    if (action != null)
                      Padding(
                        padding: const EdgeInsets.only(top: TpSpacing.s4),
                        child: action,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.stat});

  final TpBrandHeroStat stat;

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
    return Semantics(
      label: '${stat.label} ${stat.value}',
      excludeSemantics: true,
      child: DecoratedBox(
        key: ValueKey('tp-brand-hero-stat-${stat.label}'),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s3,
            vertical: 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                stat.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: labelColor,
                  fontWeight: FontWeight.w400,
                ),
              ),
              Text(
                stat.value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: valueColor,
                ),
              ),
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
