import 'package:connectly/core/config/app_environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('missing optional .env does not make environment getters throw', () async {
    await AppEnvironment.load();

    expect(AppEnvironment.appName, 'Connectly');
    expect(AppEnvironment.supabaseUrl, startsWith('https://'));
    expect(AppEnvironment.supabasePublishableKey, isNotEmpty);
    expect(AppEnvironment.turnstileEnabled, isFalse);
    expect(AppEnvironment.aircobApiUrl, isEmpty);
  });
}
