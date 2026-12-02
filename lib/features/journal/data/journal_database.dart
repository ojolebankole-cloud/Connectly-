import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'journal_crypto.dart';

class JournalDatabase {
  JournalDatabase._();
  static final JournalDatabase instance = JournalDatabase._();
  final Map<String, Database> _databases = <String, Database>{};

  bool get isSupported => !kIsWeb && defaultTargetPlatform != TargetPlatform.windows && defaultTargetPlatform != TargetPlatform.linux;

  Future<void> initialize() async {
    // SQLCipher is provided by sqflite_sqlcipher on Android, iOS and macOS.
    // Fail closed rather than silently opening a plaintext database on a
    // platform for which this SQLCipher plugin has no native implementation.
    await JournalCrypto.instance.clearDecryptedCache();
  }

  Future<Database> databaseFor(String userId) async {
    final existing = _databases[userId];
    if (existing != null) return existing;
    if (!isSupported) {
      throw UnsupportedError('The Journal requires SQLCipher and is unavailable on this platform.');
    }
    final directory = await getApplicationSupportDirectory();
    final safeUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final path = p.join(directory.path, 'connectly_journal_$safeUser.db');
    final file = File(path);
    final backupFile = File('$path.plaintext_migration_backup');
    if (!await file.exists() && await backupFile.exists()) {
      // Recover the original database if the process stopped during the final
      // atomic replacement phase of an earlier migration attempt.
      await backupFile.rename(path);
    }
    final exists = await file.exists() && await file.length() > 0;
    final isLegacyPlaintext = exists && await _hasSqliteHeader(file);
    final key = await JournalCrypto.instance.databaseKey(userId, mayCreate: !exists || isLegacyPlaintext);

    if (isLegacyPlaintext) {
      // Convert standard SQLite using SQLCipher's documented sqlcipher_export
      // flow. PRAGMA rekey cannot encrypt a plaintext SQLite database.
      final encryptedPath = '$path.encrypted_migration';
      final backupPath = backupFile.path;
      final encryptedFile = File(encryptedPath);
      if (await encryptedFile.exists()) await encryptedFile.delete();
      final legacy = await openDatabase(path, version: 1, onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      }, onCreate: (db, version) async {});
      final expectedCounts = <String, int>{};
      try {
        final tables = await legacy.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'");
        for (final tableRow in tables) {
          final tableName = tableRow['name'] as String;
          final count = await legacy.rawQuery('SELECT COUNT(*) AS total FROM \"${tableName.replaceAll('\"', '\"\"')}\"');
          expectedCounts[tableName] = (count.first['total'] as num).toInt();
        }
        await legacy.execute('PRAGMA wal_checkpoint(TRUNCATE)');
        final escapedPath = encryptedPath.replaceAll("'", "''");
        await legacy.execute("ATTACH DATABASE '$escapedPath' AS encrypted KEY '$key'");
        await legacy.rawQuery("SELECT sqlcipher_export('encrypted')");
        await legacy.execute('DETACH DATABASE encrypted');
      } finally {
        await legacy.close();
      }
      if (!await encryptedFile.exists() || await encryptedFile.length() == 0) {
        throw StateError('Journal encryption migration did not produce an encrypted database. The original journal was preserved.');
      }
      // Verify the encrypted copy before replacing the original database.
      final verified = await openDatabase(encryptedPath, version: 1, password: key);
      try {
        for (final entry in expectedCounts.entries) {
          final count = await verified.rawQuery('SELECT COUNT(*) AS total FROM \"${entry.key.replaceAll('\"', '\"\"')}\"');
          final actual = (count.first['total'] as num).toInt();
          if (actual != entry.value) throw StateError('Journal migration verification failed for ${entry.key}. The original database was preserved.');
        }
      } finally {
        await verified.close();
      }
      if (await backupFile.exists()) await backupFile.delete();
      await file.rename(backupPath);
      try {
        await encryptedFile.rename(path);
        final check = await openDatabase(path, version: 1, password: key);
        try { await check.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"); }
        finally { await check.close(); }
        // Best effort only: flash wear-levelling can retain old physical pages.
        await backupFile.delete();
      } catch (_) {
        final failedEncrypted = File(path);
        if (await failedEncrypted.exists()) await failedEncrypted.delete();
        if (await backupFile.exists()) await backupFile.rename(path);
        rethrow;
      }
    }

    final database = await openDatabase(path, version: 3, password: key, onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute("ALTER TABLE documents ADD COLUMN conflict_of_id TEXT");
      }
      if (oldVersion < 3) {
        await db.execute('ALTER TABLE attachments ADD COLUMN upload_url TEXT');
        await db.execute('ALTER TABLE attachments ADD COLUMN upload_offset INTEGER NOT NULL DEFAULT 0');
      }
    }, onConfigure: (db) async {
      await db.execute('PRAGMA foreign_keys = ON');
      await db.execute('PRAGMA journal_mode = DELETE');
      await db.execute('PRAGMA secure_delete = ON');
    }, onCreate: (db, version) async {
      await db.execute('''CREATE TABLE documents (
        id TEXT PRIMARY KEY, title TEXT NOT NULL, content TEXT NOT NULL,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL, folder_id TEXT,
        is_pinned INTEGER NOT NULL DEFAULT 0, is_deleted INTEGER NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'local', server_updated_at TEXT,
        revision INTEGER NOT NULL DEFAULT 1, conflict_of_id TEXT
      )''');
      await db.execute('CREATE INDEX documents_updated_idx ON documents(updated_at DESC)');
      await db.execute('CREATE INDEX documents_folder_idx ON documents(folder_id)');
      await db.execute('''CREATE TABLE folders (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, parent_id TEXT, updated_at TEXT NOT NULL,
        is_deleted INTEGER NOT NULL DEFAULT 0, sync_status TEXT NOT NULL DEFAULT 'local'
      )''');
      await db.execute('''CREATE TABLE document_versions (
        id INTEGER PRIMARY KEY AUTOINCREMENT, document_id TEXT NOT NULL,
        title TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL,
        revision INTEGER NOT NULL, remote_version_id TEXT
      )''');
      await db.execute('CREATE INDEX versions_document_idx ON document_versions(document_id, created_at DESC)');
      await db.execute('''CREATE TABLE attachments (
        id TEXT PRIMARY KEY, document_id TEXT NOT NULL, name TEXT NOT NULL,
        local_path TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL,
        storage_path TEXT, sync_status TEXT NOT NULL DEFAULT 'local',
        upload_url TEXT, upload_offset INTEGER NOT NULL DEFAULT 0
      )''');
      await db.execute('''CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT, entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL, operation TEXT NOT NULL, created_at TEXT NOT NULL,
        UNIQUE(entity_type, entity_id)
      )''');
      await db.execute('''CREATE TABLE settings (
        key TEXT PRIMARY KEY, value TEXT NOT NULL
      )''');
    });
    _databases[userId] = database;
    if (await backupFile.exists()) {
      // The replacement database opened successfully with its key; the
      // plaintext migration backup is no longer needed.
      try { await backupFile.delete(); } catch (_) {}
    }
    return database;
  }

  Future<void> deleteAccountDatabase(String userId) async {
    final database = _databases.remove(userId);
    if (database != null) await database.close();
    final directory = await getApplicationSupportDirectory();
    final safeUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final path = p.join(directory.path, 'connectly_journal_$safeUser.db');
    for (final suffix in <String>['', '-wal', '-shm', '-journal', '.plaintext_migration_backup', '.encrypted_migration']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
    final attachments = Directory(p.join(directory.path, 'Connectly Journal', safeUser));
    if (await attachments.exists()) await attachments.delete(recursive: true);
  }

  Future<bool> _hasSqliteHeader(File file) async {
    final handle = await file.open();
    try {
      final header = await handle.read(16);
      return String.fromCharCodes(header) == 'SQLite format 3\u0000';
    } finally {
      await handle.close();
    }
  }
}
