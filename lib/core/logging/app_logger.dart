import 'package:logger/logger.dart';

abstract final class AppLogger {
  static late final Logger _logger;

  static void initialize() {
    _logger = Logger(
      filter: DevelopmentLogFilter(),
      printer: PrettyPrinter(methodCount: 0, errorMethodCount: 5, lineLength: 100),
    );
  }

  static void debug(String message, [Object? error, StackTrace? stackTrace]) =>
      _logger.d(message, error: error, stackTrace: stackTrace);
  static void info(String message) => _logger.i(message);
  static void warning(String message, [Object? error, StackTrace? stackTrace]) =>
      _logger.w(message, error: error, stackTrace: stackTrace);
  static void error(String message, [Object? error, StackTrace? stackTrace]) =>
      _logger.e(message, error: error, stackTrace: stackTrace);
}

class DevelopmentLogFilter extends LogFilter {
  @override
  bool shouldLog(LogEvent event) =>
      const bool.fromEnvironment('dart.vm.product') == false ||
      event.level == Level.error;
}
