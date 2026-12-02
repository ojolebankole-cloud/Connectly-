import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/camera/domain/camera_rules.dart';

void main() {
  group('CameraRules', () {
    test('exposes the supported creative filter presets', () {
      expect(CameraRules.filters.first, 'Original');
      expect(CameraRules.filters, containsAll(<String>['Warm', 'Cool', 'Mono', 'Vintage', 'Dream', 'Vivid', 'Fade']));
    });

    test('recognizes supported captured image and video formats', () {
      expect(CameraRules.isSupportedMedia('/tmp/photo.JPG'), isTrue);
      expect(CameraRules.isSupportedMedia('/tmp/clip.mp4'), isTrue);
      expect(CameraRules.isSupportedMedia('/tmp/unknown.exe'), isFalse);
    });

    test('normalizes unsupported file extensions to safe defaults', () {
      expect(CameraRules.safeFileExtension('/tmp/photo.heic', video: false), 'jpg');
      expect(CameraRules.safeFileExtension('/tmp/clip.avi', video: true), 'mp4');
      expect(CameraRules.safeFileExtension('/tmp/clip.mov', video: true), 'mov');
    });

    test('limits a single recording session to two minutes', () {
      expect(CameraRules.maxVideoSeconds, 120);
    });
  });
}
