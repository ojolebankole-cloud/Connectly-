import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../data/camera_media_repository.dart';
import '../domain/camera_rules.dart';

class CameraEditorPage extends StatefulWidget {
  const CameraEditorPage({super.key, required this.path, required this.video, this.initialFilter = 'Original', this.beauty = 0, this.backgroundEffect = 'Off'});
  final String path;
  final bool video;
  final String initialFilter;
  final double beauty;
  final String backgroundEffect;
  @override
  State<CameraEditorPage> createState() => _CameraEditorPageState();
}

class _CameraEditorPageState extends State<CameraEditorPage> {
  final GlobalKey _previewKey = GlobalKey();
  final CameraMediaRepository _repository = CameraMediaRepository();
  VideoPlayerController? _videoController;
  String _filter = 'Original';
  final List<_CameraText> _texts = <_CameraText>[];
  final List<_CameraSticker> _stickers = <_CameraSticker>[];
  final List<Offset> _currentLine = <Offset>[];
  final List<List<Offset>> _lines = <List<Offset>>[];
  bool _drawing = false, _saving = false;
  File? _savedFile;

  @override
  void initState() { super.initState(); _filter = widget.initialFilter; if (widget.video) unawaited(_initializeVideo()); }
  Future<void> _initializeVideo() async {
    final controller = VideoPlayerController.file(File(widget.path)); _videoController = controller;
    try { await controller.initialize(); await controller.setLooping(true); if (mounted) setState(() {}); } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video preview unavailable: $error'))); }
  }
  @override
  void dispose() { unawaited(_videoController?.dispose() ?? Future<void>.value()); super.dispose(); }

  Future<void> _addText() async {
    final input = TextEditingController();
    final text = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(title: const Text('Add text'), content: TextField(controller: input, autofocus: true, maxLength: 100, decoration: const InputDecoration(hintText: 'Write something…')), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dialogContext, input.text.trim()), child: const Text('Add'))]));
    input.dispose();
    if (text != null && text.isNotEmpty && mounted) setState(() => _texts.add(_CameraText(text, Offset(.5, .5))));
  }
  Future<void> _addSticker() async {
    final sticker = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.all(18), child: Wrap(spacing: 18, runSpacing: 18, children: CameraRules.stickers.map((value) => InkWell(onTap: () => Navigator.pop(context, value), child: Text(value, style: const TextStyle(fontSize: 34)))).toList()))));
    if (sticker != null && mounted) setState(() => _stickers.add(_CameraSticker(sticker, const Offset(.5, .38))));
  }

  ColorFilter _filterMatrix(String filter) {
    final matrix = switch (filter) {
      'Warm' => const <double>[1.08,0,0,0,12, 0,1,0,0,3, 0,0,.88,0,-8, 0,0,0,1,0],
      'Cool' => const <double>[.92,0,0,0,-5, 0,1,0,0,0, 0,0,1.12,0,10, 0,0,0,1,0],
      'Mono' => const <double>[.2126,.7152,.0722,0,0, .2126,.7152,.0722,0,0, .2126,.7152,.0722,0,0, 0,0,0,1,0],
      'Vintage' => const <double>[.9,.1,0,0,12, .05,.85,.1,0,5, 0,.12,.75,0,-8, 0,0,0,1,0],
      'Dream' => const <double>[1.08,0,0,0,12, 0,1.05,0,0,8, 0,0,1.08,0,12, 0,0,0,1,0],
      'Vivid' => const <double>[1.25,-.08,-.08,0,0, -.05,1.2,-.05,0,0, -.05,-.05,1.2,0,0, 0,0,0,1,0],
      'Fade' => const <double>[.86,0,0,0,28, 0,.86,0,0,28, 0,0,.86,0,28, 0,0,0,1,0],
      _ => const <double>[1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0],
    };
    return ColorFilter.matrix(matrix);
  }

  Future<File> _renderPhoto() async {
    final boundary = _previewKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) throw Exception('The preview is not ready yet.');
    final ui.Image image = await boundary.toImage(pixelRatio: 2.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw Exception('Could not render the edited image.');
    return _repository.saveBytes(data.buffer.asUint8List(), extension: 'png');
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final file = widget.video ? await _repository.saveFile(widget.path, video: true) : await _renderPhoto();
      if (!mounted) return;
      setState(() => _savedFile = file);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.video ? 'Video saved to Connectly Camera. Video overlays and filters are preview-only in this release.' : 'Edited photo saved to Connectly Camera.')));
    } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $error'))); }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _share() async {
    try {
      final file = _savedFile ?? (widget.video ? File(widget.path) : await _renderPhoto());
      if (!widget.video && _savedFile == null) setState(() => _savedFile = file);
      await Share.shareXFiles(<XFile>[XFile(file.path)], text: 'Created with Connectly Camera');
    } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share media: $error'))); }
  }

  Widget _previewContent() {
    final Widget media = widget.video
        ? (_videoController?.value.isInitialized == true
            ? FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: _videoController!.value.size.width,
                  height: _videoController!.value.size.height,
                  child: VideoPlayer(_videoController!),
                ),
              )
            : const Center(child: CircularProgressIndicator()))
        : Image.file(
            File(widget.path),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white, size: 48),
            ),
          );

    return ColorFiltered(
      colorFilter: _filterMatrix(_filter),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          media,
          ..._stickers.map((item) => Positioned(
            left: item.position.dx * MediaQuery.sizeOf(context).width * .82,
            top: item.position.dy * MediaQuery.sizeOf(context).height * .52,
            child: GestureDetector(
              onPanUpdate: (details) => setState(() => item.position += Offset(
                details.delta.dx / MediaQuery.sizeOf(context).width,
                details.delta.dy / MediaQuery.sizeOf(context).height,
              )),
              child: Text(item.value, style: const TextStyle(fontSize: 42)),
            ),
          )),
          ..._texts.map((item) => Positioned(
            left: item.position.dx * MediaQuery.sizeOf(context).width * .82,
            top: item.position.dy * MediaQuery.sizeOf(context).height * .52,
            child: GestureDetector(
              onPanUpdate: (details) => setState(() => item.position += Offset(
                details.delta.dx / MediaQuery.sizeOf(context).width,
                details.delta.dy / MediaQuery.sizeOf(context).height,
              )),
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(8)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  child: Text(item.text, style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    shadows: <Shadow>[Shadow(blurRadius: 4, color: Colors.black)],
                  )),
                ),
              ),
            ),
          )),
          if (widget.beauty > 0)
            IgnorePointer(child: ColoredBox(color: Colors.white.withOpacity(widget.beauty * .10))),
          if (widget.backgroundEffect != 'Off')
            IgnorePointer(child: _EditorBackgroundTint(effect: widget.backgroundEffect)),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: _drawing ? (details) => setState(() => _currentLine.add(details.localPosition)) : null,
              onPanUpdate: _drawing ? (details) => setState(() => _currentLine.add(details.localPosition)) : null,
              onPanEnd: _drawing ? (_) => setState(() {
                if (_currentLine.length > 1) _lines.add(List<Offset>.from(_currentLine));
                _currentLine.clear();
              }) : null,
              child: CustomPaint(painter: _DrawingPainter(_lines, _currentLine)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Edit your capture'),
        actions: <Widget>[
          IconButton(tooltip: 'Add text', onPressed: _addText, icon: const Icon(Icons.text_fields)),
          IconButton(tooltip: 'Stickers', onPressed: _addSticker, icon: const Icon(Icons.emoji_emotions_outlined)),
          IconButton(tooltip: _drawing ? 'Stop drawing' : 'Draw', onPressed: () => setState(() => _drawing = !_drawing), icon: Icon(_drawing ? Icons.brush : Icons.draw)),
          IconButton(tooltip: 'Undo drawing', onPressed: _lines.isEmpty ? null : () => setState(() => _lines.removeLast()), icon: const Icon(Icons.undo)),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: RepaintBoundary(
                key: _previewKey,
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        _previewContent(),
                        if (widget.video && _videoController?.value.isInitialized == true)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: IconButton.filled(
                              onPressed: () {
                                final controller = _videoController!;
                                setState(() {
                                  if (controller.value.isPlaying) {
                                    controller.pause();
                                  } else {
                                    controller.play();
                                  }
                                });
                              },
                              icon: Icon(_videoController!.value.isPlaying ? Icons.pause : Icons.play_arrow),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 66,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: CameraRules.filters.map((filter) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: ChoiceChip(
                  label: Text(filter),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
              )).toList(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Row(
              children: <Widget>[
                Expanded(child: OutlinedButton.icon(onPressed: _saving ? null : _share, icon: const Icon(Icons.share_outlined), label: const Text('Share'))),
                const SizedBox(width: 12),
                Expanded(child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download_done),
                  label: Text(_savedFile == null ? 'Save' : 'Saved'),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

}

class _EditorBackgroundTint extends StatelessWidget {
  const _EditorBackgroundTint({required this.effect});
  final String effect;
  @override Widget build(BuildContext context) {
    final colors = switch (effect) {
      'Warm light' => <Color>[Colors.orange.withOpacity(.20), Colors.amber.withOpacity(.04)],
      'Cool glow' => <Color>[Colors.cyan.withOpacity(.18), Colors.blue.withOpacity(.04)],
      'Sunset' => <Color>[Colors.deepOrange.withOpacity(.20), Colors.pink.withOpacity(.08)],
      _ => <Color>[Colors.transparent, Colors.transparent],
    };
    return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)));
  }
}

class _CameraText { _CameraText(this.text, this.position); final String text; Offset position; }
class _CameraSticker { _CameraSticker(this.value, this.position); final String value; Offset position; }
class _DrawingPainter extends CustomPainter {
  _DrawingPainter(this.lines, this.current);
  final List<List<Offset>> lines; final List<Offset> current;
  @override void paint(Canvas canvas, Size size) { final paint = Paint()..color = Colors.white..strokeWidth = 5..strokeCap = StrokeCap.round..style = PaintingStyle.stroke; for (final line in <List<Offset>>[...lines, current]) { for (var i = 1; i < line.length; i++) { canvas.drawLine(line[i - 1], line[i], paint); } } }
  @override bool shouldRepaint(covariant _DrawingPainter oldDelegate) => true;
}
