import 'package:connectly/core/errors/app_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats typed errors with optional code', () {
    expect(const AppError(message: 'Offline').toString(), 'Offline');
    expect(const AppError(message: 'Offline', code: 'NETWORK').toString(), 'NETWORK: Offline');
  });
}
