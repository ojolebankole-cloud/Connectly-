import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'journal_crypto.dart';

/// Remembers the last successfully authenticated account solely to open that
/// account's already-downloaded local journal while the device is offline.
/// Explicit sign-out clears this identity and returns the app to its auth gate.
class JournalOfflineIdentity {
  JournalOfflineIdentity._();
  static const String _key = 'connectly_journal_last_authenticated_user';
  static String? _cachedUserId;
  static StreamSubscription<AuthState>? _subscription;

  static String? get cachedUserId => _cachedUserId;

  static Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    _cachedUserId = preferences.getString(_key);
  }

  static Future<void> remember(String? userId) async {
    if (userId == null || userId.isEmpty) return;
    _cachedUserId = userId;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, userId);
  }

  static Future<void> clear() async {
    _cachedUserId = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_key);
    await JournalCrypto.instance.clearDecryptedCache();
  }

  static void bind(SupabaseClient client) {
    _subscription?.cancel();
    _subscription = client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedOut) {
        unawaited(clear());
      } else {
        final id = data.session?.user.id;
        if (id != null) unawaited(remember(id));
      }
    });
  }
}
