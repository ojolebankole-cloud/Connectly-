# Connectly deep source and CI audit — 5 December 2026

## Repairs in this package

1. **Startup rendering:** `main()` now calls `runApp()` before awaiting environment, Supabase, or local-storage initialization. A dedicated bootstrap screen shows progress, reports a failed initialization with a retry action, and starts Journal, calling, and music services only after core startup succeeds. Journal offline-identity restoration is isolated as optional startup work so a local preferences failure cannot hold the whole app at the native splash screen.
2. **Android debug artifact size:** CI now builds debug APKs with `--split-per-abi` and uploads armv7, arm64-v8a, and x86_64 variants instead of one universal debug APK containing all ABIs. Debug APKs remain larger than release builds because debug builds are not R8-minified; the per-ABI split removes other architectures from each file.
3. **FFmpeg license gate:** verified the exact `ffmpeg_kit_flutter_new_full` 2.5.8 changelog and versioned README. The Android native dependency is `com.antonkarpenko:ffmpeg-kit-full:2.2.3`, but the 2.5.8 documentation does not provide an Android `NOTICE.txt`/`LICENSES/` bundle (the documented notice bundle is for Windows). I removed the false assumption that the Android AAR would supply these files. The Android build may proceed with package-level license texts, while the native-notice check remains an explicit non-passing public-distribution follow-up. No fake notice was created. The generic collector now accepts an authoritative extracted artifact root or AAR only when the required files really exist.
4. **Dependency license inventory:** the dependency-lock workflow now commits the generated `assets/licenses/dependencies/` inventory alongside `pubspec.lock`; previously the script generated this directory but the commit step excluded it, even though Android release required `LICENSE_INDEX.md`.
5. **iOS storyboard metadata:** corrected both storyboard document type identifiers to the Interface Builder `.Storyboard.XIB` type. The CI log specifically failed while processing `Main.storyboard` with “Interface Builder can’t determine the type”.
6. **R8 and APK evidence:** release Gradle configuration already had `minifyEnabled true` and `shrinkResources true`. The app now has an explicit FFmpegKit JNI keep rule, and the Android release workflow requires the R8 mapping output, checks both shrink flags, reports native-library/DEX/resource/asset size breakdowns for each ABI APK, and prints byte sizes for the AAB and all three split release APKs. These are build-time assertions; they do not claim a release build has already succeeded.

## Findings from the supplied logs

- Flutter analyze completed with **806 diagnostics** (the workflow explicitly treats warnings and infos as non-fatal); this is not a clean analyzer report.
- **67 Flutter tests passed** in the supplied CI run.
- Android **debug** build succeeded, but the workflow produced one universal `app-debug.apk`; the supplied log does not record a signed Android release build.
- Windows debug build succeeded.
- iOS simulator build failed at Interface Builder processing of `ios/Runner/Base.lproj/Main.storyboard`; its document type was malformed.
- The supplied logs do not include an Android Release workflow job, so there is no evidence in these logs that R8, release signing, AAB generation, or ABI-split release APK generation completed.

## Deliberately preserved

No Flutter feature dependency was removed or downgraded. FFmpeg remains `ffmpeg_kit_flutter_new_full: 2.5.8`; WebRTC, SQLCipher, PDFium/pdfrx, camera, audio/music, Firebase messaging, and the other native integrations remain declared. Release `minifyEnabled true`, `shrinkResources true`, signing configuration, package ID, version, and ABI release outputs are retained.

## Remaining release/legal gate

The pinned 2.5.8 Android FFmpeg native package does not have an upstream-documented Android notice bundle in its versioned documentation. The workflow therefore separates successful CI build production from public distribution readiness. Do not publish/store-distribute the resulting APK/AAB until the exact native third-party notices and LGPL relinking/source requirements are independently satisfied. The iOS release workflow also still requires its exact native notice bundle and configured framework checksum.

## Validation boundary

This environment does not contain Flutter, Dart, Gradle, Android SDK, or Xcode. Therefore this package has been statically inspected and patched, but the modified Dart app, Android release build, R8 mapping, AAB signatures, three release APK signatures, and iOS simulator build have **not** been executed here. The next GitHub Actions run is the required verification step. Do not treat this ZIP as a confirmed successful build until those jobs pass.
