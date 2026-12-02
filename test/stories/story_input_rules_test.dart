import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/stories/domain/story_input_rules.dart';

void main() {
  group('StoryInputRules', () {
    test('accepts supported photo and video formats under the limit', () {
      expect(StoryInputRules.validateMedia(extension: 'jpg', size: 1024, isVideo: false), isNull);
      expect(StoryInputRules.validateMedia(extension: 'WEBP', size: 1024, isVideo: false), isNull);
      expect(StoryInputRules.validateMedia(extension: 'mp4', size: 1024, isVideo: true), isNull);
      expect(StoryInputRules.validateMedia(extension: 'mov', size: 1024, isVideo: true), isNull);
    });
    test('rejects empty, oversized and unsupported files', () {
      expect(StoryInputRules.validateMedia(extension: 'jpg', size: 0, isVideo: false), isNotNull);
      expect(StoryInputRules.validateMedia(extension: 'jpg', size: StoryInputRules.maximumMediaBytes + 1, isVideo: false), isNotNull);
      expect(StoryInputRules.validateMedia(extension: 'pdf', size: 1024, isVideo: false), isNotNull);
      expect(StoryInputRules.validateMedia(extension: 'avi', size: 1024, isVideo: true), isNotNull);
    });
    test('limits captions to 500 characters', () {
      expect(StoryInputRules.validateCaption('  hello  '), isNull);
      expect(StoryInputRules.validateCaption(List<String>.filled(501, 'x').join()), isNotNull);
    });
  });
}
