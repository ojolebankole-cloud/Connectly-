# Third-party notices

Connectly includes third-party software. This file is a starting notice register; the final release must also include the exact license/NOTICE files shipped with every resolved native binary.

## FFmpegKit Flutter Full

- Dart package: `ffmpeg_kit_flutter_new_full`
- Pinned package version: `2.5.8`
- FFmpeg version documented by this package release: `8.1.2`
- License: GNU Lesser General Public License v3.0 (LGPL-3.0)
- Variant: Full, excluding the GPL-only codec set (`x264`, `x265`, `xvidcore`, `vid.stab`).
- Package page: https://pub.dev/packages/ffmpeg_kit_flutter_new_full/versions/2.5.8
- Package source: https://github.com/sk3llo/ffmpeg_kit_flutter
- License texts included in `assets/licenses/ffmpeg/`: `LGPL-3.0.txt` and `GPL-3.0.txt`.

**Important:** FFmpeg and each bundled third-party library retain their own license terms. The versioned 2.5.8 package documentation explicitly describes the `LICENSES/` and `NOTICE.txt` bundle for Windows; it does not document an equivalent Android AAR bundle. The Android Maven dependency is `com.antonkarpenko:ffmpeg-kit-full:2.2.3`. Do not assume an Android notice exists or reconstruct one from a generic library list. A later 4.0.0-beta.1 changelog announces that Android AARs and other platform archives now carry native license notices; that is not the version pinned by Connectly, and Connectly must not silently upgrade to a prerelease to obtain them. The strict native notice and LGPL relinking/source gate therefore remains open for Android. The plugin does not automatically copy native notices into the Flutter app. See the [2.5.8 package documentation](https://pub.dev/packages/ffmpeg_kit_flutter_new_full/versions/2.5.8), [2.5.8 changelog](https://pub.dev/packages/ffmpeg_kit_flutter_new_full/versions/2.5.8/changelog), and [maintainer source repository](https://github.com/sk3llo/ffmpeg_kit_flutter).

## LGPL distribution and relinking release gate

Before publishing a binary containing FFmpegKit:

1. Obtain an authoritative per-component license/notice inventory for every shipped native artifact. For the pinned 2.5.8 Android AAR, the versioned package documentation does not document a native notice bundle; do not claim that one can be copied from the AAR unless the exact artifact is inspected and the files are actually present.
2. Copy only unmodified upstream files that actually exist into `assets/licenses/ffmpeg/native/<platform>/`. Where the pinned artifact supplies no notice bundle, the distribution gate remains open until a verified alternative inventory and corresponding source references are prepared.
3. Record the exact FFmpegKit release tag, FFmpeg version, build configuration, and source archive URLs identified by that `NOTICE.txt`. Do not substitute generic links for per-library source references.
4. Provide the LGPL-3.0 and GPL-3.0 license texts with each distributed copy. Surface the notice in an in-app Open Source Licenses screen or an equally prominent legal-notices location.
5. Confirm how each platform links FFmpegKit. If the platform uses a suitable shared-library mechanism, verify that users can replace the library with an interface-compatible modified build. If it is statically linked or otherwise does not satisfy LGPL section 4(d)(1), provide the Minimal Corresponding Source and Corresponding Application Code in a form that permits relinking under section 4(d)(0), plus Installation Information where section 4(e) requires it.
6. Preserve the relevant build scripts, link instructions, uncombined library form (where section 5 applies), and source offer for the required period. Do not impose EULA terms that prohibit modification of the LGPL-covered library or reverse engineering for debugging those modifications.

The source and relinking method differs by platform and by the actual binary packaging. `tool/verify_ffmpeg_distribution.sh` is a hard pre-release gate for exact native notices and complete `LICENSES/` folders for all five supported platforms. The Android build workflow allows CI artifacts to be produced while this separate legal check remains visibly pending; it does not convert a missing notice into compliance. This repository does not claim legal compliance until the native notices or equivalent verified inventory, binary linkage type, source materials, and relinking path have been checked against the exact artifacts being shipped.

## Other dependencies

The dependency-lock workflow runs `tool/collect_package_licenses.py` against `.dart_tool/package_config.json` and collects root-level `LICENSE*`, `COPYING*`, `NOTICE*` and `PATENTS*` files for the resolved packages into `assets/licenses/dependencies/`. The generated `LICENSE_INDEX.md` is included in the in-app Open Source Licenses screen. Regenerate and commit this directory whenever the lockfile changes. Native binary notices (including FFmpegKit) must still be collected separately from the exact platform artifacts.


## Journal encryption dependencies

- `sqflite_sqlcipher` `^3.4.1` — SQLCipher-backed SQLite on Android, iOS and macOS; package declares MIT. Package page: https://pub.dev/packages/sqflite_sqlcipher. The package is published by an unverified uploader; review its source and native release artifacts before production distribution.
- `cryptography` `^2.7.0` — Dart cryptographic primitives used for AES-256-GCM attachment encryption. Package page: https://pub.dev/packages/cryptography. Include the exact resolved package license in the generated dependency license bundle after `flutter pub get`.

## Messaging notifications

- `flutter_local_notifications` `22.3.3` — foreground local notification display and notification-tap handling on Android/iOS.
- License: BSD-3-Clause. The exact resolved package license and transitive native notices must be regenerated into `assets/licenses/dependencies/` after `flutter pub get` using `tool/collect_package_licenses.py`.
- Package page: https://pub.dev/packages/flutter_local_notifications/versions/22.3.3

