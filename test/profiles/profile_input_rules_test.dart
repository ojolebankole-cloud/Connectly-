import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/profiles/domain/profile_input_rules.dart';

void main() {
  group('ProfileInputRules', () {
    test('accepts valid usernames and optional leading at sign', () {
      expect(ProfileInputRules.validateUsername('connectly_user'), isNull);
      expect(ProfileInputRules.validateUsername('@connectly_1'), isNull);
    });

    test('rejects usernames outside database constraints', () {
      expect(ProfileInputRules.validateUsername('ab'), isNotNull);
      expect(ProfileInputRules.validateUsername('not allowed'), isNotNull);
      expect(ProfileInputRules.validateUsername('this_username_is_too_long'), isNotNull);
    });

    test('validates display name and biography boundaries', () {
      expect(ProfileInputRules.validateDisplayName('A'), isNotNull);
      expect(ProfileInputRules.validateDisplayName('Connectly User'), isNull);
      expect(ProfileInputRules.validateBiography(List<String>.filled(160, 'x').join()), isNull);
      expect(ProfileInputRules.validateBiography(List<String>.filled(161, 'x').join()), isNotNull);
    });
  });
}
