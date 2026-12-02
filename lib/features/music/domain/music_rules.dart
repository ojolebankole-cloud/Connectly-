class MusicRules {
  MusicRules._();
  static const Set<String> audioExtensions = <String>{'mp3','m4a','aac','wav','ogg','opus','flac','aiff','aif','alac'};
  static bool supportedFile(String name) => audioExtensions.contains(name.split('.').last.toLowerCase());
  static bool validStreamUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
      (uri.path.toLowerCase().endsWith('.mp3') || uri.path.toLowerCase().endsWith('.m4a') ||
       uri.path.toLowerCase().endsWith('.aac') || uri.path.toLowerCase().endsWith('.ogg') ||
       uri.path.toLowerCase().endsWith('.wav') || uri.path.toLowerCase().endsWith('.flac') ||
       uri.path.toLowerCase().endsWith('.opus'));
  }
  static String cleanTitle(String fileName) => fileName.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll(RegExp(r'[_-]+'), ' ').trim();
}
