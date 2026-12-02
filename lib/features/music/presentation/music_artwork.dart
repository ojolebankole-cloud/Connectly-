import 'dart:io';

import 'package:flutter/material.dart';

/// Resolves both catalogue/network covers and locally extracted embedded art.
Widget musicArtwork(
  BuildContext context,
  String? source, {
  required double size,
  double iconSize = 24,
}) {
  final fallback = Container(
    width: size,
    height: size,
    color: Theme.of(context).colorScheme.primaryContainer,
    alignment: Alignment.center,
    child: Icon(Icons.music_note_rounded, size: iconSize),
  );
  if (source == null || source.trim().isEmpty) return fallback;

  final uri = Uri.tryParse(source);
  if (uri == null) return fallback;
  final Widget image;
  if (uri.scheme == 'file') {
    image = Image.file(
      File.fromUri(uri),
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  } else if (uri.scheme == 'https' || uri.scheme == 'http') {
    image = Image.network(
      source,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  } else {
    return fallback;
  }
  return SizedBox(width: size, height: size, child: image);
}
