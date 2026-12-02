import 'dart:convert';

abstract final class ConnectlySecurityRules {
  static const Set<String> messagePrivacyValues = {'anyone','followers','nobody'};
  static const Set<String> reportReasons = {
    'spam','harassment','impersonation','hate','violence','sexual_content',
    'scam','underage_safety','misinformation','copyright','privacy_violation','other',
  };

  /// Never remove a verified factor through the replacement flow unless a
  /// different verified factor will remain available to the account holder.
  static bool canRemoveVerifiedMfaFactor(int verifiedFactorCount) => verifiedFactorCount > 1;

  /// TOTP challenges use exactly six ASCII digits.
  static bool isValidTotpCode(String value) => RegExp(r'^\d{6}$').hasMatch(value.trim());

  /// Supabase currently allows up to ten enrolled factors per user.
  static bool canEnrollAnotherMfaFactor(int enrolledFactorCount) => enrolledFactorCount < 10;

  /// Reads only the session identifier claim for device inventory display.
  /// The JWT is still validated by Supabase; this decoder is not an auth check.
  static String? sessionIdFromJwt(String? token) {
    if (token == null || token.isEmpty) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String,dynamic>;
      final value = payload['session_id']?.toString();
      return value != null && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    }
  }

  static bool isAllowedBackendUrl(String value, {bool allowLoopback = false}) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) return false;
    if (uri.scheme.toLowerCase() == 'https') return true;
    final isLoopback = uri.host.toLowerCase() == 'localhost' ||
        uri.host == '127.0.0.1' || uri.host == '::1';
    return allowLoopback && uri.scheme.toLowerCase() == 'http' && isLoopback;
  }
}
