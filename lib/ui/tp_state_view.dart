import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/tokens.dart';
import 'tp_button.dart';

enum TpStateKind { loading, empty, noResults, offline, permission, error }

class TpStateView extends StatelessWidget {
  const TpStateView({
    super.key,
    required this.kind,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'actionLabel and onAction must be provided together.',
       );

  final TpStateKind kind;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  IconData get _icon => switch (kind) {
    TpStateKind.loading => CupertinoIcons.clock,
    TpStateKind.empty => CupertinoIcons.tray,
    TpStateKind.noResults => CupertinoIcons.search,
    TpStateKind.offline => CupertinoIcons.wifi_slash,
    TpStateKind.permission => CupertinoIcons.lock_shield,
    TpStateKind.error => CupertinoIcons.exclamationmark_triangle,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Center(
      child: _MaxWidth(
        360,
        child: Padding(
          padding: const EdgeInsets.all(TpSpacing.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (kind == TpStateKind.loading)
                const CircularProgressIndicator.adaptive()
              else
                Icon(
                  _icon,
                  size: 32,
                  color: kind == TpStateKind.error
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              const SizedBox(height: TpSpacing.s4),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (message != null) ...[
                const SizedBox(height: TpSpacing.s2),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (onAction != null) ...[
                const SizedBox(height: TpSpacing.s5),
                TpButton(label: actionLabel!, onPressed: onAction),
              ],
            ],
          ),
        ),
      ),
    );
    // 只有 loading 自帶 liveRegion；error／offline 等多由呼叫端包 liveRegion，
    // 這裡再包會重複朗讀。
    if (kind != TpStateKind.loading) return content;
    return Semantics(container: true, liveRegion: true, child: content);
  }
}

class _MaxWidth extends SingleChildRenderObjectWidget {
  const _MaxWidth(this.maxWidth, {required super.child});

  final double maxWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMaxWidth(BoxConstraints(maxWidth: maxWidth));
}

class _RenderMaxWidth extends RenderConstrainedBox {
  _RenderMaxWidth(BoxConstraints constraints)
    : super(additionalConstraints: constraints);

  double _clamp(double width) =>
      math.min(width, additionalConstraints.maxWidth);

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(_clamp(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(_clamp(width));
}

/// 滿版載入圈：帶名稱的 liveRegion，讓 VoiceOver 唸出載入中。
class TpLoadingIndicator extends StatelessWidget {
  const TpLoadingIndicator({super.key, this.label = '載入中'});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: label,
    child: const ExcludeSemantics(
      child: Center(child: CircularProgressIndicator.adaptive()),
    ),
  );
}
