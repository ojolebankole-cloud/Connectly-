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

**Important:** FFmpeg and each bundled third-party library retain their own license terms. The versioned 2.5.8 package documentation describes the `LICENSES/` and `NOTICE.txt` bundle for Windows, but does not document equivalent Android/iOS/macOS/Linux bundles. The Android Maven dependency is `com.antonkarpenko:ffmpeg-kit-full:2.2.3`; do not assume its AAR contains a notice bundle or reconstruct one from a generic library list. A later 4.0.0-beta.1 changelog announces native notice bundles for Android and other platforms, but that prerelease is not the version pinned by Connectly. Windows release packaging must preserve the plugin-installed notice directory beside the executable.

## LGPL distribution and relinking release gate

Before publishing a binary containing FFmpegKit:

1. Obtain an authoritative per-component license/notice inventory for each shipped native artifact. For the pinned 2.5.8 Android/iOS/macOS/Linux artifacts, the versioned documentation does not document native notice bundles; inspect exact artifacts and do not assume files exist.
2. Copy only unmodified upstream files that actually exist into `assets/licenses/ffmpeg/native/<platform>/`. Where no native notice bundle is supplied, keep the distribution gate open until a verified alternative inventory and source references are prepared.
3. Record the exact FFmpegKit release tag, FFmpeg version, build configuration, and source archive URLs identified by that `NOTICE.txt`. Do not substitute generic links for per-library source references.
4. Provide the LGPL-3.0 and GPL-3.0 license texts with each distributed copy. Surface the notice in an in-app Open Source Licenses screen or an equally prominent legal-notices location.
5. Confirm how each platform links FFmpegKit. If the platform uses a suitable shared-library mechanism, verify that users can replace the library with an interface-compatible modified build. If it is statically linked or otherwise does not satisfy LGPL section 4(d)(1), provide the Minimal Corresponding Source and Corresponding Application Code in a form that permits relinking under section 4(d)(0), plus Installation Information where section 4(e) requires it.
6. Preserve the relevant build scripts, link instructions, uncombined library form (where section 5 applies), and source offer for the required period. Do not impose EULA terms that prohibit modification of the LGPL-covered library or reverse engineering for debugging those modifications.

The source and relinking method differs by platform and by the actual binary packaging. Android CI permits build artifacts while its native notice check remains visibly pending; this is not public-distribution clearance. This repository does not claim legal compliance until native notices or an equivalent authoritative inventory, binary linkage type, source materials, and relinking path have been checked against the exact artifacts being shipped.

## Other dependencies

The dependency-lock workflow runs `tool/collect_package_licenses.py` against `.dart_tool/package_config.json` and collects root-level `LICENSE*`, `COPYING*`, `NOTICE*` and `PATENTS*` files for the resolved packages into `assets/licenses/dependencies/`. The generated `LICENSE_INDEX.md` is included in the in-app Open Source Licenses screen. Regenerate and commit this directory whenever the lockfile changes. Native binary notices (including FFmpegKit) must still be collected separately from the exact platform artifacts.

## Messaging notifications

- `flutter_local_notifications` `22.3.3` — foreground local notification display and notification-tap handling on Android/iOS.
- License: BSD-3-Clause. The exact resolved package license and transitive native notices must be regenerated into `assets/licenses/dependencies/` after `flutter pub get` using `tool/collect_package_licenses.py`.
- Package page: https://pub.dev/packages/flutter_local_notifications/versions/22.3.3



## Connectly Music metadata and desktop media sessions

The following packages were added for Connectly Music. Their exact resolved dependency license files must be regenerated into `assets/licenses/dependencies/` after `flutter pub get` with `tool/collect_package_licenses.py` before a release:

- `audio_metadata_reader` `^1.8.1` — MIT; pure-Dart ID3v1/ID3v2, FLAC Vorbis-comment and embedded-picture parser.
- `media_metadata` `^2.2.2` — MIT; native technical metadata and embedded-artwork fallback across supported mobile and desktop platforms.
- `audio_service_win` `^0.1.0` — MIT; Windows System Media Transport Controls implementation for `audio_service`.
- `audio_service_mpris` `^0.2.1` — MIT; Linux MPRIS implementation for `audio_service` when a Linux runner is added.

The package versions above are declared constraints. The committed `pubspec.lock` and generated `assets/licenses/dependencies/LICENSE_INDEX.md` record the currently resolved package inventory. Regenerate and commit that inventory whenever dependencies change. Native binary notices still require a separate platform-specific audit.
