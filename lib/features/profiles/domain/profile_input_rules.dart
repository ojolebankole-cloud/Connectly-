abstract final class ProfileInputRules {
  static String? validateUsername(String? value) {
    final String username = (value ?? '').trim().replaceFirst('@', '');
    return RegExp(r'^[a-zA-Z0-9_]{3,20}$').hasMatch(username)
        ? null
        : 'Use 3–20 letters, numbers or underscores.';
  }

  static String? validateDisplayName(String? value) {
    final int length = (value ?? '').trim().length;
    return length >= 2 && length <= 40 ? null : 'Display name must be 2–40 characters.';
  }

  static String? validateBiography(String? value) =>
      (value ?? '').length <= 160 ? null : 'Biography must be 160 characters or fewer.';
}
