# Exact FFmpegKit native notices — release gate

The platform subdirectories must contain the unmodified `NOTICE.txt` and complete `LICENSES/` directory from the native artifacts resolved by `ffmpeg_kit_flutter_new_full` **2.5.8**:

- Android: exact AAR's root `NOTICE.txt` and `LICENSES/`.
- iOS: exact release XCFramework ZIP's root `NOTICE.txt` and `LICENSES/`.
- macOS: exact release XCFramework ZIP's root `NOTICE.txt` and `LICENSES/`.
- Linux: exact bundle's `ffmpeg-kit/LICENSES/NOTICE.txt` and full `LICENSES/` tree.
- Windows: preserve the exact bundle's `LICENSES/NOTICE.txt` and full `LICENSES/` tree; the plugin also installs a copy beside the executable under `licenses/ffmpeg_kit_flutter_new_full/`.

Do not write or reconstruct these files from a generic library list. They identify the precise libraries, versions, license texts and source URLs in the shipped binaries. Use `tool/collect_ffmpeg_licenses.sh` with each platform's exact extracted directory, setting `FFMPEG_PLATFORM` to the corresponding platform name. Then run `tool/verify_ffmpeg_distribution.sh`.

The checked-in `README.md` placeholders in platform directories intentionally cause the release gate to fail until the exact binary notices are collected. This repository must not claim full LGPL distribution compliance before this gate and the platform-specific relinking/source/installation-information review are complete.
