import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/core/security/security_rules.dart';

String tokenWithSession(String sessionId) {
  final payload = base64Url.encode(utf8.encode(jsonEncode({'session_id':sessionId}))).replaceAll('=', '');
  return 'header.$payload.signature';
}

void main() {
  group('Connectly security rules', () {
    test('extracts only a session id claim from a JWT payload', () {
      expect(ConnectlySecurityRules.sessionIdFromJwt(tokenWithSession('abc-123')), 'abc-123');
    });

    test('rejects malformed or missing session tokens', () {
      expect(ConnectlySecurityRules.sessionIdFromJwt(null), isNull);
      expect(ConnectlySecurityRules.sessionIdFromJwt('not-a-jwt'), isNull);
      expect(ConnectlySecurityRules.sessionIdFromJwt('a.e30.c'), isNull);
    });

    test('requires a second verified factor before a factor can be removed', () {
      expect(ConnectlySecurityRules.canRemoveVerifiedMfaFactor(0), isFalse);
      expect(ConnectlySecurityRules.canRemoveVerifiedMfaFactor(1), isFalse);
      expect(ConnectlySecurityRules.canRemoveVerifiedMfaFactor(2), isTrue);
    });

    test('validates six-digit TOTP values and authenticator limits', () {
      expect(ConnectlySecurityRules.isValidTotpCode('123456'), isTrue);
      expect(ConnectlySecurityRules.isValidTotpCode(' 123456 '), isTrue);
      expect(ConnectlySecurityRules.isValidTotpCode('12345'), isFalse);
      expect(ConnectlySecurityRules.isValidTotpCode('12345a'), isFalse);
      expect(ConnectlySecurityRules.canEnrollAnotherMfaFactor(9), isTrue);
      expect(ConnectlySecurityRules.canEnrollAnotherMfaFactor(10), isFalse);
    });

    test('allows HTTPS and loopback HTTP only', () {
      expect(ConnectlySecurityRules.isAllowedBackendUrl('https://project.supabase.co'), isTrue);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('http://localhost:54321', allowLoopback: true), isTrue);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('http://127.0.0.1:54321', allowLoopback: true), isTrue);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('http://localhost:54321'), isFalse);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('http://example.com', allowLoopback: true), isFalse);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('https://user:pass@example.com'), isFalse);
      expect(ConnectlySecurityRules.isAllowedBackendUrl('not a url'), isFalse);
    });
  });
}
