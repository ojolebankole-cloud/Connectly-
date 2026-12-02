# Milestone 15 — Connectly Video Studio

**Implementation status:** source implementation delivered in this milestone ZIP.  
**Production acceptance:** pending dependency resolution, Flutter analysis/tests, native builds, codec verification and real-device export testing on all four target platforms.

## Implemented phases

| Phase | Delivered implementation |
|---|---|
| 15.1 — Video editor interface | Responsive mobile editor and desktop split workspace, preview, timeline and editing tabs. |
| 15.2 — Media import | Multi-file video import from the platform picker, plus direct import from the private Connectly Camera collection. Imported media is copied into the project folder. |
| 15.3 — Timeline interface | Persistent multi-clip timeline with project metadata, clip duration and selected-clip controls. |
| 15.4 — Video trimming | Independent source in/out points per clip, applied during export. |
| 15.5 — Video splitting | Split the selected clip at the midpoint of its currently trimmed source range. Both resulting timeline clips refer to the same copied source file. |
| 15.6 — Clip merging | Multiple timeline clips are rendered into one continuous MP4 export, with optional transitions. This is a non-destructive timeline merge, not a separate intermediate-clip render command. |
| 15.7 — Clip arrangement | Drag-and-drop clip reordering. |
| 15.8 — Video cropping | Per-clip Original/Fit, vertical 9:16, square 1:1 and landscape 16:9 crop presets, then normalized to the project export canvas. |
| 15.9 — Video rotation | 0°, 90°, 180° and 270° rotation filters. |
| 15.10 — Playback speed | 0.25× through 4× speed with matching audio tempo processing. |
| 15.11 — Transitions | Cut, fade, wipe, slide and circle-open video transitions; corresponding short audio crossfades are applied. |
| 15.12 — Text overlays | Text rendered to transparent full-frame PNG overlays, with timing and normalized X/Y position controls. |
| 15.13 — Animated text | Fade-in animation for text/sticker overlay assets. More advanced keyframe, motion-path and per-character animation is not included. |
| 15.14 — Stickers | Built-in emoji sticker picker; sticker timing and position controls. |
| 15.15 — Filters | Original, Warm, Cool, Mono, Vintage, Vivid, Bright, Moody and Cinematic filter presets. |
| 15.16 — Colour adjustments | Per-clip brightness, contrast and saturation adjustments. |
| 15.17 — Music integration | Import an audio file or copy the currently playing local track from Connectly Music into the project. Apple catalogue/store references and external streaming URLs are not treated as downloadable audio. |
| 15.18 — Audio extraction | Extract the selected clip's audio to an AAC/M4A file using FFmpeg. |
| 15.19 — Voice-over recording | In-app microphone recording to AAC/M4A when supported, with WAV fallback and platform-aware permission handling through the record plugin. |
| 15.20 — Audio volume controls | Independent original clip, background music and voice-over volume controls, mixed during export. |
| 15.21 — Subtitles | Manual timed subtitle lines saved as SRT and burned into the final video using FFmpeg/libass. No automatic speech recognition or subtitle translation is included. |
| 15.22 — Export settings | 720×1280, 1080×1920, 1080×1080 and 1920×1080; 24/25/30/60 fps; Standard/High/Ultra bitrate profiles. |
| 15.23 — Export progress | FFmpeg statistics-based progress, current stage, cancellation and hardware-to-software encoder fallback. |
| 15.24 — Save edited videos | Project files and source assets stay in app-private Video Studio storage; finished MP4 is also copied into Connectly Camera's private collection. |
| 15.25 — Publish to Moments | Export-complete action opens the existing Moments composer with the exported video preselected. Existing Moments upload size and file-type rules still apply. |
| 15.26 — Performance and memory optimization | One export at a time, bounded 720p/1080p canvases, copied project media, one active preview controller, explicit disposal, audio mixing in FFmpeg and progress-driven export state. |

## Media engine and platform plan

The editor uses `ffmpeg_kit_flutter_new_full` **2.5.8**, the LGPL Full variant (not the Full-GPL package). It bundles FFmpeg 8.1.2/FFprobe and provides native bindings for Android, iOS, macOS and Windows x64. The export pipeline uses FFmpeg filter graphs for trim, speed, crop, rotation, colour, transitions, overlays, subtitles, audio mixing and MP4 output.

Encoder selection is capability-aware:

- Android: tries MediaCodec H.264, then falls back to the bundled OpenH264 software encoder.
- iOS/macOS: tries VideoToolbox H.264, then falls back to OpenH264.
- Windows: tries Media Foundation H.264, then falls back to OpenH264.

The project is not claiming these encoders have been verified on physical devices. The hardware encoder can be unavailable or reject a particular input/setting; the software fallback is intentionally retained. FFmpeg's actual demuxer, decoder, filter and encoder support still needs per-device testing.

### Minimum platform targets affected

- Android: API 24 (already the project's camera minimum).
- iOS: deployment target raised from 13.0 to **14.0** for the selected FFmpeg package.
- macOS: 10.15 (matches the selected package's minimum).
- Windows: Windows 10, x86_64 for the bundled FFmpeg runtime.

## Important limitations and release gates

1. **No SDK-dependent validation was run here.** The authoring environment has no Flutter/Dart SDK. `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, and Android/iOS/Windows/macOS builds remain outstanding.
2. **Codec compatibility must be tested independently.** Input formats may be readable on one platform but not another. Hardware encoders vary by device, driver, OS release and codec profile. The software fallback is CPU-intensive and can be slow on lower-end phones.
3. **The native FFmpeg runtime increases application download/install size.** Native binaries are bundled or fetched during platform builds; this is a deliberate trade-off for on-device editing without a paid cloud transcoding service.
4. **Large source files and long timelines can exhaust device storage or memory.** The editor copies imported source files into each project and currently does not provide proxy media, background export, resumable export or an automatic project storage quota.
5. **Split operation is midpoint-based.** It is not yet a playhead-accurate split at an arbitrary timeline cursor.
6. **Transitions use a fixed overlap policy.** Non-cut transitions use up to 0.5 seconds; cut transitions use a very short 0.01-second crossfade to keep the audio graph continuous.
7. **Text animation is fade-in only.** No keyframe editor, animated paths, animated sticker packs, motion tracking or per-letter animation.
8. **Stickers are emoji overlays.** There is no downloaded sticker marketplace or custom imported sticker pack browser in this milestone.
9. **Drawing is a single white freehand overlay.** Multiple brush sizes, colours, eraser and vector editability are not yet implemented.
10. **Subtitles are manual.** Users add text and start/end times; no automatic speech-to-text, waveform alignment, subtitle file import or translation.
11. **Music import uses local files.** A local track from Connectly Music is copied into the project; commercial catalogue tracks and external streaming URLs are not extracted or copied.
12. **Moments upload is subject to the existing 100 MB limit and current accepted video extensions.** Oversized exports must be reduced in export quality/resolution or trimmed before publishing.
13. **Exported videos are stored in Connectly Camera's private app collection.** They are not automatically added to the device's public Photos/Gallery library.
14. **The FFmpeg package's license notices must accompany platform distributions.** The chosen package is LGPL Full (without GPL-only codecs); review the bundled FFmpeg and third-party notices and satisfy LGPL relinking/source obligations for any modified LGPL components before distribution.
15. **Timeline preview is clip-focused, not a realtime final-composition monitor.** The selected source clip previews its crop/rotation/filter and timed overlays; transitions, music/voice-over mixing and the final subtitle render are composed during export. The exported file can then be previewed in the editor.
16. **No backend migration is required.** Projects, edit decisions, voice-over and imported media are local to the device. Only the final Moments upload uses the existing Supabase Moments implementation.

## Dependencies added

- `ffmpeg_kit_flutter_new_full: ^2.5.8` — LGPL FFmpeg/FFprobe processing for Android, iOS, macOS and Windows x64.
- `path: ^1.9.1` — project and media path handling.

Existing dependencies reused: `file_picker`, `video_player`, `video_player_win`, `path_provider`, `record`, `share_plus`, `crypto`, and the Connectly Music/Camera/Moments modules.

## Required validation checklist

- Resolve dependencies with the supported Flutter 3.29+ toolchain.
- Run `dart format`, `flutter analyze`, `flutter test`.
- Build Android arm64, iOS device/simulator, macOS arm64/x64 and Windows x64.
- Verify FFmpeg package downloads, native plugin registration, iOS 14 deployment target, macOS 10.15 and Windows DLL/license packaging.
- Test import of MP4/MOV/WebM and unsupported/corrupt files on each platform.
- Test audio/no-audio sources, variable frame rate, rotation metadata, portrait/landscape clips and mixed aspect ratios.
- Test all transitions, overlay PNG rendering, font availability, subtitle rendering, music/voice-over mixing and extracted audio.
- Test hardware encoder selection and software fallback on physical Android/iOS devices and representative Windows/macOS hardware.
- Test export cancellation, app backgrounding, low-storage conditions, long clips, memory pressure, output playback and Moments upload size limits.
