import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class PreparedFeedVideo {
  const PreparedFeedVideo({
    this.thumbnailBytes,
    this.width,
    this.height,
    this.durationMs,
  });

  final Uint8List? thumbnailBytes;
  final int? width;
  final int? height;
  final int? durationMs;
}

/// Extracts a small poster frame and reliable stream metadata locally.
/// Original video bytes are preserved; server-side adaptive renditions are
/// produced by the optional Cloudflare Stream worker, never by re-encoding on
/// the UI thread.
class FeedVideoProcessor {
  const FeedVideoProcessor();

  Future<PreparedFeedVideo> prepare(PlatformFile file) async {
    final Uint8List? bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw ArgumentError('The selected video could not be read. Please choose it again.');
    }

    final Directory temp = await getTemporaryDirectory();
    final String id = const Uuid().v4();
    final String extension = (file.extension ?? 'mp4').toLowerCase();
    final File input = File(p.join(temp.path, 'connectly_feed_$id.$extension'));
    final File poster = File(p.join(temp.path, 'connectly_feed_$id.jpg'));

    try {
      await input.writeAsBytes(bytes, flush: true);
      int? width;
      int? height;
      int? durationMs;

      try {
        final probe = await FFprobeKit.getMediaInformation(input.path);
        final info = probe.getMediaInformation();
        final Map<String, dynamic> properties =
            Map<String, dynamic>.from(
          info?.getAllProperties() ?? <String, dynamic>{},
        );
        final List<dynamic> streams = properties['streams'] as List<dynamic>? ?? const <dynamic>[];
        final Iterable<Map<dynamic, dynamic>> videoStreams = streams
            .whereType<Map<dynamic, dynamic>>()
            .where((Map<dynamic, dynamic> stream) => stream['codec_type'] == 'video');
        final Map<dynamic, dynamic>? videoStream = videoStreams.isEmpty ? null : videoStreams.first;
        width = (videoStream?['width'] as num?)?.toInt();
        height = (videoStream?['height'] as num?)?.toInt();
        final double? seconds = double.tryParse(info?.getDuration() ?? '');
        if (seconds != null && seconds.isFinite && seconds > 0) {
          durationMs = (seconds * 1000).round();
        }
      } catch (_) {
        // Metadata extraction is best effort; do not reject a valid upload.
      }

      bool generated = false;
      for (final bool seekOneSecond in <bool>[true, false]) {
        final List<String> arguments = <String>[
          '-y',
          if (seekOneSecond) ...<String>['-ss', '1'],
          '-i', input.path,
          '-frames:v', '1',
          '-vf', 'scale=960:960:force_original_aspect_ratio=decrease',
          '-q:v', '4',
          poster.path,
        ];
        try {
          final session = await FFmpegKit.executeWithArguments(arguments);
          final code = await session.getReturnCode();
          if (ReturnCode.isSuccess(code) && await poster.exists() && await poster.length() > 0) {
            generated = true;
            break;
          }
        } catch (_) {
          // Try the first frame if seeking failed (for very short clips).
        }
      }

      return PreparedFeedVideo(
        thumbnailBytes: generated ? await poster.readAsBytes() : null,
        width: width,
        height: height,
        durationMs: durationMs,
      );
    } finally {
      if (await input.exists()) await input.delete();
      if (await poster.exists()) await poster.delete();
    }
  }

}
