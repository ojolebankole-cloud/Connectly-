/// Typed application error safe to expose to presentation-layer code.
class AppError implements Exception {
  const AppError({required this.message, this.code, this.cause, this.stackTrace});

  final String message;
  final String? code;
  final Object? cause;
  final StackTrace? stackTrace;

  @override
  String toString() => code == null ? message : '$code: $message';
}
