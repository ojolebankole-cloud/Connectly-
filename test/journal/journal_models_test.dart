import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/journal/domain/journal_models.dart';

void main() {
  group('JournalDocument', () {
    test('round trips its local SQLite map representation', () {
      final now = DateTime.utc(2026, 11, 30, 12);
      final document = JournalDocument(
        id: 'b2b1e8f0-6c74-4c51-9a9b-0dca88b7b7c2',
        title: 'My journal',
        content: <dynamic>[
          <String, dynamic>{'insert': 'Hello Connectly'},
          <String, dynamic>{'insert': '\n', 'attributes': <String, dynamic>{'header': 1}},
        ],
        createdAt: now,
        updatedAt: now,
        isPinned: true,
        syncStatus: 'pending',
        conflictOfId: 'original-document-id',
      );
      final restored = JournalDocument.fromMap(document.toMap());
      expect(restored.id, document.id);
      expect(restored.title, document.title);
      expect(restored.plainText, 'Hello Connectly\n');
      expect(restored.isPinned, isTrue);
      expect(restored.syncStatus, 'pending');
      expect(restored.conflictOfId, 'original-document-id');
      expect(restored.isConflictCopy, isTrue);
    });

    test('reads a remote Quill delta and tombstone state', () {
      final document = JournalDocument.fromRemote(<String, dynamic>{
        'id': 'a1',
        'title': 'Cloud note',
        'content_delta': <dynamic>[<String, dynamic>{'insert': 'Synced\n'}],
        'created_at': '2026-11-30T10:00:00Z',
        'updated_at': '2026-11-30T11:00:00Z',
        'deleted_at': '2026-11-30T11:30:00Z',
        'revision': 3,
        'conflict_of_id': 'original-id',
      });
      expect(document.plainText, 'Synced\n');
      expect(document.isDeleted, isTrue);
      expect(document.syncStatus, 'synced');
      expect(document.revision, 3);
      expect(document.conflictOfId, 'original-id');
      expect(document.isConflictCopy, isTrue);
    });

    test('includes structured table content in searchable plain text', () {
      final document = JournalDocument(
        id: 'table-doc', title: 'Table',
        content: <dynamic>[
          <String, dynamic>{'insert': <String, dynamic>{'connectlyTable': '{\"version\":1,\"rows\":[[\"Name\",\"Role\"],[\"Ada\",\"Engineer\"]]}'}},
        ],
        createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026),
      );
      expect(document.plainText, 'Name\tRole\nAda\tEngineer');
    });
  });
}
