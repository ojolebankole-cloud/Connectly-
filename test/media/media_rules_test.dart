import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/media/domain/media_rules.dart';

void main() {
  group('MediaRules', () {
    test('classifies supported media and document formats', () {
      expect(MediaRules.kind('photo.webp'), 'image');
      expect(MediaRules.kind('clip.mov'), 'video');
      expect(MediaRules.kind('voice.ogg'), 'audio');
      expect(MediaRules.kind('report.pdf'), 'document');
      expect(MediaRules.allowed('archive.zip'), isFalse);
    });
    test('maps MIME types safely', () {
      expect(MediaRules.mime('voice.mp3'), 'audio/mpeg');
      expect(MediaRules.mime('report.pdf'), 'application/pdf');
      expect(MediaRules.mime('unknown.bin'), 'application/octet-stream');
    });
    test('formats file sizes', () {
      expect(MediaRules.formatBytes(512), '512 B');
      expect(MediaRules.formatBytes(2048), '2.0 KB');
    });
  });
}
