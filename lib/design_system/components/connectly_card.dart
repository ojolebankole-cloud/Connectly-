import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

class ConnectlyCard extends StatelessWidget {
  const ConnectlyCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.variant = ConnectlyCardVariant.standard});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final ConnectlyCardVariant variant;

  @override
  Widget build(BuildContext context) {
    final Color surface = variant == ConnectlyCardVariant.subtle ? Theme.of(context).colorScheme.surfaceContainerLow : Theme.of(context).colorScheme.surface;
    final Widget card = Container(padding: padding, decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(AppTokens.radius24), border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: .75)), boxShadow: variant == ConnectlyCardVariant.elevated ? <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 24, offset: const Offset(0, 8))] : null), child: child);
    if (onTap == null) return card;
    return Material(color: Colors.transparent, child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(AppTokens.radius24), child: card));
  }
}

enum ConnectlyCardVariant { standard, subtle, elevated }
