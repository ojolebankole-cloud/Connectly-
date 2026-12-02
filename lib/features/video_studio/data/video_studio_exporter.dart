import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../domain/video_studio_models.dart';
import 'video_studio_repository.dart';

class VideoStudioExporter {
  VideoStudioExporter(this.repository);
  final VideoStudioRepository repository;
  int? _activeSessionId;
  bool get isExporting => _activeSessionId != null;

  Future<void> cancel() async {
    final id = _activeSessionId;
    if (id != null) await FFmpegKit.cancel(id);
  }

  /// Builds a small H.264 preview proxy when the platform video_player
  /// cannot decode an imported container/codec. The source asset is untouched.
  Future<String> createPreviewProxy(String projectId, String source) async {
    final output = await repository.createPreviewProxyPath(projectId, source);
    if (await File(output).exists() && (await File(output).length()) > 0) return output;
    final session = await FFmpegKit.executeWithArguments(<String>[
      '-y', '-hide_banner', '-loglevel', 'error', '-i', source,
      '-map', '0:v:0', '-an', '-vf', 'scale=960:540:force_original_aspect_ratio=decrease:force_divisible_by=2',
      '-c:v', 'libopenh264', '-b:v', '1200k', '-pix_fmt', 'yuv420p',
      '-fps_mode', 'passthrough', '-movflags', '+faststart', output,
    ]);
    final code = await session.getReturnCode();
    if (!ReturnCode.isSuccess(code) || !await File(output).exists()) {
      if (await File(output).exists()) await File(output).delete();
      throw Exception('This source could not be decoded for preview: ${(await session.getOutput()) ?? 'No compatible decoder was available.'}');
    }
    return output;
  }

  Future<String> extractAudio(String source, String destination) async {
    final session = await FFmpegKit.executeWithArguments(<String>[
      '-y', '-i', source, '-vn', '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', destination,
    ]);
    final code = await session.getReturnCode();
    if (!ReturnCode.isSuccess(code)) {
      throw Exception('Audio extraction failed: ${(await session.getOutput()) ?? 'Unsupported or missing audio stream.'}');
    }
    return destination;
  }

  Future<String> export(VideoStudioProject project, {
    required ValueChanged<double> onProgress,
    required ValueChanged<String> onStage,
  }) async {
    if (project.clips.isEmpty) throw Exception('Import at least one video clip.');
    if (isExporting) throw Exception('An export is already running.');
    for (final clip in project.clips) {
      if (!await File(clip.path).exists()) throw Exception('Missing source media: ${clip.name}');
      if (clip.duration <= 0 || clip.sourceDuration <= 0) throw Exception('Could not read the duration of ${clip.name}. Re-import this clip.');
    }
    final output = await repository.createExportPath(project.id);
    final widthHeight = project.outputResolution.split('x');
    var width = int.tryParse(widthHeight.first) ?? 1080;
    var height = int.tryParse(widthHeight.last) ?? 1920;
    // H.264 4:2:0 encoders require even dimensions. Clamp extreme presets to
    // a practical mobile/desktop delivery envelope while preserving aspect.
    width = width.clamp(144, 3840).toInt();
    height = height.clamp(144, 3840).toInt();
    if (width.isOdd) width--;
    if (height.isOdd) height--;
    final outputFps = const <int>{24, 25, 30, 60}.contains(project.outputFps)
        ? project.outputFps
        : 30;
    final totalDuration = project.duration;
    if (totalDuration <= 0) throw Exception('The timeline has no usable duration.');

    onStage('Preparing timeline');
    final args = <String>['-y', '-hide_banner', '-loglevel', 'warning'];
    for (final clip in project.clips) {
      args.addAll(<String>['-ss', clip.trimStart.toStringAsFixed(3), '-t', clip.sourceDuration.toStringAsFixed(3), '-i', clip.path]);
    }
    final clipInputCount = project.clips.length;
    final silenceInputs = <int?>[];
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      if (clip.hasAudio) {
        silenceInputs.add(null);
      } else {
        final index = clipInputCount + silenceInputs.where((e) => e != null).length;
        args.addAll(<String>['-f', 'lavfi', '-t', clip.sourceDuration.toStringAsFixed(3), '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000']);
        silenceInputs.add(index);
      }
    }
    int? musicInput;
    if (project.musicPath != null && await File(project.musicPath!).exists()) {
      musicInput = clipInputCount + silenceInputs.where((e) => e != null).length;
      args.addAll(<String>['-stream_loop', '-1', '-i', project.musicPath!]);
    }
    int? voiceInput;
    if (project.voiceoverPath != null && await File(project.voiceoverPath!).exists()) {
      voiceInput = clipInputCount + silenceInputs.where((e) => e != null).length + (musicInput == null ? 0 : 1);
      args.addAll(<String>['-i', project.voiceoverPath!]);
    }

    onStage('Rendering text, stickers and subtitles');
    final overlayFiles = <File>[];
    for (final overlay in project.overlays) {
      overlayFiles.add(await _renderOverlay(project.id, overlay, width, height));
    }
    final overlayInputStart = clipInputCount + silenceInputs.where((e) => e != null).length + (musicInput == null ? 0 : 1) + (voiceInput == null ? 0 : 1);
    for (final file in overlayFiles) {
      args.addAll(<String>['-loop', '1', '-i', file.path]);
    }

    final graph = <String>[];
    final videoLabels = <String>[];
    final audioLabels = <String>[];
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      final speed = clip.speed.clamp(.25, 4.0).toDouble();
      final clipCrop = _clipCropFilters(clip.crop, width, height);
      final filters = <String>[
        'setpts=PTS-STARTPTS',
        'setpts=PTS/${speed.toStringAsFixed(3)}',
        if (clip.rotation == 90) 'transpose=1',
        if (clip.rotation == 180) 'hflip,vflip',
        if (clip.rotation == 270) 'transpose=2',
        ...clipCrop,
        'setsar=1', 'settb=AVTB', 'fps=$outputFps',
        'eq=brightness=${(clip.brightness + _filterBrightness(clip.filter)).toStringAsFixed(3)}:contrast=${(clip.contrast * _filterContrast(clip.filter)).toStringAsFixed(3)}:saturation=${(clip.saturation * _filterSaturation(clip.filter)).toStringAsFixed(3)}',
        'format=yuv420p',
      ];
      graph.add('[$i:v:0]${filters.join(',')}[v$i]');
      videoLabels.add('[v$i]');

      final audioIndex = silenceInputs[i] ?? i;
      final audioInput = '[$audioIndex:a:0]';
      graph.add('$audioInput' + 'atrim=duration=${clip.sourceDuration.toStringAsFixed(3)},asetpts=PTS-STARTPTS,${_atempo(speed)},volume=${clip.volume.clamp(0,2).toStringAsFixed(2)},apad=whole_dur=${clip.outputDuration.toStringAsFixed(3)}[a$i]');
      audioLabels.add('[a$i]');
    }

    var assembledVideo = videoLabels.first;
    var assembledDuration = project.clips.first.outputDuration;
    for (var i = 1; i < videoLabels.length; i++) {
      final previousClip = project.clips[i - 1];
      final transition = previousClip.transitionAfter;
      final duration = (transition == 'cut' ? .01 : math.min(.5, math.min(project.clips[i - 1].outputDuration, project.clips[i].outputDuration) / 2)).toDouble();
      final offset = math.max(0, assembledDuration - duration);
      final label = 'vx$i';
      graph.add('$assembledVideo${videoLabels[i]}xfade=transition=${_transitionName(transition)}:duration=${duration.toStringAsFixed(3)}:offset=${offset.toStringAsFixed(3)}[$label]');
      assembledVideo = '[$label]';
      assembledDuration += project.clips[i].outputDuration - duration;
    }

    var assembledAudio = audioLabels.first;
    for (var i = 1; i < audioLabels.length; i++) {
      final transition = project.clips[i - 1].transitionAfter;
      final duration = (transition == 'cut' ? .01 : math.min(.5, math.min(project.clips[i - 1].outputDuration, project.clips[i].outputDuration) / 2)).toDouble();
      final label = 'ax$i';
      graph.add('$assembledAudio${audioLabels[i]}acrossfade=d=${duration.toStringAsFixed(3)}:c1=tri:c2=tri[$label]');
      assembledAudio = '[$label]';
    }

    if (musicInput != null) {
      graph.add('[$musicInput:a:0]atrim=duration=${totalDuration.toStringAsFixed(3)},asetpts=PTS-STARTPTS,volume=${project.musicVolume.clamp(0,2).toStringAsFixed(2)}[music]');
    }
    if (voiceInput != null) {
      graph.add('[$voiceInput:a:0]atrim=duration=${totalDuration.toStringAsFixed(3)},asetpts=PTS-STARTPTS,volume=${project.voiceoverVolume.clamp(0,2).toStringAsFixed(2)}[voice]');
    }
    final mixInputs = <String>[assembledAudio, if (musicInput != null) '[music]', if (voiceInput != null) '[voice]'];
    if (mixInputs.length > 1) {
      graph.add('${mixInputs.join()}amix=inputs=${mixInputs.length}:duration=longest:dropout_transition=2,alimiter=limit=0.95[audioout]');
    } else {
      graph.add('$assembledAudio' + 'anull[audioout]');
    }

    var finalVideo = assembledVideo;
    for (var i = 0; i < overlayFiles.length; i++) {
      final overlay = project.overlays[i];
      final inputIndex = overlayInputStart + i;
      final overlayLabel = 'ov$i';
      if (overlay.animation == 'fade') {
        graph.add('[$inputIndex:v:0]format=rgba,fade=t=in:st=0:d=0.35:alpha=1[$overlayLabel]');
      } else {
        graph.add('[$inputIndex:v:0]format=rgba[$overlayLabel]');
      }
      final next = 'vo$i';
      graph.add('$finalVideo[$overlayLabel]overlay=0:0:enable=\'between(t,${overlay.start.toStringAsFixed(3)},${overlay.end.toStringAsFixed(3)})\'[$next]');
      finalVideo = '[$next]';
    }

    File? subtitleFile;
    if (project.subtitles.isNotEmpty) {
      subtitleFile = await _writeSubtitles(project);
      final escaped = subtitleFile.path.replaceAll('\\', '/').replaceAll(':', r'\:').replaceAll("'", r"\'");
      graph.add('$finalVideo' + 'subtitles=filename=\'$escaped\':force_style=\'FontName=Arial,FontSize=22,Outline=2,Shadow=1,Alignment=2\'[vout]');
      finalVideo = '[vout]';
    } else {
      graph.add('$finalVideo' + 'null[vout]');
      finalVideo = '[vout]';
    }

    args.addAll(<String>[
      '-filter_complex', graph.join(';'), '-map', finalVideo, '-map', '[audioout]',
      '-c:v', 'libopenh264', '-b:v', _videoBitrate(project.outputQuality, width, height, outputFps),
      '-maxrate', _videoBitrate(project.outputQuality, width, height, outputFps), '-bufsize', '4M',
      '-profile:v', 'baseline', '-level:v', _h264Level(width, height, outputFps), '-tag:v', 'avc1',
      '-pix_fmt', 'yuv420p', '-r', '$outputFps', '-threads', '0',
      '-c:a', 'aac', '-b:a', '192k', '-ar', '48000', '-ac', '2',
      '-max_muxing_queue_size', '2048', '-avoid_negative_ts', 'make_zero',
      '-movflags', '+faststart', '-shortest', output,
    ]);

    onStage('Encoding video');
    final encoderCandidates = <String>[
      if (defaultTargetPlatform == TargetPlatform.android) 'h264_mediacodec',
      if (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS) 'h264_videotoolbox',
      if (defaultTargetPlatform == TargetPlatform.windows) 'h264_mf',
      'libopenh264',
    ];
    String? failure;
    var succeeded = false;
    var cancelled = false;
    final encoderIndex = args.indexOf('-c:v') + 1;
    for (final encoder in encoderCandidates) {
      final completed = Completer<void>();
      failure = null;
      if (encoderIndex >= 0) args[encoderIndex] = encoder;
      final session = await FFmpegKit.executeWithArgumentsAsync(
        List<String>.from(args),
        (session) async {
          final code = await session.getReturnCode();
          _activeSessionId = null;
          if (ReturnCode.isSuccess(code)) {
            succeeded = true;
            onProgress(1);
          } else if (ReturnCode.isCancel(code)) {
            cancelled = true;
            failure = 'Export cancelled by the user.';
          } else {
            failure = await session.getOutput() ?? 'FFmpeg export failed.';
          }
          if (!completed.isCompleted) completed.complete();
        },
        null,
        (statistics) {
          final seconds = statistics.getTime() / 1000;
          onProgress((seconds / totalDuration).clamp(0, .99).toDouble());
        },
      );
      _activeSessionId = completed.isCompleted ? null : session.getSessionId();
      await completed.future;
      if (succeeded || cancelled) break;
      // A hardware encoder can fail for reasons beyond a missing encoder name:
      // pixel-format negotiation, driver reset, resolution caps or device busy.
      // Retry once with the bundled software H.264 encoder for any non-cancel
      // hardware failure. Do not mask a failure of the final software attempt.
      final canFallback = encoder != 'libopenh264' && encoderCandidates.contains('libopenh264');
      if (!canFallback || encoder == encoderCandidates.last) break;
      onStage('Hardware encoder unavailable; switching to software encoding');
      onProgress(0);
      final partial = File(output);
      if (await partial.exists()) await partial.delete();
    }
    if (!succeeded) {
      final file = File(output);
      if (await file.exists()) await file.delete();
      throw Exception(failure ?? 'FFmpeg export failed. Check source codecs and available encoders.');
    }
    if (!await File(output).exists()) throw Exception('Encoder finished without creating an output file.');
    onStage('Saving final video');
    await repository.saveProject(project);
    return output;
  }

  List<String> _clipCropFilters(String crop, int width, int height) {
    if (crop == 'Original') {
      return <String>[
        'scale=$width:$height:force_original_aspect_ratio=decrease',
        'pad=$width:$height:(ow-iw)/2:(oh-ih)/2',
      ];
    }
    final ratio = switch (crop) { '1:1' => 1.0, '16:9' => 16 / 9, _ => 9 / 16 };
    var cropWidth = width;
    var cropHeight = (width / ratio).round();
    if (cropHeight > height) { cropHeight = height; cropWidth = (height * ratio).round(); }
    cropWidth = cropWidth.isEven ? cropWidth : cropWidth - 1;
    cropHeight = cropHeight.isEven ? cropHeight : cropHeight - 1;
    return <String>[
      'scale=$cropWidth:$cropHeight:force_original_aspect_ratio=increase',
      'crop=$cropWidth:$cropHeight',
      'scale=$width:$height:force_original_aspect_ratio=decrease',
      'pad=$width:$height:(ow-iw)/2:(oh-ih)/2',
    ];
  }

  String _h264Level(int width, int height, int fps) {
    final pixels = width * height;
    if (pixels >= 3840 * 2160 || fps > 30 && pixels >= 2560 * 1440) return '5.2';
    if (pixels >= 2560 * 1440 || fps > 30) return '5.1';
    return '4.1';
  }

  String _videoBitrate(String quality, int width, int height, int fps) {
    final pixels = width * height;
    final base = switch (quality) { 'standard' => 0.055, 'ultra' => 0.15, _ => 0.095 };
    final bits = (pixels * fps * base).round().clamp(900000, 24000000);
    return '${(bits / 1000).round()}k';
  }
  String _transitionName(String value) => switch (value) {
    'fade' => 'fade', 'wipe' => 'wipeleft', 'slide' => 'slideright', 'circle' => 'circleopen', _ => 'fade',
  };
  double _filterBrightness(String value) => switch (value) {
    'Bright' => .08, 'Moody' => -.08, 'Warm' => .025, 'Cool' => -.015, _ => 0.0,
  };
  double _filterContrast(String value) => switch (value) {
    'Vintage' => .88, 'Cinematic' => 1.15, 'Vivid' => 1.12, _ => 1.0,
  };
  double _filterSaturation(String value) => switch (value) {
    'Mono' => 0.0, 'Vintage' => .72, 'Warm' => 1.08, 'Cool' => 1.05, 'Vivid' => 1.35, _ => 1.0,
  };
  String _atempo(double speed) {
    var remaining = speed;
    final filters = <String>[];
    while (remaining > 2) { filters.add('atempo=2'); remaining /= 2; }
    while (remaining < .5) { filters.add('atempo=0.5'); remaining /= .5; }
    filters.add('atempo=${remaining.toStringAsFixed(3)}');
    return filters.join(',');
  }

  Future<File> _renderOverlay(String projectId, StudioOverlay overlay, int width, int height) async {
    final dir = await repository.projectDirectory(projectId);
    final overlaysDir = Directory(p.join(dir.path, 'rendered_overlays'));
    await overlaysDir.create(recursive: true);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (overlay.kind == 'drawing') {
      try {
        final decoded = jsonDecode(overlay.value);
        final strokes = <Map<String, dynamic>>[];
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          strokes.addAll(decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
        } else if (decoded is List) {
          strokes.add(<String, dynamic>{'points': decoded, 'color': overlay.color, 'width': overlay.brushSize});
        }
        for (final stroke in strokes) {
          final points = (stroke['points'] as List<dynamic>? ?? const <dynamic>[]).whereType<List<dynamic>>().toList();
          if (points.length < 2) continue;
          final path = Path();
          for (var i = 0; i < points.length; i++) {
            final point = points[i];
            if (point.length < 2) continue;
            final offset = Offset((point[0] as num).toDouble() * width, (point[1] as num).toDouble() * height);
            if (i == 0) { path.moveTo(offset.dx, offset.dy); } else { path.lineTo(offset.dx, offset.dy); }
          }
          final strokeColor = Color((stroke['color'] as num?)?.toInt() ?? overlay.color);
          final strokeWidth = (stroke['width'] as num?)?.toDouble() ?? overlay.brushSize;
          canvas.drawPath(path, Paint()..color = strokeColor..strokeWidth = strokeWidth.clamp(1, 80).toDouble()..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke);
        }
      } catch (_) {
        // Keep export alive for legacy/corrupt drawing payloads; the project
        // remains editable and the remaining overlays still render.
      }
    } else {
      final text = TextPainter(
        text: TextSpan(text: overlay.value, style: TextStyle(
          color: Color(overlay.color), fontSize: overlay.fontSize,
          fontWeight: FontWeight.w800, shadows: const <Shadow>[Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(1, 2))],
        )), textDirection: TextDirection.ltr, textAlign: TextAlign.center,
      )..layout(maxWidth: width * .86);
      final dx = (overlay.x * width - text.width / 2).clamp(0, width - text.width).toDouble();
      final dy = (overlay.y * height - text.height / 2).clamp(0, height - text.height).toDouble();
      text.paint(canvas, Offset(dx, dy));
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose(); image.dispose();
    if (bytes == null) throw Exception('Could not render an overlay.');
    final file = File(p.join(overlaysDir.path, '${overlay.id}.png'));
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<File> _writeSubtitles(VideoStudioProject project) async {
    final dir = await repository.projectDirectory(project.id);
    final file = File(p.join(dir.path, 'captions.srt'));
    final buffer = StringBuffer();
    for (var i = 0; i < project.subtitles.length; i++) {
      final item = project.subtitles[i];
      buffer.writeln('${i + 1}');
      buffer.writeln('${_srtTime(item.start)} --> ${_srtTime(item.end)}');
      buffer.writeln(item.text.replaceAll('-->', '→'));
      buffer.writeln();
    }
    await file.writeAsString(buffer.toString(), flush: true);
    return file;
  }
  String _srtTime(double seconds) {
    final ms = (seconds * 1000).round();
    final hours = ms ~/ 3600000;
    final minutes = (ms % 3600000) ~/ 60000;
    final secs = (ms % 60000) ~/ 1000;
    final millis = ms % 1000;
    return '${hours.toString().padLeft(2,'0')}:${minutes.toString().padLeft(2,'0')}:${secs.toString().padLeft(2,'0')},${millis.toString().padLeft(3,'0')}';
  }
}
