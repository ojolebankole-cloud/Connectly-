abstract final class FeedInputRules {
  static const int maximumPostCharacters = 5000;
  static const int maximumCommentCharacters = 2000;
  static const int maximumMediaFiles = 10;
  static const int maximumMediaBytes = 50 * 1024 * 1024;
  static const Set<String> imageExtensions = <String>{'jpg', 'jpeg', 'png', 'webp', 'gif'};
  static const Set<String> videoExtensions = <String>{'mp4', 'mov', 'webm'};

  static String? validatePost({required String body, required List<String> extensions, String? sharedPostId}) {
    if (body.trim().length > maximumPostCharacters) return 'Posts can contain up to 5,000 characters.';
    if (body.trim().isEmpty && extensions.isEmpty && sharedPostId == null) return 'Write something or attach media before publishing.';
    if (extensions.length > maximumMediaFiles) return 'A post can contain up to 10 media files.';
    final List<String> normalized = extensions.map((String value) => value.toLowerCase().replaceFirst('.', '')).toList();
    if (normalized.any((String value) => !imageExtensions.contains(value) && !videoExtensions.contains(value))) return 'One or more media formats are not supported.';
    final bool hasVideo = normalized.any(videoExtensions.contains);
    if (hasVideo && normalized.length > 1) return 'Video posts currently support one video per post and cannot mix video with images.';
    return null;
  }

  static String? validateComment(String body) {
    final String value = body.trim();
    if (value.isEmpty) return 'Comments cannot be empty.';
    if (value.length > maximumCommentCharacters) return 'Comments can contain up to 2,000 characters.';
    return null;
  }
}
