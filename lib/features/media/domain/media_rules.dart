class MediaRules {
  static const int maxBytes = 50 * 1024 * 1024;
  static const int resumableThreshold = 6 * 1024 * 1024;
  static const Set<String> imageExtensions = {'jpg','jpeg','png','webp','gif'};
  static const Set<String> videoExtensions = {'mp4','mov','webm','m4v'};
  static const Set<String> audioExtensions = {'mp3','m4a','aac','wav','ogg','opus','flac'};
  static const Set<String> documentExtensions = {'pdf','txt','doc','docx','xls','xlsx','ppt','pptx','csv'};

  static String extension(String name) => name.contains('.') ? name.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : '';
  static String kind(String name) {
    final e = extension(name);
    if (imageExtensions.contains(e)) return 'image';
    if (videoExtensions.contains(e)) return 'video';
    if (audioExtensions.contains(e)) return 'audio';
    if (documentExtensions.contains(e)) return 'document';
    return 'file';
  }
  static String mime(String name) {
    switch (extension(name)) {
      case 'jpg': case 'jpeg': return 'image/jpeg';
      case 'png': return 'image/png';
      case 'webp': return 'image/webp';
      case 'gif': return 'image/gif';
      case 'mp4': case 'm4v': return 'video/mp4';
      case 'mov': return 'video/quicktime';
      case 'webm': return 'video/webm';
      case 'mp3': return 'audio/mpeg';
      case 'm4a': return 'audio/mp4';
      case 'aac': return 'audio/aac';
      case 'wav': return 'audio/wav';
      case 'ogg': case 'opus': return 'audio/ogg';
      case 'flac': return 'audio/flac';
      case 'pdf': return 'application/pdf';
      case 'txt': return 'text/plain';
      case 'doc': return 'application/msword';
      case 'docx': return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls': return 'application/vnd.ms-excel';
      case 'xlsx': return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ppt': return 'application/vnd.ms-powerpoint';
      case 'pptx': return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'csv': return 'text/csv';
      default: return 'application/octet-stream';
    }
  }
  static bool allowed(String name) => kind(name) != 'file';
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
