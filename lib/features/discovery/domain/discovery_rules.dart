class DiscoveryRules {
  const DiscoveryRules._();

  static const List<String> categories = <String>[
    'all', 'users', 'posts', 'moments', 'hashtags', 'communities',
  ];

  static String normalizeQuery(String value) {
    return value.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String? validateQuery(String value) {
    final String query = normalizeQuery(value);
    if (query.length < 2) return 'Enter at least 2 characters to search.';
    if (query.length > 100) return 'Search terms must be 100 characters or fewer.';
    if (query.replaceAll(RegExp(r'[#@_\s]'), '').isEmpty) {
      return 'Enter a name, word or hashtag to search.';
    }
    return null;
  }
}
