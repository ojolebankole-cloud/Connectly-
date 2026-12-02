import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

import '../domain/journal_models.dart';
import 'journal_database.dart';
import 'journal_crypto.dart';
import 'journal_offline_identity.dart';
import 'journal_resumable_upload_service.dart';

class JournalRepository {
  JournalRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  static const Uuid _uuid = Uuid();
  static const String bucket = 'connectly-documents';
  static const int maxAttachmentBytes = 45 * 1024 * 1024;
  static final Sha256 _sha256 = Sha256();
  static final Map<String, Future<JournalSyncReport>> _activeSyncs = <String, Future<JournalSyncReport>>{};
  static final Set<String> _syncRerunRequested = <String>{};
  static final Set<String> _accountsBeingDeleted = <String>{};
  String? get _authenticatedUserId => _client.auth.currentUser?.id;
  String? get _userId => _authenticatedUserId ?? JournalOfflineIdentity.cachedUserId;
  String get localAccountScope => (_userId ?? 'offline_guest').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  Future<Database> get _db => JournalDatabase.instance.databaseFor(_userId ?? 'offline_guest');

  Future<List<JournalDocument>> documents({String? folderId, String query = ''}) async {
    final db = await _db;
    final where = <String>['is_deleted = 0'];
    final args = <Object?>[];
    if (folderId != null) { where.add('folder_id = ?'); args.add(folderId); }
    if (query.trim().isNotEmpty) { where.add('(title LIKE ? OR content LIKE ?)'); args..add('%${query.trim()}%')..add('%${query.trim()}%'); }
    final rows = await db.query('documents', where: where.join(' AND '), whereArgs: args, orderBy: 'is_pinned DESC, updated_at DESC');
    return rows.map(JournalDocument.fromMap).toList();
  }

  Future<JournalDocument?> document(String id) async {
    final db = await _db;
    final rows = await db.query('documents', where: 'id = ? AND is_deleted = 0', whereArgs: <Object?>[id], limit: 1);
    return rows.isEmpty ? null : JournalDocument.fromMap(rows.first);
  }

  Future<JournalDocument> createDocument({String title = 'Untitled journal entry', String? folderId}) async {
    final now = DateTime.now();
    final doc = JournalDocument(id: _uuid.v4(), title: title, content: <dynamic>[<String, dynamic>{'insert': '\n'}], createdAt: now, updatedAt: now, folderId: folderId, syncStatus: 'pending');
    final db = await _db;
    await db.insert('documents', doc.toMap());
    await _queue('document', doc.id, 'upsert');
    unawaited(sync().then<void>((_) {}));
    return doc;
  }

  Future<void> saveDocument(JournalDocument doc, {bool createVersion = false}) async {
    final db = await _db;
    final now = DateTime.now();
    final old = await document(doc.id);
    bool recordVersion = createVersion && old != null;
    if (recordVersion) {
      final latest = await db.query('document_versions', where: 'document_id = ?', whereArgs: <Object?>[doc.id], orderBy: 'created_at DESC', limit: 1);
      if (latest.isNotEmpty) {
        final lastAt = DateTime.tryParse(latest.first['created_at'] as String? ?? '');
        if (lastAt != null && now.difference(lastAt).inMinutes < 5) recordVersion = false;
      }
    }
    if (recordVersion && old != null) {
      final versionId = await db.insert('document_versions', <String, Object?>{
        'document_id': old.id, 'title': old.title, 'content': jsonEncode(old.content),
        'created_at': now.toUtc().toIso8601String(), 'revision': old.revision, 'remote_version_id': null,
      });
      await _queue('version', versionId.toString(), 'upsert');
      await db.execute('DELETE FROM document_versions WHERE id IN (SELECT id FROM document_versions WHERE document_id = ? ORDER BY created_at DESC LIMIT -1 OFFSET 50)', <Object?>[doc.id]);
    }
    final safeContent = await normalizeEditorContent(doc.content);
    final updated = JournalDocument(
      id: doc.id, title: doc.title.trim().isEmpty ? 'Untitled' : doc.title.trim(), content: safeContent,
      createdAt: doc.createdAt, updatedAt: now, folderId: doc.folderId, isPinned: doc.isPinned,
      isDeleted: doc.isDeleted, syncStatus: 'pending', serverUpdatedAt: doc.serverUpdatedAt,
      revision: doc.revision + 1, conflictOfId: doc.conflictOfId,
    );
    await db.insert('documents', updated.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    await _queue('document', doc.id, 'upsert');
    unawaited(sync().then<void>((_) {}));
  }

  Future<void> deleteDocument(String id) async {
    final db = await _db;
    await db.update('documents', <String, Object?>{'is_deleted': 1, 'updated_at': DateTime.now().toUtc().toIso8601String(), 'sync_status': 'pending'}, where: 'id = ?', whereArgs: <Object?>[id]);
    await _queue('document', id, 'delete');
    // Attachment cleanup is deferred until sync has had a chance to preserve
    // any newer cloud copy as a conflict document.
    unawaited(sync().then<void>((_) {}));
  }

  Future<void> _cleanupUnreferencedAttachments() async {
    final db = await _db;
    final rows = await db.query('attachments');
    final activeDocs = await db.query('documents', columns: <String>['id', 'content'], where: 'is_deleted = 0');
    for (final row in rows) {
      final attachment = JournalAttachment.fromMap(await _ensureEncryptedAttachment(db, row));
      final token = 'connectly-attachment://${attachment.id}';
      final referenced = activeDocs.any((doc) =>
          doc['id'] == attachment.documentId || (doc['content'] as String? ?? '').contains(token));
      if (!referenced) await removeAttachment(attachment);
    }
  }

  Future<void> togglePin(JournalDocument doc) => saveDocument(JournalDocument(id: doc.id, title: doc.title, content: doc.content, createdAt: doc.createdAt, updatedAt: doc.updatedAt, folderId: doc.folderId, isPinned: !doc.isPinned, isDeleted: doc.isDeleted, syncStatus: doc.syncStatus, serverUpdatedAt: doc.serverUpdatedAt, revision: doc.revision, conflictOfId: doc.conflictOfId));

  Future<List<JournalFolder>> folders() async {
    final db = await _db;
    final rows = await db.query('folders', where: 'is_deleted = 0', orderBy: 'name COLLATE NOCASE');
    return rows.map(JournalFolder.fromMap).toList();
  }

  Future<JournalFolder> createFolder(String name, {String? parentId}) async {
    final folder = JournalFolder(id: _uuid.v4(), name: name.trim(), parentId: parentId, updatedAt: DateTime.now());
    final db = await _db;
    await db.insert('folders', <String, Object?>{...folder.toMap(), 'sync_status': 'pending'});
    await _queue('folder', folder.id, 'upsert');
    unawaited(sync().then<void>((_) {}));
    return folder;
  }

  Future<void> moveDocument(JournalDocument doc, String? folderId) async {
    await saveDocument(JournalDocument(id: doc.id, title: doc.title, content: doc.content, createdAt: doc.createdAt, updatedAt: doc.updatedAt, folderId: folderId, isPinned: doc.isPinned, isDeleted: doc.isDeleted, revision: doc.revision, serverUpdatedAt: doc.serverUpdatedAt, conflictOfId: doc.conflictOfId));
  }

  Future<void> deleteFolder(String id) async {
    final db = await _db;
    await db.update('folders', <String, Object?>{'is_deleted': 1, 'sync_status': 'pending'}, where: 'id = ?', whereArgs: <Object?>[id]);
    final affected = await db.query('documents', columns: <String>['id'], where: 'folder_id = ?', whereArgs: <Object?>[id]);
    await db.update('documents', <String, Object?>{'folder_id': null, 'sync_status': 'pending'}, where: 'folder_id = ?', whereArgs: <Object?>[id]);
    for (final row in affected) { await _queue('document', row['id'] as String, 'upsert'); }
    await _queue('folder', id, 'delete');
    unawaited(sync().then<void>((_) {}));
  }

  Future<List<Map<String, dynamic>>> versions(String documentId) async {
    final db = await _db;
    return db.query('document_versions', where: 'document_id = ?', whereArgs: <Object?>[documentId], orderBy: 'created_at DESC');
  }

  Future<void> restoreVersion(Map<String, dynamic> version, JournalDocument current) async {
    final content = jsonDecode(version['content'] as String) as List<dynamic>;
    await saveDocument(JournalDocument(id: current.id, title: version['title'] as String, content: content, createdAt: current.createdAt, updatedAt: current.updatedAt, folderId: current.folderId, isPinned: current.isPinned, revision: current.revision, conflictOfId: current.conflictOfId), createVersion: true);
  }

  Future<JournalAttachment> addAttachment(String documentId, File file, {String? mimeType}) async {
    final id = _uuid.v4();
    final stat = await file.stat();
    if (stat.size > maxAttachmentBytes) throw const FormatException('Journal attachments are limited to 45 MiB. Choose a smaller file.');
    final appDir = await getApplicationSupportDirectory();
    final accountFolder = (_userId ?? 'offline_guest').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final stored = File(p.join(appDir.path, 'Connectly Journal', accountFolder, 'attachments', id, '${p.basename(file.path)}.c4enc'));
    await JournalCrypto.instance.encryptAttachment(_userId ?? 'offline_guest', id, file, stored.path);
    final attachment = JournalAttachment(id: id, documentId: documentId, name: p.basename(file.path), localPath: stored.path, mimeType: mimeType ?? _mimeFor(file.path), sizeBytes: stat.size);
    final db = await _db;
    await db.insert('attachments', attachment.toMap());
    await _queue('attachment', attachment.id, 'upload');
    unawaited(sync().then<void>((_) {}));
    return attachment;
  }

  Future<List<JournalAttachment>> attachments(String documentId) async {
    final db = await _db;
    final rows = await db.query('attachments', where: 'document_id = ?', whereArgs: <Object?>[documentId]);
    final migrated = <JournalAttachment>[];
    for (final row in rows) { migrated.add(JournalAttachment.fromMap(await _ensureEncryptedAttachment(db, row))); }
    return migrated;
  }

  Future<int> storageBytes() async {
    final db = await _db;
    final rows = await db.rawQuery('SELECT COALESCE(SUM(size_bytes), 0) AS total FROM attachments');
    return (rows.first['total'] as num? ?? 0).toInt();
  }

  Future<void> removeAttachment(JournalAttachment item) async {
    final db = await _db;
    await _queue('attachment', item.id, 'delete');
    await db.delete('attachments', where: 'id = ?', whereArgs: <Object?>[item.id]);
    final file = File(item.localPath);
    if (await file.exists()) await file.delete();
    await JournalCrypto.instance.clearAttachmentCache(_userId ?? 'offline_guest', item.id);
    if (item.storagePath != null) unawaited(sync().then<void>((_) {}));
  }

  Future<void> _queue(String type, String id, String operation) async {
    final db = await _db;
    await db.insert('sync_queue', <String, Object?>{'entity_type': type, 'entity_id': id, 'operation': operation, 'created_at': DateTime.now().toUtc().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> pendingSyncCount() async => (await (await _db).rawQuery('SELECT COUNT(*) AS total FROM sync_queue')).first['total'] as int? ?? 0;

  /// Offline-first sync. Local writes always commit first. Remote edits that
  /// collide with unsynced local edits are preserved as a conflict copy.
  Future<JournalSyncReport> sync() async {
    final userId = _authenticatedUserId;
    if (userId == null) {
      return const JournalSyncReport(connected: false, pushed: 0, pulled: 0, conflicts: 0, message: 'Sign in to sync. Your local documents remain available.');
    }
    if (_accountsBeingDeleted.contains(userId)) {
      return const JournalSyncReport(connected: false, pushed: 0, pulled: 0, conflicts: 0, message: 'Account deletion is being finalized.');
    }
    final running = _activeSyncs[userId];
    if (running != null) {
      _syncRerunRequested.add(userId);
      return running;
    }
    late Future<JournalSyncReport> task;
    task = _syncLoop(userId);
    _activeSyncs[userId] = task;
    try {
      return await task;
    } finally {
      if (identical(_activeSyncs[userId], task)) _activeSyncs.remove(userId);
    }
  }

  Future<JournalSyncReport> _syncLoop(String userId) async {
    late JournalSyncReport report;
    do {
      _syncRerunRequested.remove(userId);
      report = await _performSync();
    } while (_syncRerunRequested.remove(userId) && report.connected && _authenticatedUserId == userId);
    return report;
  }

  Future<JournalSyncReport> _performSync() async {
    final userId = _authenticatedUserId;
    if (userId == null) return const JournalSyncReport(connected: false, pushed: 0, pulled: 0, conflicts: 0, message: 'Sign in to sync. Your local documents remain available.');
    int pushed = 0, pulled = 0, conflicts = 0;
    try {
      final db = await _db;
      await db.delete('sync_queue', where: "entity_type = 'version' AND entity_id NOT IN (SELECT CAST(id AS TEXT) FROM document_versions)");
      final foldersLocal = await db.query('folders', where: "sync_status = 'pending'");
      for (final row in foldersLocal) {
        await _client.from('journal_folders').upsert(<String, dynamic>{'id': row['id'], 'owner_id': userId, 'name': row['name'], 'parent_id': row['parent_id'], 'updated_at': row['updated_at'], 'deleted_at': row['is_deleted'] == 1 ? DateTime.now().toUtc().toIso8601String() : null}, onConflict: 'id');
        await db.update('folders', <String, Object?>{'sync_status': 'synced'}, where: 'id = ?', whereArgs: <Object?>[row['id']]);
        await db.delete('sync_queue', where: "entity_type = 'folder' AND entity_id = ?", whereArgs: <Object?>[row['id']]);
      }

      final localDocs = await db.query('documents', where: "sync_status = 'pending' OR sync_status = 'local'", orderBy: 'updated_at ASC');
      for (final row in localDocs) {
        final doc = JournalDocument.fromMap(row);
        final remote = await _client.from('journal_documents').select().eq('id', doc.id).maybeSingle();
        if (remote != null && remote['updated_at'] != null && doc.syncStatus == 'pending') {
          final remoteAt = DateTime.parse(remote['updated_at'] as String).toLocal();
          final remoteRevision = (remote['revision'] as num? ?? 1).toInt();
          final changedSinceBase = doc.serverUpdatedAt != null
              ? remoteAt.isAfter(doc.serverUpdatedAt!)
              : remoteRevision >= doc.revision;
          if (changedSinceBase) {
            final cloudVersion = JournalDocument.fromRemote(remote);
            final conflict = JournalDocument(id: _uuid.v4(), title: '${cloudVersion.title} (cloud conflict copy)', content: cloudVersion.content, createdAt: DateTime.now(), updatedAt: DateTime.now(), folderId: cloudVersion.folderId, syncStatus: 'pending', conflictOfId: doc.id);
            await db.insert('documents', conflict.toMap());
            final conflictRemote = await _client.from('journal_documents').upsert(<String, dynamic>{
              'id': conflict.id, 'owner_id': userId, 'title': conflict.title,
              'content_delta': await _cloudSafeDelta(conflict.content), 'plain_text': conflict.plainText,
              'folder_id': conflict.folderId, 'is_pinned': false, 'revision': conflict.revision, 'conflict_of_id': conflict.conflictOfId,
              'updated_at': conflict.updatedAt.toUtc().toIso8601String(), 'deleted_at': null,
            }, onConflict: 'id').select('updated_at').single();
            await db.update('documents', <String, Object?>{'sync_status': 'synced', 'server_updated_at': conflictRemote['updated_at']}, where: 'id = ?', whereArgs: <Object?>[conflict.id]);
            await db.update('documents', <String, Object?>{'server_updated_at': remoteAt.toUtc().toIso8601String()}, where: 'id = ?', whereArgs: <Object?>[doc.id]);
            conflicts++;
          }
        }
        final payload = <String, dynamic>{
          'id': doc.id, 'owner_id': userId, 'title': doc.title,
          'content_delta': await _cloudSafeDelta(doc.content), 'plain_text': doc.plainText,
          'folder_id': doc.folderId, 'is_pinned': doc.isPinned,
          'revision': doc.revision, 'conflict_of_id': doc.conflictOfId, 'updated_at': doc.updatedAt.toUtc().toIso8601String(),
          'deleted_at': doc.isDeleted ? doc.updatedAt.toUtc().toIso8601String() : null,
        };
        final remoteSaved = await _client.from('journal_documents').upsert(payload, onConflict: 'id').select('updated_at').single();
        final updated = <String, Object?>{'sync_status': 'synced', 'server_updated_at': remoteSaved['updated_at']};
        await db.update('documents', updated, where: 'id = ?', whereArgs: <Object?>[doc.id]);
        await db.delete('sync_queue', where: "entity_type = 'document' AND entity_id = ?", whereArgs: <Object?>[doc.id]);
        pushed++;
      }

      final pendingAttachmentDeletes = await db.query('sync_queue', where: "entity_type = 'attachment' AND operation = 'delete'");
      for (final queued in pendingAttachmentDeletes) {
        final remote = await _client.from('journal_attachments').select('storage_path').eq('id', queued['entity_id'] as String).maybeSingle();
        if (remote != null) {
          final storagePath = remote['storage_path'] as String;
          await _client.storage.from(bucket).remove(<String>[storagePath]);
          await _client.from('journal_attachments').delete().eq('id', queued['entity_id'] as String);
        }
        await db.delete('sync_queue', where: 'id = ?', whereArgs: <Object?>[queued['id']]);
      }

      final remoteDocs = <dynamic>[];
      for (var offset = 0;; offset += 500) {
        final page = await _client.from('journal_documents').select().eq('owner_id', userId).order('updated_at').range(offset, offset + 499);
        remoteDocs.addAll(page);
        if (page.length < 500) break;
      }
      for (final remoteRaw in remoteDocs) {
        final remote = Map<String, dynamic>.from(remoteRaw as Map);
        final local = await document(remote['id'] as String);
        if (local != null && (local.syncStatus == 'pending' || local.syncStatus == 'local')) continue;
        final incoming = JournalDocument.fromRemote(remote);
        if (local == null || (incoming.serverUpdatedAt != null && (local.serverUpdatedAt == null || incoming.serverUpdatedAt!.isAfter(local.serverUpdatedAt!)))) {
          await db.insert('documents', incoming.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          pulled++;
        }
      }

      final localVersions = await db.query('document_versions', where: 'remote_version_id IS NULL');
      for (final version in localVersions) {
        final documentId = version['document_id'] as String;
        final inserted = await _client.from('journal_document_versions').insert(<String, dynamic>{
          'owner_id': userId, 'document_id': documentId, 'title': version['title'],
          'content_delta': await _cloudSafeDelta(jsonDecode(version['content'] as String) as List<dynamic>), 'revision': version['revision'],
          'created_at': version['created_at'],
        }).select('id').single();
        await db.update('document_versions', <String, Object?>{'remote_version_id': inserted['id']}, where: 'id = ?', whereArgs: <Object?>[version['id']]);
        await db.delete('sync_queue', where: "entity_type = 'version' AND entity_id = ?", whereArgs: <Object?>[(version['id'] as int).toString()]);
      }
      final remoteVersions = <dynamic>[];
      for (var offset = 0;; offset += 500) {
        final page = await _client.from('journal_document_versions').select().eq('owner_id', userId).range(offset, offset + 499);
        remoteVersions.addAll(page);
        if (page.length < 500) break;
      }
      for (final rawVersion in remoteVersions) {
        final version = Map<String, dynamic>.from(rawVersion as Map);
        final exists = await db.query('document_versions', where: 'remote_version_id = ?', whereArgs: <Object?>[version['id']], limit: 1);
        if (exists.isEmpty) {
          await db.insert('document_versions', <String, Object?>{
            'document_id': version['document_id'], 'title': version['title'],
            'content': jsonEncode(version['content_delta']), 'created_at': version['created_at'],
            'revision': version['revision'], 'remote_version_id': version['id'],
          });
        }
      }

      final remoteFolders = <dynamic>[];
      for (var offset = 0;; offset += 500) {
        final page = await _client.from('journal_folders').select().eq('owner_id', userId).range(offset, offset + 499);
        remoteFolders.addAll(page);
        if (page.length < 500) break;
      }
      for (final raw in remoteFolders) {
        final row = Map<String, dynamic>.from(raw as Map);
        await db.insert('folders', <String, Object?>{'id': row['id'], 'name': row['name'], 'parent_id': row['parent_id'], 'updated_at': row['updated_at'], 'is_deleted': row['deleted_at'] == null ? 0 : 1, 'sync_status': 'synced'}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final remoteAttachments = <dynamic>[];
      for (var offset = 0;; offset += 500) {
        final page = await _client.from('journal_attachments').select().eq('owner_id', userId).range(offset, offset + 499);
        remoteAttachments.addAll(page);
        if (page.length < 500) break;
      }
      for (final rawAttachment in remoteAttachments) {
        final remoteAttachment = Map<String, dynamic>.from(rawAttachment as Map);
        final existing = await db.query('attachments', where: 'id = ?', whereArgs: <Object?>[remoteAttachment['id']], limit: 1);
        if (existing.isNotEmpty) {
          final migratedExisting = await _ensureEncryptedAttachment(db, existing.first);
          if (await File(migratedExisting['local_path'] as String).exists()) continue;
        }
        final remotePath = remoteAttachment['storage_path'] as String;
        final expectedDigest = remoteAttachment['sha256'] as String?;
        final remoteFileName = remoteAttachment['file_name'] as String;
        final appDir = await getApplicationSupportDirectory();
        final accountFolder = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final attachmentId = remoteAttachment['id'] as String;
        final local = File(p.join(appDir.path, 'Connectly Journal', accountFolder, 'attachments', attachmentId, '$remoteFileName.c4enc'));
        final staging = await _stagingFile(userId, 'download');
        try {
          await _downloadToFile(remotePath, staging);
          if (expectedDigest != null && await _digestFile(staging) != expectedDigest) {
            throw StateError('Attachment integrity check failed for $remoteFileName');
          }
          await JournalCrypto.instance.encryptAttachment(userId, attachmentId, staging, local.path);
        } finally {
          try { if (await staging.exists()) await staging.delete(); } catch (_) {}
        }
        await db.insert('attachments', <String, Object?>{
          'id': remoteAttachment['id'], 'document_id': remoteAttachment['document_id'],
          'name': remoteFileName, 'local_path': local.path,
          'mime_type': remoteAttachment['mime_type'], 'size_bytes': remoteAttachment['size_bytes'],
          'storage_path': remoteAttachment['storage_path'], 'sync_status': 'synced',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await _replaceRemoteImageReference(db, remoteAttachment['id'] as String, 'connectly-attachment://${remoteAttachment['id']}');
        pulled++;
      }

      // Resolve orphaned attachments only after remote documents and their
      // attachment metadata have been reconciled. This protects images shared
      // by a newly-created conflict copy from being deleted with the original.
      await _cleanupUnreferencedAttachments();
      final queuedAttachmentDeletes = await db.query('sync_queue', where: "entity_type = 'attachment' AND operation = 'delete'");
      if (queuedAttachmentDeletes.isNotEmpty) _syncRerunRequested.add(userId);

      final pendingAttachments = await db.query('attachments', where: "sync_status != 'synced'");
      int oversizedAttachments = 0;
      for (final rawRow in pendingAttachments) {
        final row = await _ensureEncryptedAttachment(db, rawRow);
        final attachment = JournalAttachment.fromMap(row);
        final file = File(attachment.localPath);
        if (!await file.exists()) continue;
        if (attachment.sizeBytes > maxAttachmentBytes) { oversizedAttachments++; continue; }
        final staging = await _stagingFile(userId, 'upload');
        try {
          await JournalCrypto.instance.decryptAttachmentToFile(userId, attachment.id, file, staging);
          final digest = await _digestFile(staging);
          final storagePath = '$userId/${attachment.documentId}/${attachment.id}_${p.basename(attachment.name)}';
          // TUS sends bounded chunks and persists the server's acknowledged
          // offset so an interrupted upload can resume on the next sync.
          final savedSession = row['upload_url'] as String?;
          await JournalResumableUploadService(_client).upload(
            bucket: bucket,
            objectPath: storagePath,
            file: staging,
            contentType: attachment.mimeType,
            previousUploadUrl: savedSession,
            saveProgress: (uploadUrl, offset) => db.update('attachments', <String, Object?>{
              'upload_url': uploadUrl,
              'upload_offset': offset,
            }, where: 'id = ?', whereArgs: <Object?>[attachment.id]),
          );
          await _client.from('journal_attachments').upsert(<String, dynamic>{'id': attachment.id, 'owner_id': userId, 'document_id': attachment.documentId, 'storage_path': storagePath, 'file_name': attachment.name, 'mime_type': attachment.mimeType, 'size_bytes': attachment.sizeBytes, 'sha256': digest}, onConflict: 'id');
          await db.update('attachments', <String, Object?>{'storage_path': storagePath, 'sync_status': 'synced', 'upload_url': null, 'upload_offset': 0}, where: 'id = ?', whereArgs: <Object?>[attachment.id]);
          await db.delete('sync_queue', where: "entity_type = 'attachment' AND entity_id = ?", whereArgs: <Object?>[attachment.id]);
          pushed++;
        } finally {
          try { if (await staging.exists()) await staging.delete(); } catch (_) {}
        }
      }
      final notes = <String>[];
      if (conflicts > 0) notes.add('$conflicts cloud conflict copy/copies preserved');
      if (oversizedAttachments > 0) notes.add('$oversizedAttachments attachment(s) over 45 MiB remain on this device only');
      final details = notes.join(' • ');
      return JournalSyncReport(connected: true, pushed: pushed, pulled: pulled, conflicts: conflicts, message: notes.isEmpty ? 'Sync complete' : 'Sync complete • $details');
    } on PostgrestException catch (error) {
      return JournalSyncReport(connected: false, pushed: pushed, pulled: pulled, conflicts: conflicts, message: 'Sync paused: ${error.message}');
    } on StorageException catch (error) {
      return JournalSyncReport(connected: false, pushed: pushed, pulled: pulled, conflicts: conflicts, message: 'Attachment sync paused: ${error.message}');
    } catch (error) {
      return JournalSyncReport(connected: false, pushed: pushed, pulled: pulled, conflicts: conflicts, message: 'Offline or sync unavailable: $error');
    }
  }

  Future<File> _stagingFile(String userId, String purpose) async {
    final temp = await getTemporaryDirectory();
    final scope = base64Url.encode(utf8.encode(userId)).replaceAll('=', '');
    final file = File(p.join(temp.path, 'connectly_journal_decrypted', scope, 'sync-staging', '${purpose}_${_uuid.v4()}.tmp'));
    await file.parent.create(recursive: true);
    return file;
  }

  Future<String> _digestFile(File file) async {
    final sink = _sha256.newHashSink();
    await for (final chunk in file.openRead()) { sink.add(chunk); }
    sink.close();
    final digest = await sink.hash();
    return digest.bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _downloadToFile(String storagePath, File target) async {
    await target.parent.create(recursive: true);
    final sink = target.openWrite(mode: FileMode.write);
    try {
      await for (final chunk in _client.storage.from(bucket).downloadStream(storagePath)) {
        sink.add(chunk);
      }
      await sink.flush();
    } catch (_) {
      await sink.close();
      try { if (await target.exists()) await target.delete(); } catch (_) {}
      rethrow;
    }
    await sink.close();
  }

  /// Removes only this account's local encrypted database, attachment files,
  /// decrypted cache and device-held encryption keys. Call only after the
  /// server has confirmed account deletion.
  Future<void> purgeLocalAccountData(String userId) async {
    _accountsBeingDeleted.add(userId);
    final activeSync = _activeSyncs[userId];
    if (activeSync != null) { try { await activeSync; } catch (_) {} }
    await JournalDatabase.instance.deleteAccountDatabase(userId);
    final directory = await getApplicationSupportDirectory();
    final safeUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final accountFiles = Directory(p.join(directory.path, 'Connectly Journal', safeUser));
    if (await accountFiles.exists()) await accountFiles.delete(recursive: true);
    final exportedFiles = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'Connectly Documents', safeUser));
    if (await exportedFiles.exists()) await exportedFiles.delete(recursive: true);
    final temporaryExports = Directory(p.join((await getTemporaryDirectory()).path, 'Connectly', safeUser));
    if (await temporaryExports.exists()) await temporaryExports.delete(recursive: true);
    await JournalCrypto.instance.deleteUserKeys(userId);
    if (JournalOfflineIdentity.cachedUserId == userId) await JournalOfflineIdentity.clear();
  }

  Future<List<dynamic>> _cloudSafeDelta(List<dynamic> delta) async {
    final db = await _db;
    final attachments = await db.query('attachments');
    final byPath = <String, String>{};
    for (final row in attachments) {
      final id = row['id'] as String;
      byPath[row['local_path'] as String] = id;
    }
    return delta.map((dynamic op) {
      if (op is Map && op['insert'] is Map && (op['insert'] as Map).containsKey('image')) {
        final image = (op['insert'] as Map)['image']?.toString() ?? '';
        if (image.startsWith('connectly-attachment://')) return op;
        final attachmentId = byPath[image] ?? _attachmentIdFromTempPath(image, attachments);
        if (attachmentId != null) return <String, dynamic>{'insert': <String, dynamic>{'image': 'connectly-attachment://$attachmentId'}};
        if (image.startsWith('/') || image.startsWith('file:')) return <String, dynamic>{'insert': '[Image attachment not available for sync]'};
      }
      return op;
    }).toList();
  }

  String? _attachmentIdFromTempPath(String path, List<Map<String, Object?>> rows) {
    for (final row in rows) {
      final id = row['id'] as String;
      if (path.replaceAll('\\', '/').contains('/$id/')) return id;
    }
    return null;
  }

  Future<List<dynamic>> prepareEditorContent(List<dynamic> content) async {
    final db = await _db;
    final rows = await db.query('attachments');
    final mapped = <dynamic>[];
    for (final op in content) {
      if (op is Map && op['insert'] is Map && (op['insert'] as Map).containsKey('image')) {
        final image = (op['insert'] as Map)['image']?.toString() ?? '';
        String? attachmentId;
        if (image.startsWith('connectly-attachment://')) {
          attachmentId = image.substring('connectly-attachment://'.length);
        } else {
          attachmentId = _attachmentIdFromTempPath(image, rows);
          if (attachmentId == null) { for (final row in rows) { if (row['local_path'] == image) { attachmentId = row['id'] as String; break; } } }
        }
        if (attachmentId != null) {
          final matches = rows.where((row) => row['id'] == attachmentId).toList();
          if (matches.isNotEmpty) {
            final row = await _ensureEncryptedAttachment(db, matches.first);
            final attachment = JournalAttachment.fromMap(row);
            final clear = await JournalCrypto.instance.materializeAttachment(_userId ?? 'offline_guest', attachmentId, attachment.name, File(attachment.localPath));
            mapped.add(<String, dynamic>{'insert': <String, dynamic>{'image': clear.path}});
            continue;
          }
        }
      }
      mapped.add(op);
    }
    return mapped;
  }

  Future<List<dynamic>> normalizeEditorContent(List<dynamic> content) async {
    final db = await _db;
    final rows = await db.query('attachments');
    return content.map((dynamic op) {
      if (op is Map && op['insert'] is Map && (op['insert'] as Map).containsKey('image')) {
        final image = (op['insert'] as Map)['image']?.toString() ?? '';
        if (image.startsWith('connectly-attachment://')) return op;
        final id = _attachmentIdFromTempPath(image, rows);
        if (id != null) return <String, dynamic>{'insert': <String, dynamic>{'image': 'connectly-attachment://$id'}};
      }
      return op;
    }).toList();
  }

  Future<File> openAttachment(JournalAttachment attachment) async {
    final db = await _db;
    final rows = await db.query('attachments', where: 'id = ?', whereArgs: <Object?>[attachment.id], limit: 1);
    if (rows.isEmpty) throw StateError('Journal attachment not found.');
    final row = await _ensureEncryptedAttachment(db, rows.first);
    final current = JournalAttachment.fromMap(row);
    return JournalCrypto.instance.materializeAttachment(_userId ?? 'offline_guest', current.id, current.name, File(current.localPath));
  }

  /// Migrates every previously stored plaintext attachment and image path
  /// before the Journal UI is exposed after an app upgrade.
  Future<void> secureLocalAttachments() async {
    final db = await _db;
    final rows = await db.query('attachments');
    for (final row in rows) { await _ensureEncryptedAttachment(db, row); }
    for (final table in <String>['documents', 'document_versions']) {
      final contentRows = await db.query(table);
      for (final row in contentRows) {
        final raw = row['content'];
        if (raw is! String) continue;
        final delta = jsonDecode(raw) as List<dynamic>;
        final normalized = await normalizeEditorContent(delta);
        if (jsonEncode(normalized) != raw) {
          await db.update(table, <String, Object?>{'content': jsonEncode(normalized)}, where: 'id = ?', whereArgs: <Object?>[row['id']]);
        }
      }
    }
  }

  Future<Map<String, Object?>> _ensureEncryptedAttachment(Database db, Map<String, Object?> row) async {
    final path = row['local_path'] as String;
    final file = File(path);
    if (!await file.exists()) return row;
    final handle = await file.open();
    List<int> header;
    try { header = await handle.read(5); } finally { await handle.close(); }
    if (String.fromCharCodes(header) == 'C4JE1' || String.fromCharCodes(header) == 'C4JE2') return row;
    final id = row['id'] as String;
    final appDir = await getApplicationSupportDirectory();
    final accountFolder = (_userId ?? 'offline_guest').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final encrypted = File(p.join(appDir.path, 'Connectly Journal', accountFolder, 'attachments', id, '${p.basename(path)}.c4enc'));
    await JournalCrypto.instance.encryptAttachment(_userId ?? 'offline_guest', id, file, encrypted.path);
    final updated = <String, Object?>{...row, 'local_path': encrypted.path};
    await db.update('attachments', <String, Object?>{'local_path': encrypted.path}, where: 'id = ?', whereArgs: <Object?>[id]);
    // Best-effort removal of the old plaintext file; flash-media wear levelling
    // means physical erasure cannot be guaranteed by application code.
    try { await file.delete(); } catch (_) {}
    return updated;
  }

  Future<void> _replaceRemoteImageReference(Database db, String attachmentId, String localPath) async {
    for (final table in <String>['documents', 'document_versions']) {
      final rows = await db.query(table);
      for (final row in rows) {
        final content = jsonDecode(row['content'] as String) as List<dynamic>;
        bool changed = false;
        final mapped = content.map((dynamic op) {
          if (op is Map && op['insert'] is Map && (op['insert'] as Map)['image'] == 'connectly-attachment://$attachmentId') {
            changed = true;
            return <String, dynamic>{'insert': <String, dynamic>{'image': 'connectly-attachment://$attachmentId'}};
          }
          return op;
        }).toList();
        if (changed) await db.update(table, <String, Object?>{'content': jsonEncode(mapped)}, where: 'id = ?', whereArgs: <Object?>[row['id']]);
      }
    }
  }

  Future<String> importDocx(File file) async {
    if (await file.length() > 25 * 1024 * 1024) throw const FormatException('DOCX import is limited to 25 MiB.');
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final documentFile = archive.findFile('word/document.xml');
    if (documentFile == null) throw const FormatException('This DOCX file does not contain a Word document body.');
    final xml = XmlDocument.parse(utf8.decode(documentFile.content as List<int>));
    final buffer = StringBuffer();
    for (final paragraph in xml.descendants.whereType<XmlElement>().where((element) => element.name.local == 'p')) {
      final text = paragraph.descendants.whereType<XmlElement>().where((element) => element.name.local == 't').map((element) => element.innerText).join();
      if (text.isNotEmpty) buffer.writeln(text);
    }
    return buffer.toString().trimRight();
  }

  Future<File> exportDocx(String title, String plainText, {String? accountId}) async {
    final escapedTitle = _xmlEscape(title);
    final paragraphs = plainText.split('\n').map((line) => '<w:p><w:r><w:t xml:space="preserve">${_xmlEscape(line)}</w:t></w:r></w:p>').join();
    final archive = Archive();
    void add(String name, String text) { final bytes = utf8.encode(text); archive.addFile(ArchiveFile(name, bytes.length, bytes)); }
    add('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>''');
    add('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>''');
    add('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t>$escapedTitle</w:t></w:r></w:p>$paragraphs<w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr></w:body></w:document>''');
    final bytes = ZipEncoder().encode(archive);
    final dir = await getApplicationDocumentsDirectory();
    final scope = (accountId ?? localAccountScope).replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final out = File(p.join(dir.path, 'Connectly Documents', scope, '${_safeFileName(title)}.docx'));
    await out.parent.create(recursive: true);
    return out.writeAsBytes(bytes, flush: true);
  }

  String _xmlEscape(String value) => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  String _safeFileName(String value) => value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim().isEmpty ? 'document' : value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  String _mimeFor(String path) { final ext = p.extension(path).toLowerCase(); if (ext == '.pdf') return 'application/pdf'; if (ext == '.docx') return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'; if (ext == '.png') return 'image/png'; if (ext == '.jpg' || ext == '.jpeg') return 'image/jpeg'; return 'application/octet-stream'; }
}

class JournalSyncReport {
  const JournalSyncReport({required this.connected, required this.pushed, required this.pulled, required this.conflicts, required this.message});
  final bool connected;
  final int pushed;
  final int pulled;
  final int conflicts;
  final String message;
}
