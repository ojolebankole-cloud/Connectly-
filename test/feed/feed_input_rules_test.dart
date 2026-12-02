import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/feed/domain/feed_input_rules.dart';

void main() {
  group('FeedInputRules.validatePost', () {
    test('accepts a text-only post', () {
      expect(FeedInputRules.validatePost(body: 'Hello Connectly', extensions: <String>[]), isNull);
    });
    test('accepts a multiple-image post', () {
      expect(FeedInputRules.validatePost(body: '', extensions: <String>['jpg', 'png', 'webp']), isNull);
    });
    test('accepts a single video post', () {
      expect(FeedInputRules.validatePost(body: 'A short clip', extensions: <String>['mp4']), isNull);
    });
    test('rejects an empty post', () {
      expect(FeedInputRules.validatePost(body: '  ', extensions: <String>[]), isNotNull);
    });
    test('rejects mixed image and video attachments', () {
      expect(FeedInputRules.validatePost(body: '', extensions: <String>['jpg', 'mp4']), isNotNull);
    });
    test('rejects unsupported files and more than ten attachments', () {
      expect(FeedInputRules.validatePost(body: '', extensions: <String>['pdf']), isNotNull);
      expect(FeedInputRules.validatePost(body: '', extensions: List<String>.filled(11, 'jpg')), isNotNull);
    });
  });

  group('FeedInputRules.validateComment', () {
    test('trims and accepts non-empty comments', () {
      expect(FeedInputRules.validateComment('  Nice post  '), isNull);
    });
    test('rejects blank and oversized comments', () {
      expect(FeedInputRules.validateComment('   '), isNotNull);
      expect(FeedInputRules.validateComment(List<String>.filled(2001, 'x').join()), isNotNull);
    });
  });
}
