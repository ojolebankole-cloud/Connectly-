import 'dart:math' as math;

class StudioClip {
  StudioClip({
    required this.id,
    required this.path,
    required this.name,
    this.duration = 0,
    this.trimStart = 0,
    this.trimEnd,
    this.speed = 1,
    this.rotation = 0,
    this.crop = '9:16',
    this.filter = 'Original',
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.volume = 1,
    this.transitionAfter = 'cut',
    this.hasAudio = true,
  });

  final String id;
  final String path;
  final String name;
  double duration;
  double trimStart;
  double? trimEnd;
  double speed;
  int rotation;
  String crop;
  String filter;
  double brightness;
  double contrast;
  double saturation;
  double volume;
  String transitionAfter;
  bool hasAudio;

  double get sourceEnd => (trimEnd ?? duration).clamp(trimStart, duration).toDouble();
  double get sourceDuration => math.max(0.05, sourceEnd - trimStart).toDouble();
  double get outputDuration => sourceDuration / speed.clamp(0.25, 4.0).toDouble();

  /// Splits this clip at a source-media timestamp and returns the right segment.
  /// All edit properties are retained on both sides of the cut.
  StudioClip splitAt(double sourceTime, {required String newId}) {
    const minimumPiece = .04;
    final originalStart = trimStart;
    final originalEnd = sourceEnd;
    if (!sourceTime.isFinite || sourceTime <= originalStart + minimumPiece ||
        sourceTime >= originalEnd - minimumPiece) {
      throw RangeError('Split point is too close to a clip edge.');
    }
    final right = StudioClip.fromJson(toJson()..['id'] = newId)
      ..trimStart = sourceTime
      ..trimEnd = originalEnd;
    trimEnd = sourceTime;
    return right;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id, 'path': path, 'name': name, 'duration': duration,
    'trimStart': trimStart, 'trimEnd': trimEnd, 'speed': speed,
    'rotation': rotation, 'crop': crop, 'filter': filter,
    'brightness': brightness, 'contrast': contrast, 'saturation': saturation,
    'volume': volume, 'transitionAfter': transitionAfter, 'hasAudio': hasAudio,
  };

  factory StudioClip.fromJson(Map<String, dynamic> json) => StudioClip(
    id: json['id'] as String, path: json['path'] as String,
    name: json['name'] as String? ?? 'Video clip',
    duration: (json['duration'] as num?)?.toDouble() ?? 0.0,
    trimStart: (json['trimStart'] as num?)?.toDouble() ?? 0.0,
    trimEnd: (json['trimEnd'] as num?)?.toDouble(),
    speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
    rotation: (json['rotation'] as num?)?.toInt() ?? 0,
    crop: json['crop'] as String? ?? '9:16',
    filter: json['filter'] as String? ?? 'Original',
    brightness: (json['brightness'] as num?)?.toDouble() ?? 0.0,
    contrast: (json['contrast'] as num?)?.toDouble() ?? 1.0,
    saturation: (json['saturation'] as num?)?.toDouble() ?? 1.0,
    volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
    transitionAfter: json['transitionAfter'] as String? ?? 'cut',
    hasAudio: json['hasAudio'] as bool? ?? true,
  );
}

class StudioOverlay {
  StudioOverlay({required this.id, required this.kind, required this.value,
    this.x = 0.5, this.y = 0.5, this.start = 0, this.end = 5,
    this.fontSize = 54, this.color = 0xFFFFFFFF, this.animation = 'fade',
    this.brushSize = 4, this.brushTool = 'pen',
  });
  final String id;
  final String kind; // text, sticker, drawing
  final String value;
  double x;
  double y;
  double start;
  double end;
  double fontSize;
  int color;
  String animation;
  double brushSize;
  String brushTool;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id, 'kind': kind, 'value': value, 'x': x, 'y': y,
    'start': start, 'end': end, 'fontSize': fontSize,
    'color': color, 'animation': animation, 'brushSize': brushSize,
    'brushTool': brushTool,
  };
  factory StudioOverlay.fromJson(Map<String, dynamic> json) => StudioOverlay(
    id: json['id'] as String, kind: json['kind'] as String,
    value: json['value'] as String, x: (json['x'] as num?)?.toDouble() ?? .5,
    y: (json['y'] as num?)?.toDouble() ?? .5,
    start: (json['start'] as num?)?.toDouble() ?? 0.0,
    end: (json['end'] as num?)?.toDouble() ?? 5,
    fontSize: (json['fontSize'] as num?)?.toDouble() ?? 54,
    color: (json['color'] as num?)?.toInt() ?? 0xFFFFFFFF,
    animation: json['animation'] as String? ?? 'fade',
    brushSize: (json['brushSize'] as num?)?.toDouble() ?? 4.0,
    brushTool: json['brushTool'] as String? ?? 'pen',
  );
}

class StudioSubtitle {
  StudioSubtitle({required this.text, required this.start, required this.end});
  final String text;
  final double start;
  final double end;
  Map<String, dynamic> toJson() => {'text': text, 'start': start, 'end': end};
  factory StudioSubtitle.fromJson(Map<String, dynamic> json) => StudioSubtitle(
    text: json['text'] as String,
    start: (json['start'] as num).toDouble(),
    end: (json['end'] as num).toDouble(),
  );
}

class VideoStudioProject {
  VideoStudioProject({required this.id, required this.title,
    List<StudioClip>? clips, List<StudioOverlay>? overlays,
    List<StudioSubtitle>? subtitles, this.musicPath, this.voiceoverPath,
    this.musicVolume = .75, this.voiceoverVolume = 1,
    this.outputResolution = '1080x1920', this.outputFps = 30,
    this.outputQuality = 'high', this.updatedAt,
  }) : clips = clips ?? <StudioClip>[],
       overlays = overlays ?? <StudioOverlay>[],
       subtitles = subtitles ?? <StudioSubtitle>[];
  final String id;
  String title;
  final List<StudioClip> clips;
  final List<StudioOverlay> overlays;
  final List<StudioSubtitle> subtitles;
  String? musicPath;
  String? voiceoverPath;
  double musicVolume;
  double voiceoverVolume;
  String outputResolution;
  int outputFps;
  String outputQuality;
  DateTime? updatedAt;

  double get duration {
    if (clips.isEmpty) return 0;
    var total = 0.0;
    for (var i = 0; i < clips.length; i++) {
      total += clips[i].outputDuration;
      if (i < clips.length - 1) {
        final next = clips[i + 1].outputDuration;
        final overlap = (clips[i].transitionAfter == 'cut' ? .01 : math.min(.5, math.min(clips[i].outputDuration, next) / 2)).toDouble();
        total -= overlap;
      }
    }
    return math.max(0, total).toDouble();
  }

  /// Timeline start of a clip, accounting for the overlap used by transitions.
  double clipTimelineStart(int index) {
    var start = 0.0;
    for (var i = 0; i < index && i < clips.length; i++) {
      start += clips[i].outputDuration;
      if (i < clips.length - 1) {
        final next = clips[i + 1].outputDuration;
        final overlap = clips[i].transitionAfter == 'cut'
            ? .01
            : math.min(.5, math.min(clips[i].outputDuration, next) / 2).toDouble();
        start -= overlap;
      }
    }
    return start;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id, 'title': title, 'clips': clips.map((e) => e.toJson()).toList(),
    'overlays': overlays.map((e) => e.toJson()).toList(),
    'subtitles': subtitles.map((e) => e.toJson()).toList(),
    'musicPath': musicPath, 'voiceoverPath': voiceoverPath,
    'musicVolume': musicVolume, 'voiceoverVolume': voiceoverVolume,
    'outputResolution': outputResolution, 'outputFps': outputFps,
    'outputQuality': outputQuality, 'updatedAt': updatedAt?.toIso8601String(),
  };
  factory VideoStudioProject.fromJson(Map<String, dynamic> json) => VideoStudioProject(
    id: json['id'] as String, title: json['title'] as String? ?? 'Untitled project',
    clips: (json['clips'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>().map(StudioClip.fromJson).toList(),
    overlays: (json['overlays'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>().map(StudioOverlay.fromJson).toList(),
    subtitles: (json['subtitles'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>().map(StudioSubtitle.fromJson).toList(),
    musicPath: json['musicPath'] as String?, voiceoverPath: json['voiceoverPath'] as String?,
    musicVolume: (json['musicVolume'] as num?)?.toDouble() ?? .75,
    voiceoverVolume: (json['voiceoverVolume'] as num?)?.toDouble() ?? 1.0,
    outputResolution: json['outputResolution'] as String? ?? '1080x1920',
    outputFps: (json['outputFps'] as num?)?.toInt() ?? 30,
    outputQuality: json['outputQuality'] as String? ?? 'high',
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
  );
}
