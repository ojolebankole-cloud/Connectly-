import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/connectly_bootstrap.dart';
import 'core/logging/app_logger.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppLogger.initialize();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLogger.error(
      'Flutter framework error',
      details.exception,
      details.stack,
    );
  };

  // Do not hold the native Android/iOS launch screen while asynchronous
  // initialization runs. ConnectlyBootstrap paints its own progress/error UI.
  runApp(const ProviderScope(child: ConnectlyBootstrap()));
}
