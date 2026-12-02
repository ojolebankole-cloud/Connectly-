import 'dart:convert';

class JournalDocument {
  const JournalDocument({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    this.folderId,
    this.isPinned = false,
    this.isDeleted = false,
    this.syncStatus = 'local',
    this.serverUpdatedAt,
    this.revision = 1,
    this.conflictOfId,
  });

  final String id;
  final String title;
  final List<dynamic> content;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? folderId;
  final bool isPinned;
  final bool isDeleted;
  final String syncStatus;
  final DateTime? serverUpdatedAt;
  final int revision;
  final String? conflictOfId;
  bool get isConflictCopy => conflictOfId != null || title.contains('(cloud conflict copy)');

  String get plainText => content.map((dynamic op) {
    if (op is Map && op['insert'] is String) return op['insert'] as String;
    if (op is Map && op['insert'] is Map && (op['insert'] as Map).containsKey('image')) return '[Image]';
    if (op is Map && op['insert'] is Map && (op['insert'] as Map).containsKey('connectlyTable')) {
      try {
        final raw = (op['insert'] as Map)['connectlyTable'];
        final parsed = jsonDecode(raw.toString()) as Map<String, dynamic>;
        final rows = parsed['rows'] as List<dynamic>? ?? const <dynamic>[];
        return rows.map((row) => (row as List<dynamic>).join('\t')).join('\n');
      } catch (_) { return '[Table]'; }
    }
    return '';
  }).join();

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id, 'title': title, 'content': jsonEncode(content),
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(), 'folder_id': folderId,
    'is_pinned': isPinned ? 1 : 0, 'is_deleted': isDeleted ? 1 : 0,
    'sync_status': syncStatus, 'server_updated_at': serverUpdatedAt?.toUtc().toIso8601String(),
    'revision': revision, 'conflict_of_id': conflictOfId,
  };

  factory JournalDocument.fromMap(Map<String, dynamic> map) => JournalDocument(
    id: map['id'] as String,
    title: map['title'] as String? ?? 'Untitled',
    content: (jsonDecode(map['content'] as String? ?? '[{"insert":"\\n"}]') as List<dynamic>),
    createdAt: DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    folderId: map['folder_id'] as String?,
    isPinned: (map['is_pinned'] as num? ?? 0) == 1,
    isDeleted: (map['is_deleted'] as num? ?? 0) == 1,
    syncStatus: map['sync_status'] as String? ?? 'local',
    serverUpdatedAt: DateTime.tryParse(map['server_updated_at'] as String? ?? '')?.toLocal(),
    revision: (map['revision'] as num? ?? 1).toInt(),
    conflictOfId: map['conflict_of_id'] as String?,
  );

  factory JournalDocument.fromRemote(Map<String, dynamic> map) {
    final remoteText = map['plain_text']?.toString() ?? '';
    return JournalDocument(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Untitled',
      content: map['content_delta'] is List ? map['content_delta'] as List<dynamic> : <dynamic>[
        <String, dynamic>{'insert': '$remoteText\n'}
      ],
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      folderId: map['folder_id'] as String?,
      isPinned: map['is_pinned'] as bool? ?? false,
      isDeleted: map['deleted_at'] != null,
      syncStatus: 'synced',
      serverUpdatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal(),
      revision: (map['revision'] as num? ?? 1).toInt(),
    conflictOfId: map['conflict_of_id'] as String?,
    );
  }

}

class JournalFolder {
  const JournalFolder({required this.id, required this.name, this.parentId, this.updatedAt});
  final String id;
  final String name;
  final String? parentId;
  final DateTime? updatedAt;

  Map<String, dynamic> toMap() => <String, dynamic>{'id': id, 'name': name, 'parent_id': parentId, 'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String()};
  factory JournalFolder.fromMap(Map<String, dynamic> map) => JournalFolder(id: map['id'] as String, name: map['name'] as String, parentId: map['parent_id'] as String?, updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''));
}

class JournalAttachment {
  const JournalAttachment({required this.id, required this.documentId, required this.name, required this.localPath, required this.mimeType, required this.sizeBytes, this.storagePath, this.syncStatus = 'local'});
  final String id;
  final String documentId;
  final String name;
  final String localPath;
  final String mimeType;
  final int sizeBytes;
  final String? storagePath;
  final String syncStatus;
  Map<String, dynamic> toMap() => <String, dynamic>{'id': id, 'document_id': documentId, 'name': name, 'local_path': localPath, 'mime_type': mimeType, 'size_bytes': sizeBytes, 'storage_path': storagePath, 'sync_status': syncStatus};
  factory JournalAttachment.fromMap(Map<String, dynamic> map) => JournalAttachment(id: map['id'] as String, documentId: map['document_id'] as String, name: map['name'] as String, localPath: map['local_path'] as String, mimeType: map['mime_type'] as String, sizeBytes: (map['size_bytes'] as num).toInt(), storagePath: map['storage_path'] as String?, syncStatus: map['sync_status'] as String? ?? 'local');
}
