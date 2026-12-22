import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class TpLargeContentViewer extends StatefulWidget {
  const TpLargeContentViewer({
    super.key,
    required this.label,
    required this.child,
    this.icon,
    this.labelFontSize,
    this.onActivate,
  });

  final String label;
  final IconData? icon;

  final double? labelFontSize;

  final VoidCallback? onActivate;

  final Widget child;

  @override
  State<TpLargeContentViewer> createState() => _TpLargeContentViewerState();
}

class _TpLargeContentViewerState extends State<TpLargeContentViewer> {
  final _portal = OverlayPortalController();

  void _hide() {
    if (_portal.isShowing) _portal.hide();
  }

  void _end(LongPressEndDetails details) {
    _hide();
    final size = context.size;
    if (size != null && (Offset.zero & size).contains(details.localPosition)) {
      widget.onActivate?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final capped = TpCappedLabel.isCapped(
      context,
      widget.labelFontSize ?? Theme.of(context).textTheme.labelLarge!.fontSize!,
    );
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) =>
          _LargeContent(label: widget.label, icon: widget.icon),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onLongPressStart: capped ? (_) => _portal.show() : null,
        onLongPressEnd: capped ? _end : null,
        onLongPressCancel: capped ? _hide : null,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TpCappedLabel.scaler(context)),
          child: widget.child,
        ),
      ),
    );
  }
}

class _LargeContent extends StatelessWidget {
  const _LargeContent({required this.label, required this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Center(
        child: ExcludeSemantics(
          child: Container(
            key: const ValueKey('large-content-viewer'),
            width: 180,
            padding: const EdgeInsets.all(TpSpacing.s5),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(TpRadius.lg),
              boxShadow: [
                BoxShadow(
                  blurRadius: 24,
                  color: colors.shadow.withValues(alpha: 0.26),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon case final icon?) ...[
                  Icon(icon, size: 64, color: colors.primary),
                  const SizedBox(height: TpSpacing.s2),
                ],
                MediaQuery.withNoTextScaling(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 34, color: colors.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
