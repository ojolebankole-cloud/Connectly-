import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_macos/camera_macos.dart' as macos_camera;
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/camera_rules.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});
  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  CameraController? _controller;
  macos_camera.CameraMacOSController? _macController;
  List<CameraDescription> _cameras = <CameraDescription>[];
  List<macos_camera.CameraMacOSDevice> _macCameras = <macos_camera.CameraMacOSDevice>[];
  int _cameraIndex = 0;
  bool _initializing = true, _recording = false, _busy = false;
  bool _videoMode = false;
  bool _recordingPaused = false;
  bool _frameStreaming = false;
  bool _focusSupported = false;
  bool _flashSupported = false;
  bool _zoomSupported = false;
  bool _focusLocked = false;
  bool _orientationRequestPending = false;
  int _streamFrameCount = 0;
  int _lastStreamUiUpdateMs = 0;
  final List<String> _recordingSegments = <String>[];
  DeviceOrientation? _lockedOrientation;
  FlashMode _flashMode = FlashMode.off;
  int _timerSeconds = 0, _countdown = 0;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1;
  String _filter = 'Original';
  double _beauty = 0;
  String _backgroundEffect = 'Off';
  Timer? _countdownTimer, _recordTimer;
  int _recordSeconds = 0;
  String? _macRecordingPath;
  String? _error;

  bool get _isMac => !kIsWeb && Platform.isMacOS;
  bool get _isWindows => !kIsWeb && Platform.isWindows;
  bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); unawaited(_initialize()); }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel(); _recordTimer?.cancel();
    final controller = _controller;
    if (controller != null) {
      if (_frameStreaming) unawaited(controller.stopImageStream());
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isMac) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _frameStreaming = false;
      _orientationRequestPending = false;
      unawaited(controller.dispose()); _controller = null;
    } else if (state == AppLifecycleState.resumed && _cameras.isNotEmpty) {
      unawaited(_resumeCamera());
    }
  }

  Future<void> _initialize() async {
    try {
      if (_isMac) {
        _macCameras = await macos_camera.CameraMacOS.instance.listDevices(deviceType: macos_camera.CameraMacOSDeviceType.video);
        if (_macCameras.isEmpty) throw Exception('No camera was found. Connect a camera and try again.');
      } else {
        if (!_isMobile && !_isWindows) throw Exception('Camera capture is not supported on this platform.');
        _cameras = await availableCameras();
        if (_cameras.isEmpty) throw Exception('No camera was found. Connect a camera and try again.');
        _cameraIndex = _cameras.indexWhere((camera) => camera.lensDirection == CameraLensDirection.back);
        if (_cameraIndex < 0) _cameraIndex = 0;
        await _initializeSelectedCamera();
      }
    } catch (error) { _error = _friendlyError(error); }
    if (mounted) setState(() => _initializing = false);
  }

  Future<void> _resumeCamera() async {
    try {
      await _initializeSelectedCamera();
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    }
  }

  Future<void> _initializeSelectedCamera() async {
    if (_cameras.isEmpty) return;
    final previous = _controller; _controller = null;
    await previous?.dispose();
    final controller = CameraController(_cameras[_cameraIndex], ResolutionPreset.high, enableAudio: true);
    _controller = controller;
    await controller.initialize();
    try {
      final minZoom = await controller.getMinZoomLevel();
      final maxZoom = await controller.getMaxZoomLevel();
      if (minZoom.isFinite && maxZoom.isFinite && maxZoom >= minZoom) {
        _minZoom = minZoom; _maxZoom = maxZoom; _zoom = minZoom;
        _zoomSupported = maxZoom > minZoom;
      } else { _minZoom = 1; _maxZoom = 1; _zoom = 1; _zoomSupported = false; }
    } catch (_) { _minZoom = 1; _maxZoom = 1; _zoom = 1; _zoomSupported = false; }
    _focusSupported = false;
    _focusLocked = false;
    _flashSupported = false;
    _frameStreaming = false;
    _lockedOrientation = null;
    try { await controller.setFocusMode(FocusMode.auto); _focusSupported = true; } catch (_) { /* Backend/driver does not expose focus controls. */ }
    try { await controller.setFlashMode(FlashMode.off); _flashSupported = true; } catch (_) { /* Flash is optional and commonly absent on webcams. */ }
    if (mounted) setState(() {});
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.toLowerCase().contains('permission')) return 'Camera or microphone permission was denied. Allow access in your device settings.';
    return text.replaceFirst('Exception: ', '');
  }

  Future<void> _switchCamera() async {
    if (_busy || _recording) return;
    setState(() => _busy = true);
    try {
      if (_isMac) {
        if (_macCameras.length > 1) {
          _cameraIndex = (_cameraIndex + 1) % _macCameras.length;
          _macController = null;
          if (mounted) setState(() {});
        }
      } else if (_cameras.length > 1) {
        _cameraIndex = (_cameraIndex + 1) % _cameras.length;
        await _initializeSelectedCamera();
      }
    } catch (error) { _showError(_friendlyError(error)); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _chooseBeauty() async {
    var value = _beauty;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('Soft glow · ${(value * 100).round()}%', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Slider(value: value, onChanged: (next) => update(() => value = next)),
                const Text('A gentle whole-frame softening preview. It does not perform face recognition or isolate skin.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    setState(() => _beauty = value);
                    Navigator.pop(sheetContext);
                  },
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _chooseBackground() async {
    final options = <String>['Off', 'Warm light', 'Cool glow', 'Sunset'];
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((value) => ListTile(
            title: Text(value),
            trailing: value == _backgroundEffect ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(sheetContext, value),
          )).toList(),
        ),
      ),
    );
    if (selected != null && mounted) setState(() => _backgroundEffect = selected);
  }

  Future<void> _cycleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = _flashMode == FlashMode.off ? FlashMode.auto : _flashMode == FlashMode.auto ? FlashMode.always : FlashMode.off;
    try { await controller.setFlashMode(next); if (mounted) setState(() => _flashMode = next); }
    catch (error) { if (mounted) setState(() => _flashSupported = false); _showError('This camera or driver does not expose flash/torch control.'); }
  }

  Future<void> _setZoom(double value) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || !_zoomSupported) return;
    final target = value.clamp(_minZoom, _maxZoom).toDouble();
    try { await controller.setZoomLevel(target); if (mounted) setState(() => _zoom = target); }
    catch (_) { if (mounted) setState(() => _zoomSupported = false); _showError('Zoom is unavailable with the active camera driver.'); }
  }

  Future<void> _focusAt(Offset localPosition, Size previewSize) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || !_focusSupported || _recording) return;
    if (previewSize.width <= 0 || previewSize.height <= 0) return;
    final point = Offset(
      (localPosition.dx / previewSize.width).clamp(0.0, 1.0).toDouble(),
      (localPosition.dy / previewSize.height).clamp(0.0, 1.0).toDouble(),
    );
    try {
      await controller.setFocusMode(_focusLocked ? FocusMode.locked : FocusMode.auto);
      await controller.setFocusPoint(point);
    } catch (_) {
      if (mounted) setState(() => _focusSupported = false);
      _showError('Tap-to-focus is not supported by this camera driver.');
    }
  }

  Future<void> _toggleFrameStreaming() async {
    if (_recording) { _showError('Stop recording before starting a live frame stream.'); return; }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isMac) return;
    try {
      if (_frameStreaming) {
        await controller.stopImageStream();
        if (mounted) setState(() => _frameStreaming = false);
      } else {
        _streamFrameCount = 0;
        await controller.startImageStream((CameraImage frame) {
          _streamFrameCount++;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastStreamUiUpdateMs >= 1000 && mounted) {
            _lastStreamUiUpdateMs = now;
            setState(() {});
          }
        });
        if (mounted) setState(() => _frameStreaming = true);
      }
    } catch (_) {
      if (mounted) setState(() => _frameStreaming = false);
      _showError('Live frame streaming is not supported by this camera backend or driver.');
    }
  }

  Future<void> _syncCaptureOrientation(Orientation orientation) async {
    if (_isMac || _orientationRequestPending) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = orientation == Orientation.landscape
        ? DeviceOrientation.landscapeLeft
        : DeviceOrientation.portraitUp;
    if (_lockedOrientation == target) return;
    _orientationRequestPending = true;
    try {
      await controller.lockCaptureOrientation(target);
      _lockedOrientation = target;
    } catch (_) {
      // Windows camera_windows currently has no sensor-orientation API. Keep the
      // preview responsive to the app window and let the capture backend retain
      // its native orientation rather than claiming a hardware rotation.
    } finally {
      _orientationRequestPending = false;
    }
  }

  Future<void> _pauseResumeRecording() async {
    if (!_recording || _busy || _isMac) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _busy = true);
    try {
      if (_isWindows) {
        if (!_recordingPaused) {
          final segment = await controller.stopVideoRecording();
          _recordingSegments.add(segment.path);
          _recordTimer?.cancel();
        } else {
          await controller.startVideoRecording();
          _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
            if (_recordSeconds >= CameraRules.maxVideoSeconds) { timer.cancel(); unawaited(_stopRecording()); }
            else if (mounted) setState(() => _recordSeconds++);
          });
        }
      } else if (!_recordingPaused) {
        await controller.pauseVideoRecording();
        _recordTimer?.cancel();
      } else {
        await controller.resumeVideoRecording();
        _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (_recordSeconds >= CameraRules.maxVideoSeconds) { timer.cancel(); unawaited(_stopRecording()); }
          else if (mounted) setState(() => _recordSeconds++);
        });
      }
      if (mounted) setState(() => _recordingPaused = !_recordingPaused);
    } catch (_) {
      _showError('Pause/resume is not available for this camera session. Recording is still active.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<String> _joinWindowsRecordingSegments(List<String> paths) async {
    if (paths.length == 1) return paths.single;
    final directory = await getTemporaryDirectory();
    final listPath = '${directory.path}${Platform.pathSeparator}connectly_concat_${DateTime.now().microsecondsSinceEpoch}.txt';
    final output = '${directory.path}${Platform.pathSeparator}connectly_recording_${DateTime.now().microsecondsSinceEpoch}.mp4';
    String quote(String path) => "file '${path.replaceAll('\\', '/').replaceAll("'", "'\\''")}'";
    await File(listPath).writeAsString(paths.map(quote).join('\n'), flush: true);
    final session = await FFmpegKit.executeWithArguments(<String>[
      '-y', '-hide_banner', '-f', 'concat', '-safe', '0', '-i', listPath,
      '-c', 'copy', '-movflags', '+faststart', output,
    ]);
    final code = await session.getReturnCode();
    await File(listPath).delete().catchError((_) => File(listPath));
    if (!ReturnCode.isSuccess(code) || !await File(output).exists()) {
      throw Exception('Could not join paused recording segments: ${(await session.getOutput()) ?? 'video encoder unavailable'}');
    }
    for (final path in paths) { await File(path).delete().catchError((_) => File(path)); }
    return output;
  }

  Future<void> _capture() async {
    if (_busy || _recording) return;
    if (_timerSeconds > 0) {
      setState(() => _countdown = _timerSeconds);
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_countdown <= 1) { timer.cancel(); if (mounted) setState(() => _countdown = 0); unawaited(_captureNow()); }
        else if (mounted) setState(() => _countdown--);
      });
      return;
    }
    await _captureNow();
  }

  Future<void> _captureNow() async {
    setState(() => _busy = true);
    try {
      String? path;
      if (_isMac) {
        if (_macController == null) throw Exception('Camera is still initializing.');
        final file = await _macController!.takePicture();
        if (file?.bytes != null) {
          final temp = await getTemporaryDirectory();
          final output = File('${temp.path}${Platform.pathSeparator}connectly_${DateTime.now().microsecondsSinceEpoch}.jpg');
          await output.writeAsBytes(file!.bytes!, flush: true); path = output.path;
        }
      } else {
        final controller = _controller;
        if (controller == null || !controller.value.isInitialized) throw Exception('Camera is not ready.');
        path = (await controller.takePicture()).path;
      }
      if (path != null && mounted) unawaited(context.push<void>('/camera/editor', extra: <String, dynamic>{'path': path, 'video': false, 'filter': _filter, 'beauty': _beauty, 'background': _backgroundEffect}));
    } catch (error) { _showError(_friendlyError(error)); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggleRecording() async {
    if (_busy) return;
    if (!_recording && _frameStreaming) {
      try { await _controller?.stopImageStream(); } catch (_) {}
      _frameStreaming = false;
    }
    if (_recording) { await _stopRecording(); return; }
    setState(() => _busy = true);
    try {
      if (_isMac) {
        if (_macController == null) throw Exception('Camera is still initializing.');
        final temp = await getTemporaryDirectory();
        final path = '${temp.path}${Platform.pathSeparator}connectly_${DateTime.now().microsecondsSinceEpoch}.mp4';
        _macRecordingPath = path;
        await _macController!.recordVideo(url: path, maxVideoDuration: (CameraRules.maxVideoSeconds + 5).toDouble(), onVideoRecordingFinished: (file, exception) {
          if (exception != null) _showError(exception.toString());
          if (mounted) setState(() => _recording = false);
        });
      } else {
        final controller = _controller;
        if (controller == null || !controller.value.isInitialized) throw Exception('Camera is not ready.');
        _recordingSegments.clear();
        await controller.startVideoRecording();
      }
      if (mounted) setState(() { _recording = true; _recordingPaused = false; _recordSeconds = 0; });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_recordSeconds >= CameraRules.maxVideoSeconds) { timer.cancel(); unawaited(_stopRecording()); }
        else if (mounted) setState(() => _recordSeconds++);
      });
    } catch (error) { _showError(_friendlyError(error)); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordTimer?.cancel(); setState(() => _busy = true);
    try {
      String? path;
      if (_isMac) {
        if (_macController == null) throw Exception('Camera is no longer available.');
        final file = await _macController!.stopVideoRecording();
        path = _macRecordingPath;
        if (path != null && file?.bytes != null) { await File(path).writeAsBytes(file!.bytes!, flush: true); }
      } else {
        final controller = _controller;
        if (controller == null) throw Exception('Camera is no longer available.');
        if (!_recordingPaused) {
          final finalSegment = await controller.stopVideoRecording();
          _recordingSegments.add(finalSegment.path);
        }
        path = _isWindows && _recordingSegments.isNotEmpty
            ? await _joinWindowsRecordingSegments(_recordingSegments)
            : (_recordingSegments.isNotEmpty ? _recordingSegments.single : null);
      }
      if (path != null && mounted) unawaited(context.push<void>('/camera/editor', extra: <String, dynamic>{'path': path, 'video': true, 'filter': _filter, 'beauty': _beauty, 'background': _backgroundEffect}));
    } catch (error) { _showError(_friendlyError(error)); }
    if (mounted) setState(() { _recording = false; _recordingPaused = false; _busy = false; });
  }

  void _showError(String message) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))); }

  Widget _preview() {
    if (_isMac) {
      return macos_camera.CameraMacOSView(
        key: ValueKey('mac-camera-$_cameraIndex-${_videoMode ? 'video' : 'photo'}'),
        deviceId: _macCameras.isEmpty ? null : _macCameras[_cameraIndex].deviceId,
        fit: BoxFit.cover,
        cameraMode: _videoMode ? macos_camera.CameraMacOSMode.video : macos_camera.CameraMacOSMode.photo,
        pictureFormat: macos_camera.PictureFormat.jpeg,
        onCameraInizialized: (controller) { _macController = controller; if (mounted) setState(() {}); },
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return const Center(child: CircularProgressIndicator());
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _focusSupported ? (details) => _focusAt(details.localPosition, size) : null,
        child: CameraPreview(controller),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Camera'),
        actions: <Widget>[
          IconButton(tooltip: 'Camera gallery', onPressed: () => context.push('/camera/gallery'), icon: const Icon(Icons.photo_library_outlined)),
          if (!_isMac) IconButton(tooltip: _frameStreaming ? 'Stop frame stream' : 'Start frame stream', onPressed: (_busy || _recording) ? null : _toggleFrameStreaming, icon: Icon(_frameStreaming ? Icons.sensors_off : Icons.sensors, color: _frameStreaming ? Colors.greenAccent : Colors.white)),
          if (!_isMac) IconButton(tooltip: _focusLocked ? 'Unlock autofocus' : 'Lock focus', onPressed: (!_focusSupported || _recording) ? null : () async { final next = !_focusLocked; try { await _controller?.setFocusMode(next ? FocusMode.locked : FocusMode.auto); if (mounted) setState(() => _focusLocked = next); } catch (_) { if (mounted) setState(() => _focusSupported = false); _showError('Manual focus mode is not supported by this camera.'); } }, icon: Icon(_focusLocked ? Icons.center_focus_strong : Icons.center_focus_weak, color: Colors.white)),
          IconButton(tooltip: 'Beauty soft glow', onPressed: _recording ? null : _chooseBeauty, icon: const Icon(Icons.face_retouching_natural, color: Colors.white)),
          IconButton(tooltip: 'Background colour effect', onPressed: _recording ? null : _chooseBackground, icon: const Icon(Icons.gradient, color: Colors.white)),
          IconButton(
            tooltip: _timerSeconds == 0 ? 'Timer off' : 'Timer ${_timerSeconds}s',
            onPressed: (_recording || _videoMode) ? null : () => setState(() => _timerSeconds = _timerSeconds == 0 ? 3 : _timerSeconds == 3 ? 5 : _timerSeconds == 5 ? 10 : 0),
            icon: Icon(_timerSeconds == 0 ? Icons.timer_outlined : Icons.timer, color: Colors.white),
          ),
        ],
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : Column(
                  children: <Widget>[
                    Expanded(
                      child: OrientationBuilder(
                        builder: (context, orientation) {
                          unawaited(_syncCaptureOrientation(orientation));
                          return Center(
                        child: AspectRatio(
                          aspectRatio: _isMac ? 4 / 3 : (_controller?.value.aspectRatio ?? 4 / 3),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                if (!_isMac && _filter != 'Original')
                                  _FilteredCameraPreview(filter: _filter, child: _preview())
                                else
                                  _preview(),
                                if (_beauty > 0)
                                  Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.white.withOpacity(_beauty * .10)))),
                                if (_backgroundEffect != 'Off')
                                  Positioned.fill(child: IgnorePointer(child: _BackgroundTint(effect: _backgroundEffect))),
                                if (_countdown > 0)
                                  Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(24),
                                      decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                      child: Text('$_countdown', style: const TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.bold)),
                                    ),
                                  ),
                                if (_recording)
                                  Positioned(top: 16, left: 16, child: _RecordingPill(seconds: _recordSeconds, paused: _recordingPaused)),
                                if (_frameStreaming)
                                  Positioned(top: 16, right: 16, child: Chip(avatar: const Icon(Icons.sensors, size: 16), label: Text('LIVE · $_streamFrameCount frames'), visualDensity: VisualDensity.compact)),
                                if (_busy)
                                  const Positioned.fill(child: ColoredBox(color: Colors.black26, child: Center(child: CircularProgressIndicator()))),
                              ],
                            ),
                          ),
                        ),
                      );
                        },
                      ),
                    ),
                    if (!_isMac && _zoomSupported && _maxZoom > _minZoom)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        child: Row(
                          children: <Widget>[
                            const Icon(Icons.zoom_out, color: Colors.white70, size: 18),
                            Expanded(child: Slider(value: _zoom.clamp(_minZoom, _maxZoom).toDouble(), min: _minZoom, max: _maxZoom, onChanged: _setZoom, activeColor: color.primary)),
                            const Icon(Icons.zoom_in, color: Colors.white70, size: 18),
                          ],
                        ),
                      ),
                    SizedBox(
                      height: 70,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        children: CameraRules.filters.map((filter) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: ChoiceChip(label: Text(filter), selected: _filter == filter, onSelected: (_) => setState(() => _filter = filter)),
                        )).toList(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          IconButton.filledTonal(onPressed: _switchCamera, iconSize: 26, icon: const Icon(Icons.cameraswitch_outlined), tooltip: 'Switch camera'),
                          if (_recording && !_isMac) IconButton.filledTonal(onPressed: _busy ? null : _pauseResumeRecording, icon: Icon(_recordingPaused ? Icons.play_arrow : Icons.pause), tooltip: _recordingPaused ? 'Resume recording' : 'Pause recording') else const SizedBox(width: 44),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  ChoiceChip(label: const Text('PHOTO'), selected: !_videoMode, onSelected: _recording ? null : (_) => setState(() => _videoMode = false)),
                                  const SizedBox(width: 8),
                                  ChoiceChip(label: const Text('VIDEO'), selected: _videoMode, onSelected: _recording ? null : (_) => setState(() => _videoMode = true)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              GestureDetector(
                                onTap: _videoMode ? _toggleRecording : _capture,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 4),
                                    color: _recording ? Colors.red : Colors.white24,
                                  ),
                                  child: Center(
                                    child: Container(
                                      width: _recording ? 26 : 52,
                                      height: _recording ? 26 : 52,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(_recording ? 7 : 40),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          IconButton.filledTonal(
                            onPressed: (_isMac || (!_flashSupported && _isWindows)) ? null : _cycleFlash,
                            iconSize: 26,
                            icon: Icon(_flashMode == FlashMode.off ? Icons.flash_off : _flashMode == FlashMode.auto ? Icons.flash_auto : Icons.flash_on),
                            tooltip: _flashSupported ? 'Flash / torch' : 'Flash unavailable on this camera',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _errorView() => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 54), const SizedBox(height: 16), Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)), const SizedBox(height: 18), FilledButton(onPressed: () { setState(() { _error = null; _initializing = true; }); unawaited(_initialize()); }, child: const Text('Try again'))])));
}

class _FilteredCameraPreview extends StatelessWidget {
  const _FilteredCameraPreview({required this.filter, required this.child});
  final String filter;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final matrix = switch (filter) {
      'Warm' => const <double>[1.08,0,0,0,12, 0,1.0,0,0,3, 0,0,.88,0,-8, 0,0,0,1,0],
      'Cool' => const <double>[.92,0,0,0,-5, 0,1.0,0,0,0, 0,0,1.12,0,10, 0,0,0,1,0],
      'Mono' => const <double>[.2126,.7152,.0722,0,0, .2126,.7152,.0722,0,0, .2126,.7152,.0722,0,0, 0,0,0,1,0],
      'Vintage' => const <double>[.9,.1,0,0,12, .05,.85,.1,0,5, 0,.12,.75,0,-8, 0,0,0,1,0],
      'Dream' => const <double>[1.08,0,0,0,12, 0,1.05,0,0,8, 0,0,1.08,0,12, 0,0,0,1,0],
      'Vivid' => const <double>[1.25,-.08,-.08,0,0, -.05,1.2,-.05,0,0, -.05,-.05,1.2,0,0, 0,0,0,1,0],
      'Fade' => const <double>[.86,0,0,0,28, 0,.86,0,0,28, 0,0,.86,0,28, 0,0,0,1,0],
      _ => const <double>[1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0],
    };
    return ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
  }
}

class _BackgroundTint extends StatelessWidget {
  const _BackgroundTint({required this.effect});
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

class _RecordingPill extends StatelessWidget {
  const _RecordingPill({required this.seconds, this.paused = false});
  final int seconds;
  final bool paused;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(color: paused ? Colors.orange : Colors.red, borderRadius: BorderRadius.circular(20)), child: Text('${paused ? 'Ⅱ' : '●'}  ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}${paused ? ' PAUSED' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)));
}
