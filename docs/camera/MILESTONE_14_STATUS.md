# Connectly Camera — Milestone 14 Status

**Source implementation:** added to the supplied Connectly project (including its Aircob AI integration) and the Milestone 13 Music implementation.  
**Production acceptance:** pending dependency resolution, Flutter analysis/tests, native builds and physical-device camera testing.

## Implemented phases

- **14.1 Camera interface:** dedicated responsive camera screen, capture controls, mode switch, timer, filter strip, gallery entry and camera permissions.
- **14.2 Photo capture:** native still capture on Android/iOS/Windows and a macOS AVFoundation camera path.
- **14.3 Video recording:** native video recording with microphone audio where available; two-minute session guard.
- **14.4 Front/rear camera switching:** switches through enumerated camera devices; desktop selection uses available external/internal cameras.
- **14.5 Flash controls:** Off / Auto / On on supported mobile cameras. Desktop camera APIs do not expose a compatible flash control in this implementation.
- **14.6 Zoom controls:** native zoom range exposed where the camera plugin reports a range; unavailable controls are omitted or report unsupported.
- **14.7 Camera timer:** selectable countdown before still capture.
- **14.8 Photo filters:** Original, Warm, Cool, Mono, Vintage, Dream, Vivid and Fade. Photo filters are rendered into the saved edited image.
- **14.9 Video filters:** live preview filters. The original recorded video is retained; filter rendering is not encoded into the video file.
- **14.10 Colour effects:** colour-matrix presets and colour-wash overlays.
- **14.11 Beauty effects:** adjustable soft-glow treatment. This is a whole-frame softening overlay, not face detection, skin segmentation or identity-aware retouching.
- **14.12 Background effects:** warm/cool/sunset colour washes. These are overlays, not AI background removal, replacement or person segmentation.
- **14.13 Stickers:** built-in emoji sticker picker in the editor.
- **14.14 Text overlays:** add and drag text over a captured photo/video preview.
- **14.15 Drawing tools:** freehand white drawing, undo last stroke.
- **14.16 Capture previews:** review photo/video before saving or sharing; video preview uses the existing video_player stack.
- **14.17 Save and share:** local Connectly Camera collection under the app documents directory and native share sheet. Edited photos are saved as PNG; videos are copied without re-encoding.
- **14.18 Performance optimization:** high-resolution camera preset, one active controller, explicit lifecycle disposal/reinitialization, short preview pipeline, local file operations and bounded gallery listing.
- **14.19 Cross-platform capability probing:** active-camera zoom range validation, autofocus/flash capability probes, normalized tap-to-focus coordinates, guarded frame-stream start/stop, and driver-specific graceful fallbacks.
- **14.20 Orientation-aware capture requests:** app-window orientation changes request portrait/landscape capture locks on APIs that support them; unsupported Windows backends retain native capture orientation without crashing the preview.
- **14.21 Recording pause/resume:** native pause/resume is used on platforms that support it; Windows uses sequential recording segments and a local FFmpeg concat pass so the user can pause/resume without depending on the unsupported plugin API.

## Platform behaviour

- **Android/iOS:** `camera` plugin; device-specific front/rear, flash, zoom and recording capabilities apply. Android uses CameraX through the endorsed implementation; Android minSdk is 24 (required by the selected camera plugin), and iOS deployment target is 13.0.
- **Windows:** `camera_windows`; photo/video preview and capture are available through its supported API. The app now probes flash, autofocus, tap-to-focus, zoom and frame-stream capabilities per active device and disables controls after unsupported operations. Window-orientation changes request capture-orientation locks where the backend supports them; the current Windows backend does not implement device-orientation detection/capture-orientation controls. Pause/resume is provided as segmented recording: stop the current segment, start a new one on resume, then join compatible MP4 segments with FFmpeg when recording ends. The stock Windows plugin itself still documents native flash, focus, frame streaming and pause/resume as missing, so those hardware-level capabilities cannot be guaranteed by this app-layer update.
- **macOS:** `camera_macos` AVFoundation adapter; photo/video capture and camera selection are supported. Zoom is currently unavailable in the plugin's camera view path; flash depends on camera hardware.
- **Video effects:** filters, tint, soft glow, stickers, text and drawing are shown in the editor preview, but are not burned into the video file. A native video-rendering/export pipeline is not included in this milestone.
- **Beauty/background:** these are deliberately labelled visual overlays; this milestone does not claim AI face retouching or semantic background segmentation.
- **Photo export resolution:** the edited output is rendered from the on-screen editor preview at a 2.5× device-pixel ratio; this is not guaranteed to preserve the full native sensor resolution or original EXIF metadata.
- **Storage:** captures are private to Connectly's app documents directory. They are not automatically inserted into the device's public Photos/Gallery library or uploaded to Supabase.

## Dependencies

- `camera` for Android/iOS camera capture.
- `camera_windows` for Windows camera capture.
- `camera_macos` for macOS AVFoundation capture.
- Existing `video_player`, `path_provider`, and `share_plus` dependencies are reused.

## Required validation before release

1. Resolve dependencies with the project's supported Flutter/Dart toolchain.
2. Run `dart format`, `flutter analyze` and `flutter test`.
3. Build Android, iOS, Windows and macOS.
4. Test permission denial/recovery, camera switching, flash/zoom capability fallbacks, app background/resume, video audio, timer cancellation, storage and share sheet on real hardware.
5. Test long video recordings, orientation changes, external USB cameras and platform-specific codecs.
6. On Windows, validate segmented recording/concat on webcams with and without audio, and verify flash/focus/frame-stream/zoom capabilities against several UVC drivers. Native flash, focus, sensor orientation and frame streaming require a Windows backend that implements those Media Foundation/driver controls; the current stock plugin documents these as missing.

No Flutter SDK was available in the authoring environment, so none of the SDK-dependent commands or native builds above are reported as passed.


**Milestone 15 platform target update:** the later Video Studio dependency requires iOS 14.0, so the current project has raised the iOS deployment target from 13.0 to 14.0. The Milestone 14 camera plugin implementation itself is unchanged.
