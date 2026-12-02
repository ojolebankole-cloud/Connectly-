import 'package:connectly/features/video_studio/domain/video_studio_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Video Studio project model', () {
    test('round trips a project and its edit decisions', () {
      final project = VideoStudioProject(
        id: 'project-1',
        title: 'Travel edit',
        clips: <StudioClip>[
          StudioClip(id: 'clip-1', path: '/media/one.mp4', name: 'one.mp4', duration: 12, trimStart: 1, trimEnd: 10, speed: 1.5, transitionAfter: 'fade'),
        ],
        overlays: <StudioOverlay>[
          StudioOverlay(id: 'overlay-1', kind: 'text', value: 'Hello Connectly', start: 1, end: 4, x: .3, y: .7),
          StudioOverlay(id: 'drawing-1', kind: 'drawing', value: '[{\"points\":[[0.1,0.2],[0.8,0.9]],\"color\":4294901760,\"width\":8}]', brushSize: 8, brushTool: 'pen'),
        ],
        subtitles: <StudioSubtitle>[
          StudioSubtitle(text: 'A subtitle', start: 2, end: 3.5),
        ],
        outputResolution: '1080x1920',
        outputFps: 30,
      );
      final restored = VideoStudioProject.fromJson(project.toJson());
      expect(restored.title, 'Travel edit');
      expect(restored.clips.single.trimStart, 1);
      expect(restored.clips.single.speed, 1.5);
      expect(restored.overlays.first.value, 'Hello Connectly');
      expect(restored.overlays.last.brushSize, 8);
      expect(restored.overlays.last.brushTool, 'pen');
      expect(restored.subtitles.single.end, 3.5);
    });

    test('calculates speed-adjusted duration and transition overlap', () {
      final project = VideoStudioProject(id: 'p', title: 'Test', clips: <StudioClip>[
        StudioClip(id: 'a', path: 'a.mp4', name: 'a', duration: 10, speed: 2, transitionAfter: 'fade'),
        StudioClip(id: 'b', path: 'b.mp4', name: 'b', duration: 8, speed: 1),
      ]);
      expect(project.duration, closeTo(12.5, .001));
    });

    test('splits at the exact source timestamp and preserves edit settings', () {
      final left = StudioClip(id: 'left', path: '/clip.mp4', name: 'clip',
        duration: 20, trimStart: 2, trimEnd: 18, speed: 1.5,
        rotation: 90, crop: '16:9', filter: 'Vintage', volume: .4,
        transitionAfter: 'fade');
      final right = left.splitAt(9.375, newId: 'right');
      expect(left.trimEnd, 9.375);
      expect(right.trimStart, 9.375);
      expect(right.sourceEnd, 18);
      expect(right.speed, 1.5);
      expect(right.rotation, 90);
      expect(right.crop, '16:9');
      expect(right.filter, 'Vintage');
      expect(right.volume, .4);
      expect(right.transitionAfter, 'fade');
      expect(() => left.splitAt(9.375, newId: 'third'), throwsRangeError);
    });

    test('calculates clip start positions across transition overlaps', () {
      final project = VideoStudioProject(id: 'p', title: 'Timeline', clips: <StudioClip>[
        StudioClip(id: 'a', path: 'a.mp4', name: 'a', duration: 10, transitionAfter: 'fade'),
        StudioClip(id: 'b', path: 'b.mp4', name: 'b', duration: 8),
      ]);
      expect(project.clipTimelineStart(0), 0);
      expect(project.clipTimelineStart(1), closeTo(9.5, .001));
    });

    test('keeps trimmed ranges bounded by source duration', () {
      final clip = StudioClip(id: 'a', path: 'a.mp4', name: 'a', duration: 10, trimStart: 2, trimEnd: 7, speed: .5);
      expect(clip.sourceDuration, 5);
      expect(clip.outputDuration, 10);
    });
  });
}
