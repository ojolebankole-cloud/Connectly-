class MomentRules {
  MomentRules._();
  static const int maxBytes = 100 * 1024 * 1024;
  static const Set<String> photoTypes = {'jpg','jpeg','png','webp'};
  static const Set<String> videoTypes = {'mp4','mov','webm'};
  static String? validate({required String extension, required int size}) {
    final ext = extension.toLowerCase().replaceFirst('.', '');
    if (size <= 0) return 'Choose a media file that is not empty.';
    if (size > maxBytes) return 'Moments must be 100 MB or smaller.';
    if (!photoTypes.contains(ext) && !videoTypes.contains(ext)) return 'Choose JPG, PNG, WebP, MP4, MOV or WebM.';
    return null;
  }
  static List<String> hashtags(String text) => RegExp(r'(?<![A-Za-z0-9_])#([A-Za-z0-9_]{1,40})').allMatches(text).map((m) => m.group(1)!.toLowerCase()).toSet().toList();
  static List<String> mentions(String text) => RegExp(r'(?<![A-Za-z0-9_])@([A-Za-z0-9_]{2,30})').allMatches(text).map((m) => m.group(1)!.toLowerCase()).toSet().toList();
}
