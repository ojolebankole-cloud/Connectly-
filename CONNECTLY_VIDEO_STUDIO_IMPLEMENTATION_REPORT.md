# Connectly Video Studio — Implementation Report

## Summary

This update extends the existing Video Studio rather than replacing its architecture. It adds precision timeline splitting, editable vector drawing overlays, broader media import/preview compatibility, safer export profiles, hardware-encoder fallback, and an enforceable FFmpeg licence-release gate.

## Implemented

### 1. Playhead-accurate splitting
- The timeline now exposes a scrubber over the selected clip's actual source-time trim range.
- Split uses the decoded preview playhead timestamp in microseconds; it no longer assumes the midpoint.
- Cuts too close to either trim boundary are rejected with a user-facing explanation.
- The right-hand segment retains the source path, speed, rotation, crop, filter, volume, transition and audio metadata. The left segment ends at the exact split time.
- After a successful split, the new right-hand segment becomes selected while the preview remains on the same source file.
- Added a domain-level `StudioClip.splitAt` method and unit coverage for exact split time and retained edit properties.

### 2. Drawing and vector overlays
- Drawings are persisted as editable vector stroke data: normalized point arrays plus per-stroke ARGB colour and brush width.
- Added a 10-colour palette, four brush widths, pen and eraser tools.
- The eraser removes only the affected portions of strokes and retains the unaffected fragments as vector paths.
- Saved vector drawings can be reopened, edited and saved again without flattening their source data.
- Export rasterizes vector paths at the selected output dimensions. Legacy point-list drawing payloads remain readable and exportable.
- Drawing overlays retain their original timeline timing when reopened and edited.

### 3. Codec and preview compatibility
- Expanded supported import extensions to MP4, MOV, M4V, MKV, WebM, AVI, 3GP/3G2, TS/M2TS, FLV, WMV, MPEG/MPG and OGV.
- FFprobe continues to validate that each imported source has a readable video stream and positive duration.
- If the native `video_player` decoder cannot preview a source, Video Studio now attempts to create a lightweight H.264 preview proxy with FFmpeg. The imported original remains unchanged and is still used for export and source-time splitting.
- Preview proxies are cached inside each project and keyed to the source file's size and modification timestamp.

### 4. Export and hardware fallback
- Output is normalized to MP4 with H.264/AVC video, AAC audio, `yuv420p`, `avc1` tag and fast-start metadata.
- Output width/height are clamped to an encoder-safe range and made even for 4:2:0 encoding.
- Added 480p, 720p, 1080p, square, landscape, 1440p and 4K presets; output FPS is validated against supported presets.
- Bitrate and H.264 level are selected from output resolution, frame rate and quality setting.
- Platform encoder candidates remain Android MediaCodec, Apple VideoToolbox and Windows Media Foundation where applicable.
- Any failed hardware encode (except cancellation) removes the partial output and retries using the bundled `libopenh264` software H.264 encoder.
- Software fallback is slower and can use more battery/CPU; devices without a compatible decoder may still be unable to process a source.

### 5. FFmpeg licence distribution controls
- Existing Open-source Licenses UI links the FFmpegKit license register and platform notice locations; placeholder README files are not native notices.
- Added `assets/licenses/ffmpeg/native/README.md` and the strict `tool/verify_ffmpeg_distribution.sh` gate.
- The pinned 2.5.8 versioned package documentation documents the Windows native notice bundle, but does not document an equivalent Android/iOS/macOS/Linux bundle. Android CI therefore permits build artifact generation while keeping the native notice check visibly pending; iOS release remains strict.
- Updated `THIRD_PARTY_NOTICES.md` and README with the LGPL release gate and source/relinking requirements.

## Licence status — not release-cleared

The supplied repository did not contain the exact native FFmpegKit 2.5.8 notices or complete native `LICENSES/` folders; it contained placeholder README files. I did not invent or reconstruct those legal notices. The new verification script was run and correctly failed for missing native `NOTICE.txt` files.

Before distributing a binary, obtain an authoritative per-component native license/notice inventory for the exact FFmpegKit 2.5.8 artifacts. Do not assume the Android AAR has a `NOTICE.txt` or `LICENSES/` directory, and do not reconstruct one from a generic library list. The collector may be used only when the exact artifact actually contains both files:

- Android: inspect the exact `com.antonkarpenko:ffmpeg-kit-full:2.2.3` AAR; the pinned versioned documentation does not document a notice bundle.
- iOS/macOS: inspect the exact release XCFramework ZIP; do not assume a notice bundle unless it is present.
- Linux: inspect the exact resolved native bundle; the pinned 2.5.8 versioned documentation does not document a Linux notice bundle.
- Windows: exact Windows bundle `LICENSES/` directory; preserve the plugin-installed notices beside the executable as well.

Then run `tool/verify_ffmpeg_distribution.sh`. The native notices are necessary but not sufficient by themselves: the release owner must still verify the actual linkage method and provide the required corresponding source, relinking route, application code and installation information where applicable under LGPLv3. The current repository is deliberately marked as not release-cleared until those steps are completed.

## Validation performed

- `pubspec.yaml` and all GitHub Actions workflow YAML files parsed successfully.
- Bash syntax checks passed for the FFmpeg collection and verification scripts and the dependency setup verifier.
- Delimiter/string structural checks passed for the changed Dart source and test files.
- A local synthetic FFmpeg proxy test passed: a 2-second 640×360 test clip was converted to a 2-second 960×540 H.264 preview proxy.
- A local synthetic MP4 export test passed using the host FFmpeg `libx264` encoder: 1080×1920 constrained-baseline H.264, `yuv420p`, AAC audio.
- The FFmpeg distribution verifier was run and failed as expected because the exact platform notices are not present.

## Not run / not claimed

- Flutter and Dart SDKs are unavailable in this environment. `dart format`, `flutter analyze`, `flutter test`, and Android/iOS/macOS/Windows/Linux builds were not run.
- The host FFmpeg test used `libx264` as a command-pipeline analogue; it does not prove the exact bundled `libopenh264` build behaves identically.
- No physical-device codec matrix or real hardware encoder test was performed.
- No App Store / Play Store release binary was generated.
- FFmpeg legal distribution obligations are not complete until the exact native artifacts and platform relinking/source checks are supplied and verified.

## Changed files

- `lib/features/video_studio/domain/video_studio_models.dart`
- `lib/features/video_studio/data/video_studio_repository.dart`
- `lib/features/video_studio/data/video_studio_exporter.dart`
- `lib/features/video_studio/presentation/video_studio_pages.dart`
- `test/video_studio/video_studio_models_test.dart`
- `tool/verify_ffmpeg_distribution.sh`
- `assets/licenses/ffmpeg/native/README.md`
- `THIRD_PARTY_NOTICES.md`
- `README.md`
- `docs/video_studio/VIDEO_STUDIO_UPDATE.md`
- `.github/workflows/android-release.yml`
- `.github/workflows/ios-release.yml`
