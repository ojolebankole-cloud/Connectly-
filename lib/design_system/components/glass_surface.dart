import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../tokens/app_tokens.dart';

class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin, this.radius = AppTokens.radius24, this.blur = AppTokens.blurStandard, this.opacity, this.border, this.enabled = true, this.onTap, this.semanticLabel});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final double blur;
  final double? opacity;
  final Color? border;
  final bool enabled;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final bool light = Theme.of(context).brightness == Brightness.light;
    final ConnectlyThemeColors? extra = Theme.of(context).extension<ConnectlyThemeColors>();
    final Color base = Theme.of(context).colorScheme.surface;
    final double alpha = opacity ?? (light ? .78 : .72);
    final Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: enabled ? blur : 0, sigmaY: enabled ? blur : 0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: base.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border ?? (extra?.border ?? Theme.of(context).dividerColor).withValues(alpha: .72)),
            boxShadow: light ? <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: .035), blurRadius: 22, offset: const Offset(0, 8))] : const <BoxShadow>[],
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: onTap == null ? Semantics(label: semanticLabel, child: content) : Semantics(label: semanticLabel, button: true, child: Material(color: Colors.transparent, child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(radius), child: content))),
    );
  }
}
