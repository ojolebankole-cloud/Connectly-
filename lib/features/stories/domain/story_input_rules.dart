class StoryInputRules {
  StoryInputRules._();
  static const int maximumMediaBytes = 50 * 1024 * 1024;
  static const int maximumCaptionLength = 500;
  static const Set<String> imageExtensions = <String>{'jpg', 'jpeg', 'png', 'webp', 'gif'};
  static const Set<String> videoExtensions = <String>{'mp4', 'mov', 'webm'};

  static String? validateMedia({required String extension, required int size, required bool isVideo}) {
    final String ext = extension.toLowerCase().replaceFirst('.', '');
    if (size <= 0) return 'Choose a media file that is not empty.';
    if (size > maximumMediaBytes) return 'Stories must be 50 MB or smaller.';
    if (isVideo && !videoExtensions.contains(ext)) return 'Choose an MP4, MOV or WebM video.';
    if (!isVideo && !imageExtensions.contains(ext)) return 'Choose a JPG, PNG, WebP or GIF photo.';
    return null;
  }

  static String? validateCaption(String caption) => caption.trim().length > maximumCaptionLength
      ? 'Story captions can contain up to $maximumCaptionLength characters.' : null;
}
