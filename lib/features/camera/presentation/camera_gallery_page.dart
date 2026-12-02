import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../data/camera_media_repository.dart';

class CameraGalleryPage extends StatefulWidget {
  const CameraGalleryPage({super.key});
  @override State<CameraGalleryPage> createState() => _CameraGalleryPageState();
}
class _CameraGalleryPageState extends State<CameraGalleryPage> {
  final CameraMediaRepository _repository = CameraMediaRepository();
  List<FileSystemEntity> _files = <FileSystemEntity>[];
  bool _loading = true;
  @override void initState() { super.initState(); unawaited(_load()); }
  Future<void> _load() async { try { _files = await _repository.recentMedia(); } catch (_) {} if (mounted) setState(() => _loading = false); }
  bool _isVideo(FileSystemEntity file) => const <String>{'mp4','mov','m4v'}.contains(file.path.split('.').last.toLowerCase());
  Future<void> _open(FileSystemEntity file) async {
    if (_isVideo(file)) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CameraVideoViewer(path: file.path)));
    } else if (mounted) {
      await showDialog<void>(context: context, builder: (dialogContext) => Dialog(child: InteractiveViewer(child: Image.file(File(file.path), fit: BoxFit.contain))));
    }
  }
  Future<void> _share(FileSystemEntity file) async { await Share.shareXFiles(<XFile>[XFile(file.path)], text: 'Created with Connectly Camera'); }
  Future<void> _delete(FileSystemEntity file) async { final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Delete capture?'), content: const Text('This removes the saved copy from Connectly Camera.'), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete'))])); if (yes == true) { await file.delete(); await _load(); } }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Camera gallery'),
        leading: IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back)),
        actions: <Widget>[IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _files.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.photo_library_outlined, size: 58, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(height: 12),
                        const Text('Your captures will appear here.'),
                        const SizedBox(height: 18),
                        FilledButton.icon(onPressed: () => context.push('/camera'), icon: const Icon(Icons.camera_alt_outlined), label: const Text('Open camera')),
                      ],
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(14),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    childAspectRatio: .82,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: _files.length,
                  itemBuilder: (context, index) {
                    final file = _files[index];
                    final video = _isVideo(file);
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            child: InkWell(
                              onTap: () => _open(file),
                              child: Stack(
                                fit: StackFit.expand,
                                children: <Widget>[
                                  Container(
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                    child: video
                                        ? const Icon(Icons.play_circle_outline, size: 56)
                                        : Image.file(File(file.path), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
                                  ),
                                  if (video) const Align(alignment: Alignment.center, child: Icon(Icons.play_circle_fill, size: 42, color: Colors.white)),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                            child: Text(file.path.split(Platform.pathSeparator).last, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              IconButton(visualDensity: VisualDensity.compact, onPressed: () => _share(file), icon: const Icon(Icons.share_outlined, size: 19)),
                              IconButton(visualDensity: VisualDensity.compact, onPressed: () => _delete(file), icon: const Icon(Icons.delete_outline, size: 19)),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }

}

class _CameraVideoViewer extends StatefulWidget { const _CameraVideoViewer({required this.path}); final String path; @override State<_CameraVideoViewer> createState() => _CameraVideoViewerState(); }
class _CameraVideoViewerState extends State<_CameraVideoViewer> {
  late final VideoPlayerController _controller;
  @override void initState() { super.initState(); _controller = VideoPlayerController.file(File(widget.path)); unawaited(_controller.initialize().then((_) { if (mounted) setState(() {}); })); }
  @override void dispose() { unawaited(_controller.dispose()); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Video capture')), body: Center(child: _controller.value.isInitialized ? AspectRatio(aspectRatio: _controller.value.aspectRatio, child: Stack(alignment: Alignment.center, children: <Widget>[VideoPlayer(_controller), IconButton.filled(onPressed: () { setState(() { _controller.value.isPlaying ? _controller.pause() : _controller.play(); }); }, icon: Icon(_controller.value.isPlaying ? Icons.pause : Icons.play_arrow))])) : const CircularProgressIndicator()));
}
