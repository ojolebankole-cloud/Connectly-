# Connectly dependency management and native plugin compatibility

## Toolchain contract

- Minimum Flutter: **3.50.1**
- Minimum Dart: **3.14.0**
- Dependency-lock generation SDK: **Flutter 3.50.1 / Dart 3.14.0**
- Commit `pubspec.lock` because Connectly is an application, not a reusable Dart package.
- Direct dependencies are declared in `pubspec.yaml` using explicit version constraints. The committed `pubspec.lock` records the exact resolved versions. Review dependency changes deliberately.
- CI and release workflows use `flutter pub get --enforce-lockfile`; dependency changes must be deliberate and accompanied by an updated lockfile.

## Direct dependency pins

The current direct versions are retained from the reviewed project manifest, with one compatibility correction: `camera_windows` is pinned to `0.2.6+5`, whose release notes explicitly set Flutter 3.38 / Dart 3.10 as its minimum. The full exact list is in `pubspec.yaml`.

Do not upgrade all dependencies together. For each update:
1. Change only the relevant direct constraint(s).
2. Run the dependency-lock workflow.
3. Review `dependency-resolution.txt` and `dependency-graph.json`.
4. Download and commit the generated `pubspec.lock`.
5. Review the package changelogs and native platform requirements.
6. Run analysis, tests and platform builds in the separate validation phase.

## Native plugin/platform review

| Package | Platform role | Compatibility notes |
|---|---|---|
| `ffmpeg_kit_flutter_new_full` 2.5.8 | Android, iOS, macOS, Windows x64, Linux x64 | Requires Android API 24+, iOS 14+, macOS 10.15+, Windows 10 x64 and Linux x64. Connectly currently targets Android API 24, iOS 15 and macOS 10.15, so the declared targets meet these package minima. |
| `camera_windows` 0.2.6+5 | Windows camera implementation | Release notes specify Flutter 3.38 / Dart 3.10 minimum. The Windows implementation is incomplete for orientation, pause/resume recording, flash/focus controls and frame streaming; do not promise those Windows-only capabilities as fully supported. |
| `camera_macos` 0.1.1 | macOS camera implementation | Requires macOS 10.15 or later. Connectly's macOS deployment target is 10.15. |
| `video_player_win` 3.3.2 | Windows video playback | Windows-only implementation used alongside `video_player`; media codec availability depends on Windows Media Foundation/system codecs. |
| `just_audio_windows` 0.2.4 | Windows audio playback | Windows-only implementation of `just_audio`; uses WinRT MediaPlayer and C++20. |
| `flutter_webrtc` 1.7.0 | Android, iOS and desktop/web targets | Native WebRTC SDKs are platform-specific. Permissions, camera/microphone capture and ICE/TURN configuration still require platform configuration and runtime verification. |
| `flutter_secure_storage` 11.2.0 | Android, iOS, macOS, Windows, Linux, web | Uses platform secure storage; web and desktop security models differ. Do not treat it as a substitute for encrypting the Journal database or attachments. |
| `pdfrx` 2.4.8 | Android, iOS, Windows, macOS, Linux, web | Uses PDFium/native assets. Windows builds require Developer Mode for the package's symlink-based native build step. |
| `flutter_quill_extensions` 11.0.0 | Android, iOS, desktop and web | Brings image-picker and video-player platform requirements transitively; ensure the corresponding native permission declarations remain present. |

The package-level support matrix is not a substitute for actual device/OS acceptance testing. The dependency resolver and build phase must verify the exact transitive native artifacts selected by the lockfile.

## FFmpeg choice

Connectly uses `ffmpeg_kit_flutter_new_full` **2.5.8**, not the `-gpl` package. The package documentation describes this variant as the Full package excluding the GPL-only codecs `x264`, `x265`, `xvidcore` and `vid.stab`. Its plugin license is LGPL-3.0. The package documents FFmpeg 8.1.2 and support for Android, iOS, macOS, Windows x64 and Linux x64.

The Video Studio exporter uses native FFmpeg operations including AAC audio output, `libopenh264` video encoding and hardware encoder fallbacks. Keep the Full non-GPL package unless a deliberate codec audit justifies a change. Do not switch to the GPL variant as a casual dependency upgrade.

### LGPL distribution and relinking

The repository now includes the LGPL-3.0 and GPL-3.0 license texts and an FFmpeg notice register. That alone is **not** a completed LGPL release bundle. The exact native `LICENSES/NOTICE.txt` from each platform artifact must be copied into `assets/licenses/ffmpeg/native/<platform>/`.

The pinned `ffmpeg_kit_flutter_new_full` 2.5.8 versioned documentation describes the Windows native notice bundle, but does not document an equivalent Android AAR `NOTICE.txt`/`LICENSES/` bundle. Its Android Maven dependency is `com.antonkarpenko:ffmpeg-kit-full:2.2.3`. Do not assume the notice bundle exists or fabricate it. The Android build workflow permits build artifacts while keeping the strict native notice check as a visible, non-passing public-distribution follow-up. The collector can be used only when an authoritative artifact root actually contains both files:

```bash
FFMPEG_PLATFORM=android FFMPEG_AAR_PATH=/path/to/ffmpeg-kit-full-2.2.3.aar ./tool/collect_ffmpeg_licenses.sh
FFMPEG_PLATFORM=ios FFMPEG_ARTIFACT_DIR=/path/to/extracted/ios/artifact ./tool/collect_ffmpeg_licenses.sh
```

Repeat for every platform actually distributed. The exact notice identifies the native libraries, their versions, licenses and corresponding source locations. Preserve those references.

Before release, inspect the actual Android `.so` and Apple frameworks to establish whether each platform uses a suitable shared-library mechanism. If LGPL section 4(d)(1) is not met, provide Minimal Corresponding Source and Corresponding Application Code in a form that lets recipients relink the application with a modified compatible FFmpeg library under section 4(d)(0), plus Installation Information where section 4(e) requires it. Do not claim compliance based only on the Dart package's `LGPL-3.0` badge.

The Windows plugin installs its license directory next to the executable; ensure packaging preserves `licenses/ffmpeg_kit_flutter_new_full/` beside the Windows executable.

For iOS/macOS CocoaPods downloads, the package supports archive checksum verification through `FFMPEG_KIT_IOS_SHA256` and `FFMPEG_KIT_MACOS_SHA256`. Record the checksum from the exact upstream release archive and supply it to CI as a repository variable; do not invent or reuse a checksum from a different package version.

## Dependency-lock workflow

A new manual GitHub Actions workflow named **Resolve and lock Flutter dependencies** uses Flutter 3.50.1 and produces:
- `pubspec.lock`
- `dependency-resolution.txt`
- `dependency-graph.json`

Download its `connectly-dependency-lock` artifact and commit `pubspec.lock` to the repository root. Do not commit `.dart_tool/` or the dependency cache.

Once the lockfile is committed, CI and release workflows enforce it and fail instead of silently selecting a different dependency graph.
