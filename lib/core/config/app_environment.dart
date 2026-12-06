import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../security/security_rules.dart';

abstract final class AppEnvironment {
  static bool _loaded = false;
  static bool _dotenvInitialized = false;

  // Connectly's Supabase publishable key is designed for use in client apps.
  // RLS is the security boundary; never replace this with a secret/service key.
  static const String _defaultSupabaseUrl = 'https://bgribwhwsdpidawbevcg.supabase.co';
  static const String _defaultSupabasePublishableKey = 'sb_publishable_wigiz8el262e0GeVQCtuDQ_yyS5kSLf';

  static Future<void> load() async {
    if (_loaded) return;
    try {
      await dotenv.load(fileName: '.env');
      _dotenvInitialized = true;
      _loaded = true;
    } catch (_) {
      // .env is optional in production builds. Do not access dotenv.env after a
      // failed load: flutter_dotenv throws NotInitializedError in that state.
      // Public compile-time values and safe defaults remain available instead.
      _dotenvInitialized = false;
      // Leave _loaded false so a deliberate startup retry can attempt loading
      // again if the asset/configuration becomes available. Safe defaults are
      // still used for this startup attempt.
      _loaded = false;
    }
  }

  static String get appName => _read('APP_NAME', 'Connectly');
  static String get environment => _read('APP_ENV', 'development');
  static String get apiBaseUrl {
    final value = _read('API_BASE_URL', 'http://localhost:8080');
    if (!ConnectlySecurityRules.isAllowedBackendUrl(value, allowLoopback: kDebugMode)) {
      throw StateError('Connectly API endpoints must use HTTPS outside localhost development.');
    }
    return value;
  }
  static const String _compiledAircobApiUrl = String.fromEnvironment('AIRCOB_API_URL');
  static String get aircobApiUrl {
    final value = _compiledAircobApiUrl.isNotEmpty ? _compiledAircobApiUrl : _read('AIRCOB_API_URL', '');
    if (value.isNotEmpty && !ConnectlySecurityRules.isAllowedBackendUrl(value, allowLoopback: kDebugMode)) {
      throw StateError('Aircob AI endpoints must use HTTPS outside localhost development.');
    }
    return value;
  }
  static bool get showDebugBanner => kDebugMode && _read('ENABLE_DEBUG_BANNER', 'true').toLowerCase() == 'true';
  static const String _compiledSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _compiledSupabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static String get supabaseUrl {
    final value = _compiledSupabaseUrl.isNotEmpty ? _compiledSupabaseUrl : _read('SUPABASE_URL', _defaultSupabaseUrl);
    if (!ConnectlySecurityRules.isAllowedBackendUrl(value, allowLoopback: kDebugMode)) {
      throw StateError('Connectly requires HTTPS for its Supabase endpoint. Only localhost development endpoints may use HTTP.');
    }
    return value;
  }
  static String get supabasePublishableKey => _compiledSupabasePublishableKey.isNotEmpty ? _compiledSupabasePublishableKey : _read('SUPABASE_PUBLISHABLE_KEY', _defaultSupabasePublishableKey);
  static String get turnstileSiteKey => const String.fromEnvironment('TURNSTILE_SITE_KEY').isNotEmpty ? const String.fromEnvironment('TURNSTILE_SITE_KEY') : _read('TURNSTILE_SITE_KEY', '');
  static String get turnstileOrigin => const String.fromEnvironment('TURNSTILE_ORIGIN').isNotEmpty ? const String.fromEnvironment('TURNSTILE_ORIGIN') : _read('TURNSTILE_ORIGIN', '');
  static bool get turnstileEnabled => turnstileSiteKey.isNotEmpty && turnstileOrigin.isNotEmpty;

  static String _read(String key, String fallback) {
    // Accessing dotenv.env before a successful load throws NotInitializedError.
    // Treat an absent .env as an ordinary configuration state instead.
    if (!_dotenvInitialized) return fallback;
    final String? value = dotenv.env[key];
    if (value == null || value.trim().isEmpty) return fallback;
    return value.trim();
  }
}
