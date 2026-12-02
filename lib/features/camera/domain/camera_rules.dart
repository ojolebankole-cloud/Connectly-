class CameraRules {
  static const int maxVideoSeconds = 120;
  static const int captureCountdownSeconds = 10;
  static const List<String> filters = <String>[
    'Original', 'Warm', 'Cool', 'Mono', 'Vintage', 'Dream', 'Vivid', 'Fade',
  ];
  static const List<String> stickers = <String>[
    '✨', '❤️', '🔥', '🌸', '😎', '🥳', '🌈', '⭐', '🦋', '☀️', '💫', '🎉',
  ];

  static bool isSupportedMedia(String path) {
    final extension = path.split('.').last.toLowerCase();
    return const <String>{'jpg', 'jpeg', 'png', 'webp', 'mp4', 'mov', 'm4v'}
        .contains(extension);
  }

  static String safeFileExtension(String path, {required bool video}) {
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
    if (video && const <String>{'mp4', 'mov', 'm4v'}.contains(ext)) return ext;
    if (!video && const <String>{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) return ext;
    return video ? 'mp4' : 'jpg';
  }
}
