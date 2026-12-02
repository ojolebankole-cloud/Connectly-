import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/discovery/domain/discovery_rules.dart';

void main() {
  group('DiscoveryRules', () {
    test('normalizes whitespace without changing the search terms', () {
      expect(DiscoveryRules.normalizeQuery('  connectly   moments  '), 'connectly moments');
    });

    test('requires at least two useful characters', () {
      expect(DiscoveryRules.validateQuery(''), isNotNull);
      expect(DiscoveryRules.validateQuery('a'), isNotNull);
      expect(DiscoveryRules.validateQuery('##'), isNotNull);
      expect(DiscoveryRules.validateQuery('  #  '), isNotNull);
    });

    test('accepts names, usernames, phrases and hashtags', () {
      expect(DiscoveryRules.validateQuery('Connectly'), isNull);
      expect(DiscoveryRules.validateQuery('@connectly_app'), isNull);
      expect(DiscoveryRules.validateQuery('#Flutter'), isNull);
      expect(DiscoveryRules.validateQuery('creative community'), isNull);
    });

    test('enforces the 100 character query limit', () {
      expect(DiscoveryRules.validateQuery(List<String>.filled(101, 'a').join()), isNotNull);
      expect(DiscoveryRules.validateQuery(List<String>.filled(100, 'a').join()), isNull);
    });

    test('only exposes the supported discovery categories', () {
      expect(DiscoveryRules.categories, <String>[
        'all', 'users', 'posts', 'moments', 'hashtags', 'communities',
      ]);
    });
  });
}
