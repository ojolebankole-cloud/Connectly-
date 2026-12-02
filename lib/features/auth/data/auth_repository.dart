import '../../calls/data/call_platform_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/security/security_rules.dart';

class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;
  GoTrueClient get _auth => _client.auth;
  User? get currentUser => _auth.currentUser;
  Session? get currentSession => _auth.currentSession;
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  static const String redirectUrl = 'connectly://auth-callback';

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String displayName,
    String? captchaToken,
  }) {
    return _auth.signUp(
      email: email.trim().toLowerCase(),
      password: password,
      emailRedirectTo: redirectUrl,
      data: <String, dynamic>{'display_name': displayName.trim()},
      captchaToken: captchaToken,
    );
  }

  Future<AuthResponse> signIn({required String email, required String password}) {
    return _auth.signInWithPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
  }

  Future<void> resendSignupEmail(String email) async {
    await _auth.resend(
      type: OtpType.signup,
      email: email.trim().toLowerCase(),
      emailRedirectTo: redirectUrl,
    );
  }

  Future<AuthResponse> verifySignupCode({
    required String email,
    required String token,
  }) {
    return _auth.verifyOTP(
      type: OtpType.signup,
      email: email.trim().toLowerCase(),
      token: token.trim(),
    );
  }

  Future<void> sendPasswordRecovery(String email) {
    return _auth.resetPasswordForEmail(
      email.trim().toLowerCase(),
      redirectTo: redirectUrl,
    );
  }

  Future<UserResponse> updatePassword(String password) {
    return _auth.updateUser(UserAttributes(password: password));
  }

  Future<void> requestPhoneChange(String phone) async {
    await _auth.updateUser(UserAttributes(phone: phone.trim()));
  }

  Future<AuthResponse> verifyPhoneChange({
    required String phone,
    required String token,
  }) {
    return _auth.verifyOTP(
      type: OtpType.phoneChange,
      phone: phone.trim(),
      token: token.trim(),
    );
  }

  Future<void> resendPhoneChange(String phone) async {
    await _auth.resend(type: OtpType.phoneChange, phone: phone.trim());
  }

  Future<Map<String, dynamic>?> loadMyProfile() async {
    final User? user = currentUser;
    if (user == null) return null;
    final Map<String, dynamic>? row = await _client
        .from('profiles')
        .select('id, username, display_name, bio, avatar_path, is_onboarded, created_at, updated_at')
        .eq('id', user.id)
        .maybeSingle();
    return row;
  }

  Future<bool> isUsernameAvailable(String username) async {
    final String normalized = username.trim().toLowerCase();
    final User? user = currentUser;
    if (user == null) throw AuthException('Sign in to choose a username.');
    final Map<String, dynamic>? existing = await _client
        .from('profiles')
        .select('id')
        .eq('username', normalized)
        .maybeSingle();
    return existing == null || existing['id'] == user.id;
  }

  Future<void> saveUsername(String username) async {
    final User? user = currentUser;
    if (user == null) throw AuthException('Your session has expired. Sign in again.');
    final Map<String, dynamic>? updated = await _client.from('profiles').update(<String, dynamic>{
      'username': username.trim().toLowerCase(),
    }).eq('id', user.id).select('id').maybeSingle();
    if (updated == null) throw StateError('Your profile could not be found. Please sign out and sign in again.');
  }

  Future<void> saveProfile({
    required String displayName,
    required String bio,
  }) async {
    final User? user = currentUser;
    if (user == null) throw AuthException('Your session has expired. Sign in again.');
    final Map<String, dynamic>? updated = await _client.from('profiles').update(<String, dynamic>{
      'display_name': displayName.trim(),
      'bio': bio.trim(),
      'is_onboarded': true,
    }).eq('id', user.id).select('id').maybeSingle();
    if (updated == null) throw StateError('Your profile could not be found. Please sign out and sign in again.');
  }

  Future<void> signOutThisDevice() async {
    final userId = currentUser?.id;
    final sessionId = ConnectlySecurityRules.sessionIdFromJwt(currentSession?.accessToken);
    if (userId != null && sessionId != null) {
      try {
        await _client.from('device_sessions').update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
            .eq('user_id', userId).eq('auth_session_id', sessionId);
      } catch (_) { /* Session sign-out must not depend on device inventory availability. */ }
    }
    await CallPlatformService.instance.unregisterCurrentDevice();
    await _auth.signOut(scope: SignOutScope.local);
  }

  Future<void> signOutOtherDevices() async {
    final userId = currentUser?.id;
    final sessionId = ConnectlySecurityRules.sessionIdFromJwt(currentSession?.accessToken);
    await _auth.signOut(scope: SignOutScope.others);
    if (userId != null && sessionId != null) {
      try {
        await _client.from('device_sessions').update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
            .eq('user_id', userId).neq('auth_session_id', sessionId).isFilter('revoked_at', null);
      } catch (_) { /* Auth refresh-token revocation is authoritative; inventory is best-effort. */ }
    }
  }
}
