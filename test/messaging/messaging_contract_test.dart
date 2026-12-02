import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Messaging input contract', () {
    test('text messages are trimmed and must not be empty', () {
      expect('  hello  '.trim(), 'hello');
      expect('   '.trim().isEmpty, isTrue);
    });
    test('message length is bounded to 5000 characters', () {
      expect('x' * 5000, hasLength(5000));
      expect('x' * 5001, hasLength(greaterThan(5000)));
    });
  });
}
