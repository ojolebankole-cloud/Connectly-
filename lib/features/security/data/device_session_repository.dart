import '../../calls/data/call_platform_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/security_rules.dart';
import '../../../core/security/secure_auth_storage.dart';

class DeviceSessionRepository {
  DeviceSessionRepository(this.client, {FlutterSecureStorage? secureStorage})
      : secureStorage = secureStorage ?? createConnectlyPlatformSecureStorage();

  final SupabaseClient client;
  final FlutterSecureStorage secureStorage;
  String get uid => client.auth.currentUser?.id ?? (throw AuthException('Sign in first.'));

  String get platform => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.windows => 'windows',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.linux => 'linux',
    _ => kIsWeb ? 'web' : 'unknown',
  };

  String get deviceName => switch (platform) {
    'android' => 'Android device',
    'ios' => 'Apple mobile device',
    'windows' => 'Windows desktop',
    'macos' => 'Mac desktop',
    'linux' => 'Linux desktop',
    'web' => 'Web browser',
    _ => 'Unknown device',
  };

  String? get authSessionId => ConnectlySecurityRules.sessionIdFromJwt(client.auth.currentSession?.accessToken);

  Future<String> _deviceId() async {
    var value = await secureStorage.read(key: 'connectly.device.id.v1');
    if (value == null || value.isEmpty) {
      value = const Uuid().v4();
      await secureStorage.write(key: 'connectly.device.id.v1', value: value);
    }
    return value;
  }

  Future<void> registerCurrent() async {
    final sessionId = authSessionId;
    if (sessionId == null) throw StateError('This sign-in token does not expose a session identifier. Update the app and sign in again.');
    final now = DateTime.now().toUtc().toIso8601String();
    await client.from('device_sessions').upsert({
      'user_id': uid,
      'device_id': await _deviceId(),
      'auth_session_id': sessionId,
      'platform': platform,
      'device_name': deviceName,
      'last_seen_at': now,
      'revoked_at': null,
    }, onConflict: 'user_id,auth_session_id');
  }

  Future<List<Map<String,dynamic>>> listDevices() async {
    final rows = await client.from('device_sessions').select('id,device_id,auth_session_id,platform,device_name,created_at,last_seen_at,revoked_at')
      .eq('user_id', uid).order('last_seen_at', ascending: false).limit(50);
    return rows.cast<Map<String,dynamic>>();
  }

  Future<void> signOutOtherDevices() async {
    final sessionId = authSessionId;
    if (sessionId == null) throw StateError('Could not identify the current sign-in session.');
    await client.auth.signOut(scope: SignOutScope.others);
    await client.from('device_sessions').update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
      .eq('user_id', uid).neq('auth_session_id', sessionId).isFilter('revoked_at', null);
  }

  Future<void> signOutThisDevice() async {
    final sessionId = authSessionId;
    if (sessionId != null) {
      await client.from('device_sessions').update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', uid).eq('auth_session_id', sessionId);
    }
    await CallPlatformService.instance.unregisterCurrentDevice();
    await client.auth.signOut(scope: SignOutScope.local);
  }
}
