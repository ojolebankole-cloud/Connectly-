import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../camera/data/camera_media_repository.dart';
import '../../music/data/music_audio_handler.dart';
import '../data/video_studio_exporter.dart';
import '../data/video_studio_repository.dart';
import '../domain/video_studio_models.dart';

class VideoStudioHomePage extends StatefulWidget {
  const VideoStudioHomePage({super.key});
  @override State<VideoStudioHomePage> createState() => _VideoStudioHomePageState();
}

class _VideoStudioHomePageState extends State<VideoStudioHomePage> {
  final VideoStudioRepository repository = VideoStudioRepository();
  List<VideoStudioProject> projects = <VideoStudioProject>[];
  bool loading = true;
  @override void initState() { super.initState(); unawaited(_load()); }
  Future<void> _load() async { projects = await repository.recentProjects(); if (mounted) setState(() => loading = false); }
  Future<void> _create() async {
    final project = await repository.createProject();
    if (!mounted) return;
    await context.push('/video-studio/editor', extra: project.id);
    unawaited(_load());
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connectly Video Studio'), leading: IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back))),
    body: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(18), children: <Widget>[
        Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), gradient: LinearGradient(colors: <Color>[Theme.of(context).colorScheme.primaryContainer, Theme.of(context).colorScheme.surfaceContainerHighest], begin: Alignment.topLeft, end: Alignment.bottomRight)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          const Icon(Icons.movie_creation_outlined, size: 42), const SizedBox(height: 14),
          Text('Make every moment a masterpiece.', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8), const Text('A multi-clip timeline with precision trimming, transitions, titles, stickers, colour, music, voice-over and export.'),
          const SizedBox(height: 18), FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Start a new project')),
        ])),
        const SizedBox(height: 24), Text('Recent projects', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 10),
        if (projects.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('Your saved editing projects will appear here.'))),
        for (final project in projects) Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.video_library_outlined)), title: Text(project.title),
          subtitle: Text('${project.clips.length} clips · ${_time(project.duration)} · ${project.updatedAt == null ? 'Not saved yet' : _date(project.updatedAt!)}'),
          trailing: const Icon(Icons.chevron_right), onTap: () async { await context.push('/video-studio/editor', extra: project.id); unawaited(_load()); },
        )),
        const SizedBox(height: 14), const Text('Projects and imported media remain in Connectly’s private app storage until you export or share them.'),
      ]),
    ),
    floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New project')),
  );
  String _date(DateTime date) => '${date.day}/${date.month}/${date.year}';
  String _time(double seconds) { final s = seconds.round(); return '${s ~/ 60}:${(s % 60).toString().padLeft(2,'0')}'; }
}

class VideoStudioEditorPage extends StatefulWidget {
  const VideoStudioEditorPage({super.key, required this.projectId});
  final String projectId;
  @override State<VideoStudioEditorPage> createState() => _VideoStudioEditorPageState();
}

class _VideoStudioEditorPageState extends State<VideoStudioEditorPage> {
  final VideoStudioRepository repository = VideoStudioRepository();
  late final VideoStudioExporter exporter = VideoStudioExporter(repository);
  final AudioRecorder recorder = AudioRecorder();
  VideoStudioProject? project;
  VideoPlayerController? preview;
  int selected = 0;
  bool loading = true, exporting = false, recording = false, drawing = false, previewIsExported = false;
  double progress = 0;
  String stage = '';
  String? outputPath;
  List<List<double>> drawPoints = <List<double>>[];
  final List<Map<String, dynamic>> _drawStrokes = <Map<String, dynamic>>[];
  Color _brushColor = Colors.white;
  double _brushSize = 4;
  String _brushTool = 'pen';
  StudioOverlay? _editingDrawingOverlay;
  Timer? _saveDebounce;
  Timer? _previewTicker;

  StudioClip? get activeClip => project == null || project!.clips.isEmpty ? null : project!.clips[selected.clamp(0, project!.clips.length - 1).toInt()];

  @override void initState() { super.initState(); unawaited(_init()); }
  Future<void> _init() async {
    try { project = await repository.loadProject(widget.projectId) ?? await repository.createProject(); }
    catch (_) { project = await repository.createProject(); }
    if (mounted) { setState(() => loading = false); if (project!.clips.isNotEmpty) unawaited(_loadPreview(project!.clips[selected].path)); }
  }
  @override void dispose() {
    _saveDebounce?.cancel();
    _previewTicker?.cancel();
    if (preview != null) unawaited(preview!.dispose());
    unawaited(recorder.dispose());
    if (exporter.isExporting) unawaited(exporter.cancel());
    super.dispose();
  }
  void _saveSoon() { _saveDebounce?.cancel(); _saveDebounce = Timer(const Duration(milliseconds: 500), () { final value = project; if (value != null) unawaited(repository.saveProject(value)); }); }
  Future<void> _loadPreview(String path, {bool exported = false}) async {
    previewIsExported = exported;
    final old = preview;
    preview = null;
    if (old != null) await old.dispose();
    Future<VideoPlayerController> initialize(String filePath) async {
      final controller = VideoPlayerController.file(File(filePath));
      try {
        await controller.initialize();
        await controller.setLooping(true);
        final trimIn = exported ? 0.0 : (activeClip?.trimStart ?? 0.0);
        if (trimIn > 0) await controller.seekTo(Duration(microseconds: (trimIn * Duration.microsecondsPerSecond).round()));
        final speed = exported ? 1.0 : (activeClip?.speed ?? 1.0);
        await controller.setPlaybackSpeed(speed);
        return controller;
      } catch (_) {
        await controller.dispose();
        rethrow;
      }
    }
    try {
      VideoPlayerController controller;
      try {
        controller = await initialize(path);
      } catch (_) {
        // Some platform decoders reject otherwise valid MKV/WebM/AVI/HEVC
        // media. FFmpeg creates a lightweight H.264 proxy without changing
        // the original project asset or export source.
        final proxy = await exporter.createPreviewProxy(project!.id, path);
        controller = await initialize(proxy);
      }
      if (!mounted) { await controller.dispose(); return; }
      setState(() => preview = controller);
      _previewTicker?.cancel();
      _previewTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
        final current = preview;
        if (!mounted || current?.value.isPlaying != true) return;
        final clip = activeClip;
        if (!previewIsExported && clip != null && current != null && current.value.position.inMicroseconds >= (clip.sourceEnd * Duration.microsecondsPerSecond).round()) {
          unawaited(current.seekTo(Duration(microseconds: (clip.trimStart * Duration.microsecondsPerSecond).round())));
        }
        setState(() {});
      });
    } catch (error) {
      if (mounted) {
        setState(() => preview = null);
        _message('Preview is unavailable for this file: $error');
      }
    }
  }
  Future<void> _import() async {
    try {
      final clips = await repository.importVideos(project!.id);
      if (!mounted || clips.isEmpty) return;
      setState(() { project!.clips.addAll(clips); selected = project!.clips.length - clips.length; });
      unawaited(_loadPreview(project!.clips[selected].path)); _saveSoon();
    } catch (e) { _message('Import failed: $e'); }
  }
  Future<void> _importCameraCapture() async {
    try {
      final files = await CameraMediaRepository().recentMedia(limit: 100);
      final videos = files.where((file) => const <String>{'mp4','mov','m4v','webm','mkv','avi','3gp','3g2','ts','m2ts','flv','wmv','mpeg','mpg','ogv'}.contains(file.path.split('.').last.toLowerCase())).toList();
      if (!mounted) return;
      if (videos.isEmpty) { _message('No saved videos were found in Connectly Camera.'); return; }
      final selectedPath = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (ctx) => SafeArea(child: ListView(shrinkWrap: true, children: <Widget>[const ListTile(title: Text('Import from Connectly Camera')), for (final file in videos) ListTile(leading: const Icon(Icons.video_file_outlined), title: Text(p.basename(file.path), maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => Navigator.pop(ctx, file.path))])));
      if (!mounted || selectedPath == null) return;
      final clip = await repository.importVideoPath(project!.id, selectedPath);
      if (!mounted) return;
      if (clip == null) throw Exception('The selected capture could not be read as a video.');
      setState(() { project!.clips.add(clip); selected = project!.clips.length - 1; });
      await _loadPreview(clip.path); if (mounted) _saveSoon();
    } catch (e) { _message('Could not import camera capture: $e'); }
  }

  void _select(int index) { setState(() { selected = index; drawing = false; drawPoints.clear(); _drawStrokes.clear(); _editingDrawingOverlay = null; }); unawaited(_loadPreview(project!.clips[index].path)); }
  Future<void> _deleteClip(int index) async {
    final clip = project!.clips.removeAt(index);
    if (project!.clips.isEmpty) { selected = 0; final old = preview; preview = null; await old?.dispose(); }
    else { selected = selected.clamp(0, project!.clips.length - 1).toInt(); await _loadPreview(project!.clips[selected].path); }
    if (!mounted) return;
    setState(() {}); _saveSoon();
    // Keep the copied source asset in the project folder so it can be re-imported without asking the user for the original file again.
    _message('Removed ${clip.name} from the timeline.');
  }
  void _splitClip() {
    final clip = activeClip;
    final controller = preview;
    if (clip == null || controller == null || !controller.value.isInitialized) return;
    // Split at the decoded preview playhead, not at a guessed midpoint.
    final splitAt = controller.value.position.inMicroseconds / Duration.microsecondsPerSecond;
    late final StudioClip second;
    try {
      second = clip.splitAt(splitAt,
          newId: DateTime.now().microsecondsSinceEpoch.toString());
    } on RangeError {
      _message('Move the playhead inside the selected clip before splitting.');
      return;
    }
    project!.clips.insert(selected + 1, second);
    selected = selected + 1;
    setState(() {});
    _saveSoon();
    _message('Clip split at ${_formatTime(splitAt)}.');
  }

  Future<void> _seekClip(double sourceSeconds) async {
    final clip = activeClip;
    final controller = preview;
    if (clip == null || controller == null || !controller.value.isInitialized) return;
    final bounded = sourceSeconds.clamp(clip.trimStart, clip.sourceEnd).toDouble();
    await controller.seekTo(Duration(microseconds: (bounded * Duration.microsecondsPerSecond).round()));
    if (mounted) setState(() {});
  }
  void _reorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final item = project!.clips.removeAt(oldIndex);
    project!.clips.insert(newIndex, item);
    if (selected == oldIndex) selected = newIndex;
    else if (oldIndex < selected && newIndex >= selected) selected--;
    else if (oldIndex > selected && newIndex <= selected) selected++;
    setState(() {}); _saveSoon();
  }
  Future<void> _addText() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: const Text('Add title'), content: TextField(controller: controller, autofocus: true, maxLength: 120, decoration: const InputDecoration(hintText: 'Your title or caption')), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Add'))]));
    if (!mounted || result == null || result.isEmpty) return;
    final overlay = StudioOverlay(id: DateTime.now().microsecondsSinceEpoch.toString(), kind: 'text', value: result, start: 0, end: project!.duration.clamp(1, 86400).toDouble());
    project!.overlays.add(overlay); setState(() {}); _saveSoon();
  }
  void _addSticker(String sticker) {
    project!.overlays.add(StudioOverlay(id: DateTime.now().microsecondsSinceEpoch.toString(), kind: 'sticker', value: sticker, fontSize: 100, start: 0, end: project!.duration.clamp(1, 86400).toDouble()));
    setState(() {}); _saveSoon();
  }
  void _finishDrawing() {
    if (drawPoints.length > 1) {
      if (_brushTool == 'pen') {
        _drawStrokes.add(<String, dynamic>{'points': drawPoints.map((p) => <double>[p[0], p[1]]).toList(), 'color': _brushColor.value, 'width': _brushSize});
      }
    }
    if (_drawStrokes.isEmpty) {
      setState(() { drawing = false; drawPoints.clear(); _editingDrawingOverlay = null; });
      return;
    }
    final currentTime = _previewGlobalTime;
    final editing = _editingDrawingOverlay;
    project!.overlays.remove(editing);
    project!.overlays.add(StudioOverlay(
      id: editing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(), kind: 'drawing',
      value: jsonEncode(_drawStrokes), start: editing?.start ?? currentTime,
      end: editing?.end ?? project!.duration.clamp(currentTime + .1, 86400).toDouble(),
      animation: 'none', color: _brushColor.value, brushSize: _brushSize,
    ));
    setState(() { drawing = false; drawPoints.clear(); _drawStrokes.clear(); _editingDrawingOverlay = null; });
    _saveSoon();
  }

  void _eraseAt(Offset point, Size size) {
    if (_drawStrokes.isEmpty) return;
    final eraseRadius = math.max(12.0, _brushSize * 2).toDouble();
    final rebuilt = <Map<String, dynamic>>[];
    for (final stroke in _drawStrokes) {
      final sourcePoints = (stroke['points'] as List<dynamic>? ?? const [])
          .whereType<List<dynamic>>()
          .where((p) => p.length >= 2)
          .map((p) => Offset((p[0] as num).toDouble() * size.width,
              (p[1] as num).toDouble() * size.height)).toList();
      if (sourcePoints.length < 2) continue;
      final fragments = <List<Offset>>[];
      var current = <Offset>[];
      bool near(Offset value) => (value - point).distance <= eraseRadius;
      double segmentDistance(Offset a, Offset b) {
        final segment = b - a;
        final lengthSquared = segment.dx * segment.dx + segment.dy * segment.dy;
        if (lengthSquared == 0) return (a - point).distance;
        final t = (((point.dx - a.dx) * segment.dx + (point.dy - a.dy) * segment.dy) / lengthSquared).clamp(0, 1).toDouble();
        return (Offset(a.dx + segment.dx * t, a.dy + segment.dy * t) - point).distance;
      }
      if (!near(sourcePoints.first)) current.add(sourcePoints.first);
      for (var i = 1; i < sourcePoints.length; i++) {
        final a = sourcePoints[i - 1];
        final b = sourcePoints[i];
        if (segmentDistance(a, b) <= eraseRadius || near(b)) {
          if (current.length > 1) fragments.add(current);
          current = <Offset>[];
          if (!near(b)) current.add(b);
        } else {
          if (current.isEmpty && !near(a)) current.add(a);
          current.add(b);
        }
      }
      if (current.length > 1) fragments.add(current);
      for (final fragment in fragments) {
        rebuilt.add(<String, dynamic>{
          ...stroke,
          'points': fragment.map((p) => <double>[
            (p.dx / size.width).clamp(0, 1).toDouble(),
            (p.dy / size.height).clamp(0, 1).toDouble(),
          ]).toList(),
        });
      }
    }
    _drawStrokes
      ..clear()
      ..addAll(rebuilt);
    setState(() {});
  }
  Future<void> _importMusic() async {
    try { final path = await repository.importAudio(project!.id); if (!mounted || path.isEmpty) return; setState(() => project!.musicPath = path); _saveSoon(); _message('Music track added to the timeline.'); }
    catch (e) { _message('Could not import audio: $e'); }
  }
  Future<void> _useConnectlyMusic() async {
    final track = MusicAudioHandler.instance?.currentTrack;
    if (track == null || track.isAppleCatalog) { _message('Play a local track in Connectly Music first. Apple catalogue listings are store references, not playable source audio.'); return; }
    if (!track.isLocal) { _message('For video export, import an audio file you own or are licensed to use. Direct streaming tracks are not copied into the editor.'); return; }
    try { final copied = await repository.importAudioPath(project!.id, track.uri); if (!mounted) return; setState(() => project!.musicPath = copied); _saveSoon(); _message('Added ${track.title} from Connectly Music.'); }
    catch (e) { _message('Could not add the current music track: $e'); }
  }
  Future<void> _toggleVoiceover() async {
    if (!recording) {
      if (defaultTargetPlatform != TargetPlatform.windows && !await recorder.hasPermission()) { if (mounted) _message('Microphone permission is required for voice-over recording.'); return; }
      if (!mounted) return;
      final aacSupported = await recorder.isEncoderSupported(AudioEncoder.aacLc);
      if (!mounted) return;
      final encoder = aacSupported ? AudioEncoder.aacLc : AudioEncoder.wav;
      final path = await repository.saveVoiceoverPath(project!.id, extension: aacSupported ? '.m4a' : '.wav');
      if (!mounted) return;
      try { await recorder.start(RecordConfig(encoder: encoder, bitRate: 128000, sampleRate: 44100), path: path); if (!mounted) return; setState(() { recording = true; project!.voiceoverPath = path; }); }
      catch (e) { _message('Voice-over could not start: $e'); }
    } else {
      try { final path = await recorder.stop(); if (!mounted) return; setState(() { recording = false; if (path != null) project!.voiceoverPath = path; }); _saveSoon(); _message('Voice-over saved to this project.'); }
      catch (e) { if (mounted) { setState(() => recording = false); _message('Voice-over could not be saved: $e'); } }
    }
  }
  Future<void> _addSubtitle() async {
    final text = TextEditingController(); final start = TextEditingController(text: '0'); final end = TextEditingController(text: project!.duration.toStringAsFixed(1));
    final values = await showDialog<List<String>>(context: context, builder: (ctx) => AlertDialog(title: const Text('Add subtitle'), content: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[TextField(controller: text, maxLines: 3, decoration: const InputDecoration(labelText: 'Subtitle text')), Row(children: <Widget>[Expanded(child: TextField(controller: start, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Start (s)'))), const SizedBox(width: 10), Expanded(child: TextField(controller: end, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'End (s)')))])]), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, <String>[text.text, start.text, end.text]), child: const Text('Add'))]));
    if (!mounted || values == null || values[0].trim().isEmpty) return;
    final a = double.tryParse(values[1]) ?? 0.0; final b = double.tryParse(values[2]) ?? project!.duration;
    if (b <= a) { _message('Subtitle end time must be after its start time.'); return; }
    project!.subtitles.add(StudioSubtitle(text: values[0].trim(), start: a, end: b)); setState(() {}); _saveSoon();
  }
  Future<void> _export() async {
    if (project!.clips.isEmpty) { _message('Import video clips before exporting.'); return; }
    if (recording) await _toggleVoiceover();
    if (!mounted) return;
    setState(() { exporting = true; progress = 0; stage = 'Preparing'; });
    try {
      final path = await exporter.export(project!, onProgress: (value) { if (mounted) setState(() => progress = value); }, onStage: (value) { if (mounted) setState(() => stage = value); });
      final saved = await CameraMediaRepository().saveFile(path, video: true);
      if (!mounted) return;
      setState(() { outputPath = saved.path; exporting = false; progress = 1; });
      await _loadPreview(saved.path, exported: true);
      _message('Your edited video has been exported and saved to Connectly Camera.');
    } catch (e) { if (mounted) { setState(() => exporting = false); _message('Export failed: $e'); } }
  }
  Future<void> _publishMoment() async {
    if (outputPath == null || !await File(outputPath!).exists()) { _message('Export your video first.'); return; }
    if (!mounted) return;
    await context.push('/create-moment', extra: <String, dynamic>{'videoPath': outputPath});
  }
  Future<void> _shareExport() async { if (outputPath != null) await Share.shareXFiles(<XFile>[XFile(outputPath!)], text: 'Created with Connectly Video Studio'); }
  void _message(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }

  @override Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final value = project!;
    return Scaffold(
      appBar: AppBar(title: Text(value.title, maxLines: 1, overflow: TextOverflow.ellipsis), leading: IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back)), actions: <Widget>[IconButton(tooltip: 'Rename project', onPressed: _rename, icon: const Icon(Icons.edit_outlined)), IconButton(tooltip: 'Save project', onPressed: () async { await repository.saveProject(value); _message('Project saved.'); }, icon: const Icon(Icons.save_outlined))]),
      body: LayoutBuilder(builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        final previewPanel = _previewPanel();
        final toolsPanel = _toolsPanel();
        if (desktop) return Row(children: <Widget>[Expanded(flex: 6, child: Column(children: <Widget>[Expanded(child: previewPanel), _timelinePanel()])), const VerticalDivider(width: 1), Expanded(flex: 5, child: toolsPanel)]);
        return Column(children: <Widget>[SizedBox(height: 280, child: previewPanel), _timelinePanel(), Expanded(child: toolsPanel)]);
      }),
    );
  }
  Future<void> _rename() async { final controller = TextEditingController(text: project!.title); final result = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: const Text('Project name'), content: TextField(controller: controller, autofocus: true), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Save'))])); if (mounted && result != null && result.isNotEmpty) { setState(() => project!.title = result); _saveSoon(); } }

  double get _previewAspect {
    final parts = project!.outputResolution.split('x');
    final width = double.tryParse(parts.first) ?? 1080;
    final height = double.tryParse(parts.last) ?? 1920;
    return width / height;
  }
  List<double> get _previewMatrix {
    final clip = activeClip;
    if (clip == null) return const <double>[1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0];
    final filter = clip.filter;
    final saturation = clip.saturation * (filter == 'Mono' ? 0.0 : filter == 'Vintage' ? .72 : filter == 'Vivid' ? 1.35 : filter == 'Warm' || filter == 'Cool' ? 1.05 : 1.0);
    final contrast = clip.contrast * (filter == 'Vintage' ? .88 : filter == 'Cinematic' ? 1.15 : filter == 'Vivid' ? 1.12 : 1.0);
    final brightness = (clip.brightness + (filter == 'Bright' ? .08 : filter == 'Moody' ? -.08 : filter == 'Warm' ? .025 : filter == 'Cool' ? -.015 : 0.0)) * 255 + 128 * (1 - contrast);
    final c = contrast;
    final s = saturation;
    return <double>[
      (0.213 + 0.787*s)*c, (0.715 - 0.715*s)*c, (0.072 - 0.072*s)*c, 0, brightness,
      (0.213 - 0.213*s)*c, (0.715 + 0.285*s)*c, (0.072 - 0.072*s)*c, 0, brightness,
      (0.213 - 0.213*s)*c, (0.715 - 0.715*s)*c, (0.072 + 0.928*s)*c, 0, brightness,
      0,0,0,1,0,
    ];
  }

  double get _previewGlobalTime {
    final clip = activeClip;
    if (clip == null) return 0;
    final elapsed = project!.clipTimelineStart(selected);
    final sourcePosition = preview?.value.position.inMicroseconds.toDouble() ?? 0;
    final trimIn = clip.trimStart;
    return (elapsed + ((sourcePosition / Duration.microsecondsPerSecond - trimIn)
        .clamp(0, clip.sourceDuration) / clip.speed.clamp(.25, 4.0))).toDouble();
  }

  Widget _overlayPreview() {
    final time = _previewGlobalTime;
    final visible = project!.overlays.where((item) => time >= item.start && time <= item.end).toList();
    return Stack(children: <Widget>[
      for (final item in visible.where((e) => e.kind != 'drawing'))
        Align(alignment: Alignment((item.x * 2) - 1, (item.y * 2) - 1), child: Padding(padding: const EdgeInsets.all(18), child: Text(item.value, textAlign: TextAlign.center, style: TextStyle(color: Color(item.color), fontSize: item.fontSize * .42, fontWeight: FontWeight.w800, shadows: const <Shadow>[Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(1,2))])))),
      for (final item in visible.where((e) => e.kind == 'drawing'))
        Positioned.fill(child: CustomPaint(painter: _StoredDrawingPainter(item.value, Color(item.color), item.brushSize))),
    ]);
  }

  Widget _previewPanel() => Container(color: Colors.black, child: Stack(children: <Widget>[
    Positioned.fill(child: Center(child: activeClip == null ? const Column(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(Icons.video_library_outlined, color: Colors.white70, size: 52), SizedBox(height: 8), Text('Import clips to begin', style: TextStyle(color: Colors.white70))]) : preview?.value.isInitialized == true ? AspectRatio(aspectRatio: _previewAspect, child: ClipRect(child: ColorFiltered(colorFilter: ColorFilter.matrix(previewIsExported ? const <double>[1,0,0,0,0,0,1,0,0,0,0,0,1,0,0,0,0,0,1,0] : _previewMatrix), child: FittedBox(fit: previewIsExported || activeClip?.crop == 'Original' ? BoxFit.contain : BoxFit.cover, child: SizedBox(width: preview!.value.size.width, height: preview!.value.size.height, child: RotatedBox(quarterTurns: previewIsExported ? 0 : (activeClip?.rotation ?? 0) ~/ 90, child: VideoPlayer(preview!))))))) : const CircularProgressIndicator())),
    if (!previewIsExported && activeClip != null && preview?.value.isInitialized == true) Positioned.fill(child: IgnorePointer(child: _overlayPreview())),
    if (drawing) Positioned.fill(child: LayoutBuilder(builder: (context, bounds) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) { if (_brushTool == 'eraser') { _eraseAt(d.localPosition, bounds.biggest); } else { setState(() => drawPoints..clear()..add(<double>[(d.localPosition.dx / bounds.maxWidth).clamp(0,1).toDouble(), (d.localPosition.dy / bounds.maxHeight).clamp(0,1).toDouble()])); } },
      onPanUpdate: (d) { if (_brushTool == 'eraser') { _eraseAt(d.localPosition, bounds.biggest); } else { setState(() => drawPoints.add(<double>[(d.localPosition.dx / bounds.maxWidth).clamp(0,1).toDouble(), (d.localPosition.dy / bounds.maxHeight).clamp(0,1).toDouble()])); } },
      onPanEnd: (_) { if (_brushTool == 'pen' && drawPoints.length > 1) { _drawStrokes.add(<String, dynamic>{'points': drawPoints.map((p) => <double>[p[0],p[1]]).toList(), 'color': _brushColor.value, 'width': _brushSize}); } setState(() => drawPoints.clear()); },
      child: CustomPaint(size: Size.infinite, painter: _DrawingPreviewPainter(drawPoints, _brushColor, _brushSize, _drawStrokes)),
    ))),
    Positioned(left: 10, right: 10, bottom: 8, child: Row(children: <Widget>[IconButton(onPressed: activeClip == null ? null : () { final controller = preview; if (controller == null) return; if (controller.value.isPlaying) { unawaited(controller.pause()); } else { unawaited(controller.play()); } setState(() {}); }, icon: Icon(preview?.value.isPlaying == true ? Icons.pause_circle : Icons.play_circle, color: Colors.white, size: 34)), Expanded(child: Text(previewIsExported ? 'Exported video' : activeClip?.name ?? 'Video preview', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white))), if (drawing) TextButton(onPressed: _finishDrawing, child: const Text('Done'))])),
  ]));

  Widget _timelinePanel() => Container(padding: const EdgeInsets.fromLTRB(12, 10, 12, 8), color: Theme.of(context).colorScheme.surfaceContainerLow, child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
    Row(children: <Widget>[Expanded(child: Text('TIMELINE  ·  ${_formatTime(project!.duration)}', style: Theme.of(context).textTheme.labelLarge)), IconButton(tooltip: 'Import videos', onPressed: exporting ? null : _import, icon: const Icon(Icons.add_to_photos_outlined)), IconButton(tooltip: 'Import from Connectly Camera', onPressed: exporting ? null : _importCameraCapture, icon: const Icon(Icons.camera_roll_outlined)), IconButton(tooltip: 'Split selected clip', onPressed: activeClip == null ? null : _splitClip, icon: const Icon(Icons.content_cut))]),
    if (project!.clips.isEmpty) const Padding(padding: EdgeInsets.all(14), child: Text('Add one or more videos to create your timeline.')) else SizedBox(height: 106, child: ReorderableListView.builder(scrollDirection: Axis.horizontal, itemCount: project!.clips.length, onReorder: _reorder, itemBuilder: (context, index) { final clip = project!.clips[index]; final chosen = selected == index; return GestureDetector(key: ValueKey(clip.id), onTap: () => _select(index), child: Container(width: 142, margin: const EdgeInsets.only(right: 8, bottom: 5), padding: const EdgeInsets.all(9), decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: chosen ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest, border: Border.all(color: chosen ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 2)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[const Icon(Icons.movie_outlined, size: 22), const Spacer(), Text(clip.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium), Text('${_formatTime(clip.sourceDuration)} · ${clip.speed}×', style: Theme.of(context).textTheme.labelSmall), Align(alignment: Alignment.centerRight, child: InkWell(onTap: () => _deleteClip(index), child: const Icon(Icons.close, size: 17)))]))); })),
    if (activeClip != null && preview?.value.isInitialized == true) ...<Widget>[
      Row(children: <Widget>[const Icon(Icons.play_arrow, size: 18), Expanded(child: Slider(min: activeClip!.trimStart, max: activeClip!.sourceEnd > activeClip!.trimStart ? activeClip!.sourceEnd : activeClip!.trimStart + .01, value: (preview!.value.position.inMicroseconds / Duration.microsecondsPerSecond).clamp(activeClip!.trimStart, activeClip!.sourceEnd).toDouble(), onChanged: exporting ? null : (v) => _seekClip(v))), Text(_formatTime(preview!.value.position.inMilliseconds / 1000))]),
      Text('Split uses this exact playhead position · source time ${_formatTime(preview!.value.position.inMilliseconds / 1000)}', style: Theme.of(context).textTheme.labelSmall),
    ],
  ]));

  Widget _toolsPanel() => DefaultTabController(length: 5, child: Column(children: <Widget>[
    const TabBar(isScrollable: true, tabs: <Widget>[Tab(icon: Icon(Icons.tune), text: 'Edit'), Tab(icon: Icon(Icons.title), text: 'Overlays'), Tab(icon: Icon(Icons.music_note), text: 'Audio'), Tab(icon: Icon(Icons.closed_caption), text: 'Captions'), Tab(icon: Icon(Icons.file_upload), text: 'Export')]),
    Expanded(child: TabBarView(children: <Widget>[_editTools(), _overlayTools(), _audioTools(), _captionTools(), _exportTools()])),
  ]));

  Widget _editTools() {
    final clip = activeClip;
    if (clip == null) return const Center(child: Text('Select or import a clip to edit.'));
    return ListView(padding: const EdgeInsets.all(14), children: <Widget>[
      Text('Trim clip', style: Theme.of(context).textTheme.titleMedium),
      RangeSlider(values: RangeValues(clip.trimStart.clamp(0, clip.duration).toDouble(), clip.sourceEnd.clamp(0, clip.duration).toDouble()), min: 0, max: clip.duration <= 0 ? 1 : clip.duration, onChanged: (v) { setState(() { clip.trimStart = v.start; clip.trimEnd = v.end; }); _saveSoon(); }),
      Row(children: <Widget>[Expanded(child: Text('In ${_formatTime(clip.trimStart)}')), Text('Out ${_formatTime(clip.sourceEnd)}')]),
      const Divider(),
      _dropdown('Crop / aspect', clip.crop, const <String>['9:16','1:1','16:9','Original'], (v) { setState(() => clip.crop = v); _saveSoon(); }),
      _dropdown('Rotation', '${clip.rotation}°', const <String>['0°','90°','180°','270°'], (v) { setState(() => clip.rotation = int.parse(v.replaceAll('°',''))); _saveSoon(); }),
      _dropdown('Playback speed', '${clip.speed}×', const <String>['0.25×','0.5×','0.75×','1.0×','1.25×','1.5×','2.0×','3.0×','4.0×'], (v) { setState(() => clip.speed = double.parse(v.replaceAll('×',''))); if (preview != null) unawaited(preview!.setPlaybackSpeed(clip.speed)); _saveSoon(); }),
      _dropdown('Filter', clip.filter, const <String>['Original','Warm','Cool','Mono','Vintage','Vivid','Bright','Moody','Cinematic'], (v) { setState(() => clip.filter = v); _saveSoon(); }),
      _slider('Brightness', clip.brightness, -.5, .5, (v) { setState(() => clip.brightness = v); _saveSoon(); }),
      _slider('Contrast', clip.contrast, .5, 1.8, (v) { setState(() => clip.contrast = v); _saveSoon(); }),
      _slider('Saturation', clip.saturation, 0, 2, (v) { setState(() => clip.saturation = v); _saveSoon(); }),
      _slider('Original clip volume', clip.volume, 0, 2, (v) { setState(() => clip.volume = v); _saveSoon(); }),
      _dropdown('Transition to next clip', clip.transitionAfter, const <String>['cut','fade','wipe','slide','circle'], (v) { setState(() => clip.transitionAfter = v); _saveSoon(); }),
      const Text('Transitions apply between this clip and the next clip in the timeline. Trim and speed changes are encoded into the exported file.'),
    ]);
  }
  Widget _overlayTools() => ListView(
    padding: const EdgeInsets.all(14),
    children: <Widget>[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          FilledButton.tonalIcon(
            onPressed: _addText,
            icon: const Icon(Icons.title),
            label: const Text('Add text'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (ctx) => SafeArea(
                child: Wrap(
                  children: <String>[
                    '😀', '❤️', '🔥', '✨', '🌟', '😂', '🎉', '💯', '🌈', '🎵', '🚀', '💫',
                  ].map((sticker) => SizedBox(
                    width: 68,
                    height: 68,
                    child: InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _addSticker(sticker);
                      },
                      child: Center(child: Text(sticker, style: const TextStyle(fontSize: 32))),
                    ),
                  )).toList(),
                ),
              ),
            ),
            icon: const Icon(Icons.emoji_emotions_outlined),
            label: const Text('Stickers'),
          ),
          FilledButton.tonalIcon(
            onPressed: () {
              if (preview?.value.isPlaying == true) unawaited(preview!.pause());
              setState(() {
                drawing = true;
                drawPoints.clear();
                _drawStrokes.clear();
              });
            },
            icon: const Icon(Icons.draw_outlined),
            label: const Text('Draw'),
          ),
        ],
      ),
      if (drawing) ...<Widget>[
        const SizedBox(height: 12),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: <Widget>[
          ChoiceChip(label: const Text('Pen'), selected: _brushTool == 'pen', onSelected: (_) => setState(() => _brushTool = 'pen')),
          ChoiceChip(label: const Text('Eraser'), selected: _brushTool == 'eraser', onSelected: (_) => setState(() => _brushTool = 'eraser')),
          for (final size in <double>[2,4,8,14]) ChoiceChip(label: Text('${size.toInt()} px'), selected: _brushSize == size, onSelected: (_) => setState(() => _brushSize = size)),
        ]),
        Wrap(spacing: 6, children: <Color>[Colors.white, Colors.black, Colors.red, Colors.orange, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.pink].map((color) => InkWell(onTap: () => setState(() => _brushColor = color), child: Container(width: 27, height: 27, decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: _brushColor == color ? Theme.of(context).colorScheme.primary : Colors.grey, width: _brushColor == color ? 3 : 1))))).toList()),
        TextButton.icon(onPressed: () => setState(() { _drawStrokes.clear(); drawPoints.clear(); }), icon: const Icon(Icons.delete_sweep_outlined), label: const Text('Clear drawing')),
      ],
      const SizedBox(height: 12),
      const Text('Vector drawings retain editable stroke points, colour, brush width and timing. Use the eraser while drawing to remove nearby strokes.'),
      for (final item in project!.overlays)
        Card(
          child: ListTile(
            leading: Icon(item.kind == 'text' ? Icons.title : item.kind == 'sticker' ? Icons.emoji_emotions_outlined : Icons.draw),
            title: Text(item.kind == 'drawing' ? 'Vector drawing · ${_drawingStrokeCount(item)} strokes' : (item.value.length > 38 ? '${item.value.substring(0, 38)}…' : item.value)),
            subtitle: Text('${_formatTime(item.start)} – ${_formatTime(item.end)}'),
            trailing: IconButton(
              onPressed: () {
                setState(() => project!.overlays.remove(item));
                _saveSoon();
              },
              icon: const Icon(Icons.delete_outline),
            ),
            onTap: () => item.kind == 'drawing' ? _editDrawingOverlay(item) : _editOverlayTiming(item),
          ),
        ),
      if (project!.overlays.isEmpty)
        const Padding(
          padding: EdgeInsets.all(22),
          child: Center(child: Text('No titles, stickers or drawings yet.')),
        ),
    ],
  );
  int _drawingStrokeCount(StudioOverlay overlay) {
    try {
      final value = jsonDecode(overlay.value);
      if (value is List && value.isNotEmpty && value.first is Map) return value.length;
      return value is List ? 1 : 0;
    } catch (_) { return 0; }
  }

  void _editDrawingOverlay(StudioOverlay overlay) {
    try {
      final decoded = jsonDecode(overlay.value);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
        _drawStrokes
          ..clear()
          ..addAll(decoded.whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)));
      } else if (decoded is List) {
        _drawStrokes
          ..clear()
          ..add(<String, dynamic>{'points': decoded, 'color': overlay.color, 'width': overlay.brushSize});
      }
      _editingDrawingOverlay = overlay;
      _brushColor = Color(overlay.color);
      _brushSize = overlay.brushSize;
      setState(() => drawing = true);
      _saveSoon();
      _message('Vector strokes loaded for editing.');
    } catch (_) {
      _message('This legacy drawing cannot be reopened as editable strokes.');
    }
  }

  Future<void> _editOverlayTiming(StudioOverlay overlay) async {
    final start = TextEditingController(text: overlay.start.toStringAsFixed(1)); final end = TextEditingController(text: overlay.end.toStringAsFixed(1)); final x = TextEditingController(text: overlay.x.toStringAsFixed(2)); final y = TextEditingController(text: overlay.y.toStringAsFixed(2));
    final values = await showDialog<List<String>>(context: context, builder: (ctx) => AlertDialog(title: const Text('Overlay timing and position'), content: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[Row(children: <Widget>[Expanded(child: TextField(controller: start, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Start (s)'))), const SizedBox(width: 12), Expanded(child: TextField(controller: end, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'End (s)')))]), Row(children: <Widget>[Expanded(child: TextField(controller: x, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'X (0–1)'))), const SizedBox(width: 12), Expanded(child: TextField(controller: y, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Y (0–1)')))])]), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, <String>[start.text,end.text,x.text,y.text]), child: const Text('Save'))]));
    if (!mounted || values == null) return; final a=double.tryParse(values[0])??0.0, b=double.tryParse(values[1])??project!.duration; if (b<=a) return; setState(() { overlay.start=a; overlay.end=b; overlay.x=(double.tryParse(values[2])??.5).clamp(0,1).toDouble(); overlay.y=(double.tryParse(values[3])??.5).clamp(0,1).toDouble(); }); _saveSoon();
  }
  Widget _audioTools() => ListView(padding: const EdgeInsets.all(14), children: <Widget>[
    Card(child: ListTile(leading: const Icon(Icons.music_note), title: Text(project!.musicPath == null ? 'Add background music' : p.basename(project!.musicPath!)), subtitle: const Text('Import a local or licensed audio file'), trailing: IconButton(onPressed: _importMusic, icon: const Icon(Icons.add_circle_outline)))),
    OutlinedButton.icon(onPressed: _useConnectlyMusic, icon: const Icon(Icons.headphones_rounded), label: const Text('Use current Connectly Music track')),
    if (project!.musicPath != null) _slider('Music volume', project!.musicVolume, 0, 2, (v) { setState(() => project!.musicVolume=v); _saveSoon(); }),
    Card(child: ListTile(leading: Icon(recording ? Icons.mic : Icons.mic_none, color: recording ? Colors.red : null), title: Text(recording ? 'Recording voice-over…' : project!.voiceoverPath == null ? 'Record voice-over' : 'Voice-over recorded'), subtitle: const Text('Record narration directly into this project'), trailing: FilledButton.tonal(onPressed: _toggleVoiceover, child: Text(recording ? 'Stop' : 'Record')))),
    if (project!.voiceoverPath != null) _slider('Voice-over volume', project!.voiceoverVolume, 0, 2, (v) { setState(() => project!.voiceoverVolume=v); _saveSoon(); }),
    const SizedBox(height: 8), OutlinedButton.icon(onPressed: activeClip == null ? null : _extractAudio, icon: const Icon(Icons.audio_file_outlined), label: const Text('Extract audio from selected clip')),
    const Text('Export mixes clip audio, background music and voice-over. Use only audio you own or are licensed to use.'),
  ]);
  Future<void> _extractAudio() async {
    final destination = await repository.saveVoiceoverPath(project!.id);
    final output = destination.replaceAll('voiceover_', 'extracted_');
    try { await exporter.extractAudio(activeClip!.path, output); await Share.shareXFiles(<XFile>[XFile(output)], text: 'Audio extracted with Connectly Video Studio'); _message('Audio extracted successfully.'); }
    catch (e) { _message('Audio extraction failed: $e'); }
  }
  Widget _captionTools() => ListView(padding: const EdgeInsets.all(14), children: <Widget>[
    FilledButton.tonalIcon(onPressed: _addSubtitle, icon: const Icon(Icons.add), label: const Text('Add subtitle line')),
    const SizedBox(height: 8), const Text('Subtitles are burned into the final video during export. Use the start and end times in seconds.'),
    for (final item in project!.subtitles) Card(child: ListTile(title: Text(item.text), subtitle: Text('${_formatTime(item.start)} – ${_formatTime(item.end)}'), trailing: IconButton(onPressed: () { setState(() => project!.subtitles.remove(item)); _saveSoon(); }, icon: const Icon(Icons.delete_outline)))),
    if (project!.subtitles.isEmpty) const Padding(padding: EdgeInsets.all(22), child: Center(child: Text('No subtitle lines added.'))),
  ]);
  Widget _exportTools() => ListView(padding: const EdgeInsets.all(14), children: <Widget>[
    _dropdown('Resolution', project!.outputResolution, const <String>['480x854','720x1280','1080x1920','1080x1080','1280x720','1920x1080','2560x1440','3840x2160'], (v) { setState(() => project!.outputResolution=v); _saveSoon(); }),
    _dropdown('Frame rate', '${project!.outputFps} fps', const <String>['24 fps','25 fps','30 fps','60 fps'], (v) { setState(() => project!.outputFps=int.parse(v.split(' ').first)); _saveSoon(); }),
    _dropdown('Quality', project!.outputQuality, const <String>['standard','high','ultra'], (v) { setState(() => project!.outputQuality=v); _saveSoon(); }),
    const SizedBox(height: 12),
    if (exporting) Column(children: <Widget>[LinearProgressIndicator(value: progress), const SizedBox(height: 8), Text('$stage · ${(progress*100).round()}%'), TextButton.icon(onPressed: () async { await exporter.cancel(); }, icon: const Icon(Icons.cancel_outlined), label: const Text('Cancel export'))])
    else FilledButton.icon(onPressed: _export, icon: const Icon(Icons.movie_creation_outlined), label: const Text('Export video')),
    if (outputPath != null) Card(child: Column(children: <Widget>[const ListTile(leading: Icon(Icons.check_circle, color: Colors.green), title: Text('Export complete'), subtitle: Text('Saved in Connectly Camera collection')), ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share video'), onTap: _shareExport), ListTile(leading: const Icon(Icons.play_circle_outline), title: const Text('Publish to Moments'), onTap: _publishMoment)])),
    const SizedBox(height: 12), const Text('Export uses the local FFmpeg processing engine. Encoding speed and available codecs depend on the device, operating system, architecture and media source.'),
  ]);

  Widget _dropdown(String label, String value, List<String> values, ValueChanged<String> changed) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: DropdownButtonFormField<String>(value: value, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true), items: values.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: exporting ? null : (v) { if (v != null) changed(v); }));
  Widget _slider(String label, double value, double min, double max, ValueChanged<double> changed) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Row(children: <Widget>[Expanded(child: Text(label)), Text(value.toStringAsFixed(2))]), Slider(value: value.clamp(min,max).toDouble(), min: min, max: max, onChanged: exporting ? null : changed)]);
  String _formatTime(double seconds) { final s=seconds.isFinite?seconds.clamp(0,86400):0; final minutes=s~/60; final rest=s-minutes*60; return '$minutes:${rest.toStringAsFixed(1).padLeft(4,'0')}'; }
}

class _StoredDrawingPainter extends CustomPainter {
  _StoredDrawingPainter(this.encoded, this.fallbackColor, this.fallbackWidth);
  final String encoded;
  final Color fallbackColor;
  final double fallbackWidth;
  @override void paint(Canvas canvas, Size size) {
    try {
      final decoded = jsonDecode(encoded);
      final strokes = <Map<String, dynamic>>[];
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
        strokes.addAll(decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
      } else if (decoded is List) {
        strokes.add(<String, dynamic>{'points': decoded, 'color': fallbackColor.value, 'width': fallbackWidth});
      }
      for (final stroke in strokes) {
        final points = (stroke['points'] as List<dynamic>? ?? const <dynamic>[]).whereType<List<dynamic>>().toList();
        if (points.length < 2) continue;
        final path = Path();
        for (var i = 0; i < points.length; i++) {
          final point = points[i]; if (point.length < 2) continue;
          final offset = Offset((point[0] as num).toDouble() * size.width, (point[1] as num).toDouble() * size.height);
          if (i == 0) path.moveTo(offset.dx, offset.dy); else path.lineTo(offset.dx, offset.dy);
        }
        canvas.drawPath(path, Paint()..color = Color((stroke['color'] as num?)?.toInt() ?? fallbackColor.value)..strokeWidth = ((stroke['width'] as num?)?.toDouble() ?? fallbackWidth)..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke);
      }
    } catch (_) {}
  }
  @override bool shouldRepaint(covariant _StoredDrawingPainter oldDelegate) => oldDelegate.encoded != encoded || oldDelegate.fallbackColor != fallbackColor || oldDelegate.fallbackWidth != fallbackWidth;
}

class _DrawingPreviewPainter extends CustomPainter {
  _DrawingPreviewPainter(this.points, this.color, this.width, this.strokes);
  final List<List<double>> points;
  final Color color;
  final double width;
  final List<Map<String, dynamic>> strokes;
  @override void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      final decoded = (stroke['points'] as List<dynamic>? ?? const <dynamic>[]).whereType<List<dynamic>>().toList();
      if (decoded.length < 2) continue;
      final path = Path();
      for (var i=0;i<decoded.length;i++) { final point=Offset((decoded[i][0] as num).toDouble()*size.width,(decoded[i][1] as num).toDouble()*size.height); if(i==0)path.moveTo(point.dx,point.dy);else path.lineTo(point.dx,point.dy); }
      canvas.drawPath(path, Paint()..color=Color((stroke['color'] as num?)?.toInt() ?? color.value)..strokeWidth=((stroke['width'] as num?)?.toDouble() ?? width)..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round..style=PaintingStyle.stroke);
    }
    if (points.length < 2) return;
    final path=Path();
    for (var i=0;i<points.length;i++) { final p=Offset(points[i][0]*size.width,points[i][1]*size.height); if(i==0)path.moveTo(p.dx,p.dy);else path.lineTo(p.dx,p.dy); }
    canvas.drawPath(path, Paint()..color=color..strokeWidth=width..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round..style=PaintingStyle.stroke);
  }
  @override bool shouldRepaint(covariant _DrawingPreviewPainter oldDelegate) => true;
}
