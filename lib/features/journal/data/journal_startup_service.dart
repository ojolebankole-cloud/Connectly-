import 'journal_database.dart';
import 'journal_repository.dart';

/// Runs Journal cache cleanup and attachment security maintenance once.
/// App startup and Journal routes share the same initialization future.
class JournalStartupService {
  JournalStartupService._();

  static Future<void>? _initialization;

  static Future<void> ensureReady() {
    return _initialization ??= _initialize();
  }

  static Future<void> _initialize() async {
    try {
      await JournalDatabase.instance.initialize();

      if (JournalDatabase.instance.isSupported) {
        await JournalRepository().secureLocalAttachments();
      }
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }
}
