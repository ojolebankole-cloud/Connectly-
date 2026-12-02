import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

enum ConnectlyBadgeTone { brand, neutral, success, warning, error }

class ConnectlyBadge extends StatelessWidget {
  const ConnectlyBadge({super.key, required this.label, this.tone = ConnectlyBadgeTone.brand, this.icon});
  final String label;
  final ConnectlyBadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (tone) { ConnectlyBadgeTone.brand => Theme.of(context).colorScheme.primary, ConnectlyBadgeTone.neutral => Theme.of(context).colorScheme.onSurfaceVariant, ConnectlyBadgeTone.success => AppTokens.success, ConnectlyBadgeTone.warning => AppTokens.warning, ConnectlyBadgeTone.error => AppTokens.error };
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(AppTokens.radiusPill)), child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[if (icon != null) ...<Widget>[Icon(icon, size: 13, color: color), const SizedBox(width: 5)], Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700))]));
  }
}
