import 'package:flutter/material.dart';

class TpActivityIndicator extends StatelessWidget {
  const TpActivityIndicator({
    super.key,
    required this.color,
    this.dimension = 20,
  });

  final Color color;
  final double dimension;

  @override
  Widget build(BuildContext context) {
    final cupertino = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    return SizedBox.square(
      dimension: dimension,
      child: CircularProgressIndicator.adaptive(
        strokeWidth: 2,
        backgroundColor: cupertino ? color : null,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}
