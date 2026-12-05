# Connectly dependency and native-license follow-up

The source bundle already contains `pubspec.lock` and `assets/licenses/dependencies/LICENSE_INDEX.md`. CI enforces the lockfile and the dependency-lock workflow now commits generated package license inventory changes.

Remaining owner actions:

1. Run the GitHub Actions Flutter CI and Android Release workflows after importing this source update. Confirm the Android AAB, three ABI-split release APKs, R8 mapping and signature checks.
2. Inspect the exact `com.antonkarpenko:ffmpeg-kit-full:2.2.3` Android AAR selected by `ffmpeg_kit_flutter_new_full` 2.5.8. The versioned 2.5.8 documentation does not document an Android `NOTICE.txt`/`LICENSES/` bundle; do not assume one exists or fabricate it. Obtain an authoritative per-component native license/source inventory before public distribution.
3. Inspect the exact iOS/macOS framework archives and Linux/Windows bundles used by any shipped desktop targets. Copy unmodified `NOTICE.txt` and `LICENSES/` files only where they actually exist; otherwise prepare and review an authoritative alternative inventory.
4. Verify the actual FFmpeg linkage form on each shipped platform. Supply the LGPL corresponding source, application code needed for relinking, replacement/relinking instructions and installation information where required. Obtain qualified legal review before public distribution.
5. Verify native notice and source obligations for WebRTC, SQLCipher, Firebase and other bundled native dependencies.
6. For iOS/macOS CocoaPods builds, set the exact framework archive SHA-256 variables required by the workflow.

The Android CI workflow intentionally separates build artifact generation from public distribution clearance: the missing native FFmpeg notice check is visible and non-blocking for CI artifact production, but public distribution remains blocked.
