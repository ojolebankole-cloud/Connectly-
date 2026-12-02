import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class CameraMediaRepository {
  Future<Directory> _cameraDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory('${root.path}${Platform.pathSeparator}Connectly Camera');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> saveFile(String sourcePath, {required bool video}) async {
    final source = File(sourcePath);
    if (!await source.exists()) throw const FileSystemException('The captured file is no longer available.');
    final directory = await _cameraDirectory();
    final extension = sourcePath.contains('.') ? sourcePath.split('.').last.toLowerCase() : (video ? 'mp4' : 'jpg');
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    return source.copy('${directory.path}${Platform.pathSeparator}connectly_$stamp.$extension');
  }

  Future<File> saveBytes(Uint8List bytes, {String extension = 'png'}) async {
    final directory = await _cameraDirectory();
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    final file = File('${directory.path}${Platform.pathSeparator}connectly_$stamp.$extension');
    return file.writeAsBytes(bytes, flush: true);
  }

  Future<List<FileSystemEntity>> recentMedia({int limit = 60}) async {
    final directory = await _cameraDirectory();
    final files = await directory.list(followLinks: false).where((entity) => entity is File).toList();
    files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files.take(limit).toList();
  }

  Future<void> shareFile(String path, {String? text}) async {
    await Share.shareXFiles(<XFile>[XFile(path)], text: text ?? 'Created with Connectly Camera');
  }
}
