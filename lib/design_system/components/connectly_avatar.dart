import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

class ConnectlyAvatar extends StatelessWidget {
  const ConnectlyAvatar({super.key, this.image, this.initials = '?', this.size = 44, this.isOnline = false, this.semanticLabel});
  final ImageProvider<Object>? image;
  final String initials;
  final double size;
  final bool isOnline;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      image: true,
      label: semanticLabel ?? 'Avatar $initials${isOnline ? ', online' : ''}',
      child: ExcludeSemantics(
        child: SizedBox(width: size, height: size, child: Stack(clipBehavior: Clip.none, children: <Widget>[
        CircleAvatar(radius: size / 2, backgroundColor: scheme.primaryContainer, foregroundImage: image, child: image == null ? Text(initials.isEmpty ? '?' : initials.substring(0, 1).toUpperCase(), style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * .34, color: scheme.onPrimaryContainer)) : null),
        if (isOnline) Positioned(right: 0, bottom: 0, child: Container(width: size * .25, height: size * .25, decoration: BoxDecoration(color: AppTokens.success, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2)))),
      ])),
      ),
    );
  }
}
