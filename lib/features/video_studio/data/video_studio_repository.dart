import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../domain/video_studio_models.dart';

class VideoStudioRepository {
  Future<Directory> get _root async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'Connectly Video Studio'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> projectDirectory(String id) async {
    final dir = Directory(p.join((await _root).path, 'Projects', id));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<VideoStudioProject> createProject() async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final project = VideoStudioProject(id: id, title: 'Untitled Video');
    await saveProject(project);
    return project;
  }

  Future<void> saveProject(VideoStudioProject project) async {
    project.updatedAt = DateTime.now();
    final dir = await projectDirectory(project.id);
    await File(p.join(dir.path, 'project.json')).writeAsString(jsonEncode(project.toJson()), flush: true);
  }

  Future<VideoStudioProject?> loadProject(String id) async {
    final file = File(p.join((await projectDirectory(id)).path, 'project.json'));
    if (!await file.exists()) return null;
    return VideoStudioProject.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
  }

  Future<List<VideoStudioProject>> recentProjects() async {
    final parent = Directory(p.join((await _root).path, 'Projects'));
    if (!await parent.exists()) return <VideoStudioProject>[];
    final projects = <VideoStudioProject>[];
    await for (final entity in parent.list(followLinks: false)) {
      if (entity is! Directory) continue;
      try {
        final file = File(p.join(entity.path, 'project.json'));
        if (await file.exists()) projects.add(VideoStudioProject.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>));
      } catch (_) {}
    }
    projects.sort((a,b) => (b.updatedAt ?? DateTime(2000)).compareTo(a.updatedAt ?? DateTime(2000)));
    return projects.take(30).toList();
  }

  Future<List<StudioClip>> importVideos(String projectId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp4','mov','m4v','mkv','webm','avi','3gp','3g2','ts','m2ts','flv','wmv','mpeg','mpg','ogv'],
      allowMultiple: true,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return <StudioClip>[];
    final dir = await projectDirectory(projectId);
    final mediaDir = Directory(p.join(dir.path, 'media'));
    await mediaDir.create(recursive: true);
    final clips = <StudioClip>[];
    for (final picked in result.files) {
      final sourcePath = picked.path;
      if (sourcePath == null) continue;
      final source = File(sourcePath);
      if (!await source.exists()) continue;
      final digest = sha1.convert(utf8.encode('${source.path}:${source.lengthSync()}:${DateTime.now().microsecondsSinceEpoch}')).toString().substring(0, 12);
      final destination = File(p.join(mediaDir.path, '${digest}_${p.basename(picked.name)}'));
      await source.copy(destination.path);
      final probe = await FFprobeKit.getMediaInformation(destination.path);
      final info = probe.getMediaInformation();
      final props = info?.getAllProperties() ?? <String, dynamic>{};
      final streams = (props['streams'] as List<dynamic>? ?? const <dynamic>[]).whereType<Map<dynamic, dynamic>>();
      final hasVideo = streams.any((s) => s['codec_type'] == 'video');
      if (!hasVideo) { await destination.delete(); continue; }
      final hasAudio = streams.any((s) => s['codec_type'] == 'audio');
      final duration = double.tryParse(info?.getDuration() ?? '') ?? 0.0;
      if (duration <= 0) { await destination.delete(); continue; }
      clips.add(StudioClip(
        id: digest, path: destination.path, name: picked.name,
        duration: duration, trimEnd: duration > 0 ? duration : null,
        hasAudio: hasAudio,
      ));
    }
    return clips;
  }

  Future<StudioClip?> importVideoPath(String projectId, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;
    final dir = await projectDirectory(projectId);
    final mediaDir = Directory(p.join(dir.path, 'media'));
    await mediaDir.create(recursive: true);
    final digest = sha1.convert(utf8.encode('${source.path}:${await source.length()}:${DateTime.now().microsecondsSinceEpoch}')).toString().substring(0, 12);
    final destination = File(p.join(mediaDir.path, '${digest}_${p.basename(source.path)}'));
    await source.copy(destination.path);
    final probe = await FFprobeKit.getMediaInformation(destination.path);
    final info = probe.getMediaInformation();
    final props = info?.getAllProperties() ?? <String, dynamic>{};
    final streams = (props['streams'] as List<dynamic>? ?? const <dynamic>[]).whereType<Map<dynamic, dynamic>>();
    if (!streams.any((stream) => stream['codec_type'] == 'video')) { await destination.delete(); return null; }
    final duration = double.tryParse(info?.getDuration() ?? '') ?? 0.0;
    if (duration <= 0) { await destination.delete(); return null; }
    return StudioClip(id: digest, path: destination.path, name: p.basename(source.path),
      duration: duration, trimEnd: duration,
      hasAudio: streams.any((stream) => stream['codec_type'] == 'audio'));
  }

  Future<String> importAudioPath(String projectId, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) throw const FileSystemException('The current music file is no longer available.');
    final dir = await projectDirectory(projectId);
    final mediaDir = Directory(p.join(dir.path, 'media'));
    await mediaDir.create(recursive: true);
    final destination = File(p.join(mediaDir.path, 'music_${DateTime.now().microsecondsSinceEpoch}${p.extension(source.path)}'));
    await source.copy(destination.path);
    return destination.path;
  }

  Future<String> importAudio(String projectId) async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio, allowMultiple: false, withData: false);
    if (result == null || result.files.isEmpty || result.files.single.path == null) return '';
    final source = File(result.files.single.path!);
    if (!await source.exists()) return '';
    final dir = await projectDirectory(projectId);
    final mediaDir = Directory(p.join(dir.path, 'media'));
    await mediaDir.create(recursive: true);
    final destination = File(p.join(mediaDir.path, 'audio_${DateTime.now().microsecondsSinceEpoch}${p.extension(source.path)}'));
    await source.copy(destination.path);
    return destination.path;
  }

  Future<String> createPreviewProxyPath(String projectId, String sourcePath) async {
    final dir = Directory(p.join((await projectDirectory(projectId)).path, 'preview_cache'));
    await dir.create(recursive: true);
    final stat = await File(sourcePath).stat();
    final digest = sha1.convert(utf8.encode('$sourcePath:${stat.size}:${stat.modified.microsecondsSinceEpoch}')).toString().substring(0, 16);
    return p.join(dir.path, 'preview_$digest.mp4');
  }

  Future<String> createExportPath(String projectId) async {
    final dir = Directory(p.join((await projectDirectory(projectId)).path, 'exports'));
    await dir.create(recursive: true);
    return p.join(dir.path, 'connectly_${DateTime.now().millisecondsSinceEpoch}.mp4');
  }

  Future<String> saveVoiceoverPath(String projectId, {String extension = '.m4a'}) async {
    final dir = Directory(p.join((await projectDirectory(projectId)).path, 'audio'));
    await dir.create(recursive: true);
    return p.join(dir.path, 'voiceover_${DateTime.now().millisecondsSinceEpoch}$extension');
  }
}
