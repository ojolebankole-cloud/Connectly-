import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';


FlutterSecureStorage createConnectlyPlatformSecureStorage() => FlutterSecureStorage(
      mOptions: Platform.isMacOS
          ? const MacOsOptions(usesDataProtectionKeychain: false)
          : MacOsOptions.defaultOptions,
    );

/// Persists the Supabase session and PKCE verifier in platform secure storage.
/// A one-time migration keeps users signed in when upgrading from the default
/// SharedPreferences-backed Supabase Flutter v2 session store.
class ConnectlySecureAuthStorage extends LocalStorage {
  ConnectlySecureAuthStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? createConnectlyPlatformSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _sessionKey = 'connectly.supabase.auth.session.v1';
  static const String _pkcePrefix = 'connectly.supabase.auth.pkce.';
  late final SharedPreferencesLocalStorage _legacy =
      SharedPreferencesLocalStorage(persistSessionKey: supabasePersistSessionKey);

  @override
  Future<void> initialize() async {
    await _legacy.initialize();
    final existing = await _storage.read(key: _sessionKey);
    if (existing == null) {
      final legacySession = await _legacy.accessToken();
      if (legacySession != null && legacySession.isNotEmpty) {
        await _storage.write(key: _sessionKey, value: legacySession);
        await _legacy.removePersistedSession();
      }
    }
  }

  @override
  Future<String?> accessToken() => _storage.read(key: _sessionKey);

  @override
  Future<bool> hasAccessToken() async => await _storage.containsKey(key: _sessionKey);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _sessionKey, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _sessionKey);

  String _pkceKey(String key) => '$_pkcePrefix${base64Url.encode(utf8.encode(key)).replaceAll('=', '')}';

  Future<String?> getPkceItem(String key) => _storage.read(key: _pkceKey(key));
  Future<void> setPkceItem(String key, String value) => _storage.write(key: _pkceKey(key), value: value);
  Future<void> removePkceItem(String key) => _storage.delete(key: _pkceKey(key));
}

class ConnectlySecurePkceStorage extends GotrueAsyncStorage {
  ConnectlySecurePkceStorage(this.storage);
  final ConnectlySecureAuthStorage storage;

  @override
  Future<String?> getItem({required String key}) => storage.getPkceItem(key);

  @override
  Future<void> setItem({required String key, required String value}) => storage.setPkceItem(key, value);

  @override
  Future<void> removeItem({required String key}) => storage.removePkceItem(key);
}
