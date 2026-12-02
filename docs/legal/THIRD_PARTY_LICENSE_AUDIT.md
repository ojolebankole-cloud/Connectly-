# Connectly Third-Party Software Licence Register — Release Audit
**App version:** 2.1.0 | **Developer:** Koledev

This register is based on the dependency declarations in `pubspec.yaml` and existing notices. It is not a final licence clearance: `pubspec.lock` is absent from the supplied bundle, generated package license inventory is absent, and exact native binary notices are not fully populated. Resolve dependencies on the release toolchain and regenerate evidence before shipping.

## Declared direct dependencies and current audit state

| Component | Declared version/constraint | Purpose | Licence status in bundle |
|---|---:|---|---|
| Flutter / Dart SDK | Flutter >=3.38.1; CI 3.38.10 | App framework/runtime | Include Flutter/Dart notices via generated SDK/package notices |
| Supabase Flutter | 2.18.3 | Auth, database, realtime, storage | Exact transitive inventory pending |
| Riverpod | 2.6.1 | State management | Verify from resolved package |
| go_router | 14.8.1 | Navigation | Verify from resolved package |
| flutter_secure_storage | 11.2.0 | Secure local secrets | Verify native notices for Android/iOS |
| file_picker | 8.1.7 | System document selection | Verify native notices |
| camera / camera_windows / camera_macos | 0.11.2+1 / 0.2.6+5 / 0.1.1 | Camera | Verify native notices by shipped platform |
| flutter_webrtc | 1.7.0 | Voice/video calls | Audit bundled WebRTC binaries and notices |
| ffmpeg_kit_flutter_new_full | 2.5.8 | Media processing | LGPL-3.0 notice present; exact native notices/source/relinking evidence remains a release blocker |
| firebase_core / firebase_messaging | ^4.15.2 / ^16.7.1 | Firebase integration | Verify resolved Google/Firebase SDK terms and platform privacy behaviour |
| flutter_local_notifications | 22.3.3 | Local notifications | BSD-3-Clause noted; regenerate exact resolved notices |
| record | 6.2.1 | Audio recording | Verify native notices |
| just_audio / audio_service | 0.10.6 / 0.18.19 | Audio playback/service | Verify resolved package/native notices |
| audio_metadata_reader / media_metadata | ^1.8.1 / ^2.2.2 | Media metadata | MIT noted in source register; verify resolved versions |
| audio_service_win / audio_service_mpris | ^0.1.0 / ^0.2.1 | Desktop media controls | MIT noted in source register; verify resolved versions |
| sqflite_sqlcipher / cryptography | ^3.4.1 / ^2.7.0 | Encrypted local journal | Audit SQLCipher native distribution/licence and notices |
| flutter_quill / extensions | 11.4.2 / 11.0.0 | Rich text editor | Verify package and bundled dependency notices |
| pdf / printing / pdfrx | 3.11.3 / 5.14.2 / 2.4.8 | PDF generation/viewing | Verify transitive and native notices |
| Other direct packages | See `pubspec.yaml` | Utilities, media, UI, parsing | Must be captured by generated inventory |

## Required release process
1. On the pinned Flutter 3.38.10 environment run `flutter pub get`; commit `pubspec.lock`.
2. Run `python tool/collect_package_licenses.py` after dependency resolution and commit `assets/licenses/dependencies/` including `LICENSE_INDEX.md`.
3. Run the dependency and platform verification scripts in the Android and iOS release workflows.
4. Extract the exact `LICENSES/` and `NOTICE.txt` from the actual FFmpegKit Android AAR and iOS framework archive used by the lockfile. Verify build configuration, LGPL compliance, source offer and relinking method; include required source/relink materials where applicable.
5. Audit WebRTC, SQLCipher, Firebase and all native plugins for bundled native binaries and required notices.
6. Keep an SBOM and source archive/relinking instructions for LGPL-covered components.
7. Re-run this audit whenever dependencies or native binaries change.

## Known state
- `assets/licenses/ffmpeg/LGPL-3.0.txt` and `GPL-3.0.txt` are present.
- `assets/licenses/dependencies/LICENSE_INDEX.md` is missing.
- `pubspec.lock` is missing.
- `assets/licenses/ffmpeg/native/<platform>/NOTICE.txt` must be checked for actual content; the source package describes these exact native notices as required.
- The in-app Open Source Licenses page links to generated notices, but the inventory cannot be considered complete until the above tasks pass.
