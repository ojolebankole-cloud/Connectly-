import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

/// Layered gradient background for feature headers and immersive surfaces.
/// Keep content on an opaque or sufficiently tinted foreground surface.
class ConnectlyGradientBackdrop extends StatelessWidget {
  const ConnectlyGradientBackdrop({super.key, required this.child, this.colors = const <Color>[AppTokens.brand, AppTokens.brandDeep], this.overlayColor, this.padding = const EdgeInsets.all(24), this.borderRadius = AppTokens.radius24, this.begin = Alignment.topLeft, this.end = Alignment.bottomRight});
  final Widget child;
  final List<Color> colors;
  final Color? overlayColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final AlignmentGeometry begin;
  final AlignmentGeometry end;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(borderRadius),
    child: DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: colors, begin: begin, end: end)),
      child: Stack(children: <Widget>[
        if (overlayColor != null) Positioned.fill(child: ColoredBox(color: overlayColor!)),
        Padding(padding: padding, child: child),
      ]),
    ),
  );
}
