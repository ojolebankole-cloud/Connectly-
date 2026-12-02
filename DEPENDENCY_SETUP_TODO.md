# Dependency setup — owner actions still required

These actions need access to the real Pub.dev resolver or the exact native release archives and cannot be truthfully completed from static source inspection alone.

1. Push this patch to the Connectly application repository.
2. Open GitHub Actions → **Resolve and lock Flutter dependencies** → Run workflow.
3. Download the `connectly-dependency-lock` artifact.
4. Add its `pubspec.lock` to the repository root and merge its `assets/licenses/dependencies/` directory into the same path in the repository. Commit both. Do not commit `dependency-resolution.txt` or `dependency-graph.json` unless desired for release records.
5. Obtain the exact FFmpegKit 2.5.8 native `LICENSES/` directory for Android and iOS from the native artifacts used by the build. Copy each with `tool/collect_ffmpeg_licenses.sh` using `FFMPEG_PLATFORM` and `FFMPEG_LICENSES_DIR`.
6. If desktop releases will ship, repeat for macOS, Windows and Linux. Preserve the Windows `licenses/ffmpeg_kit_flutter_new_full/` directory beside the executable.
7. For iOS/macOS CocoaPods installs, retrieve the SHA-256 checksum of the exact FFmpegKit framework archive from its release record and add `FFMPEG_KIT_IOS_SHA256` / `FFMPEG_KIT_MACOS_SHA256` as repository variables if those targets are shipped. The package supports checksum verification when these variables are supplied.
8. Before any store distribution, confirm the native linking type and supply the appropriate LGPL relinking materials or shared-library replacement mechanism. This needs inspection of the actual binaries and legal review; the source repository cannot certify it in advance.

No store credentials, signing keys or brand assets are needed for this dependency-management step.
