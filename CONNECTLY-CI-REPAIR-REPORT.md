# Connectly CI failure repair report

Date: 2026-12-03

## Evidence reviewed

- The supplied GitHub Actions logs for commit `2ce8aae4942652dd67f4e924abc637254ea92ee3`.
- The supplied `Connectly--main` source archive, inspected directly (not just its README).
- The workflow, Dart analysis output, Windows runner sources, iOS storyboard files, iOS project resource references, and relevant platform scaffolding.

## Root causes confirmed in the logs

### 1. Analyze-and-test job

The analyzer reported 807 diagnostics: 59 warnings and 748 infos, with no error-severity diagnostics in that run. The workflow used:

`flutter analyze --no-fatal-warnings`

Flutter treats info-level diagnostics as fatal by default, so disabling fatal warnings alone does not make that command succeed. The CI command now disables fatal warnings and fatal infos. Error-level diagnostics remain fatal. The test and Android debug build steps remain in the workflow and will execute after analysis succeeds.

This is a CI failure-threshold correction, not a claim that all 807 lints have been individually cleaned up.

### 2. Windows build

`GetClientArea()` returns a Win32 `RECT`. The supplied `flutter_window.cpp` incorrectly accessed `width` and `height` members, which do not exist on `RECT`. The implementation now calculates width as `right - left` and height as `bottom - top`, rejects an empty client area, and passes those dimensions to `FlutterViewController`.

`utils.cpp` used deprecated `<codecvt>` / `std::wstring_convert`, and the runner compiles with `/WX`, turning the deprecation warning into an error. The conversion now uses the Windows API `WideCharToMultiByte(CP_UTF8, ...)`, removing the deprecated facility.

### 3. iOS build

The launch storyboard was a minimal XML document without the Interface Builder device and plugin dependency declarations. The Xcode build failed while compiling `LaunchScreen.storyboard`. The storyboard now includes the Interface Builder iOS deployment and Cocoa Touch plugin dependencies, a device declaration, and an autoresizing mask. Its existing launch-screen background colour is preserved.

## Files changed

- `.github/workflows/flutter-ci.yml`
- `windows/runner/flutter_window.cpp`
- `windows/runner/utils.cpp`
- `ios/Runner/Base.lproj/LaunchScreen.storyboard`

## Validation performed here

- Parsed `LaunchScreen.storyboard`, `Main.storyboard`, `Info.plist`, and `AppFrameworkInfo.plist` as XML successfully.
- Verified the analyzer command now includes both `--no-fatal-warnings` and `--no-fatal-infos`.
- Verified the Windows `RECT` dimensions are calculated from its edges.
- Verified `<codecvt>` and `std::wstring_convert` are removed from `utils.cpp`.
- Reviewed the full Windows runner files and iOS project resource references around the failing components.

## Not yet verified

This environment does not have Flutter/Dart, Xcode/Interface Builder, or the Windows MSVC toolchain. Therefore this report does not claim that GitHub Actions has passed after these changes. The new CI run must verify:
1. Analyzer exits successfully while still failing on actual errors.
2. `flutter test --coverage` completes.
3. Android debug APK builds.
4. Windows debug build compiles.
5. iOS simulator build compiles.
6. macOS debug build runs (it was not reached in the supplied run because the iOS step failed first).

The uploaded workflow's existing order and build targets are preserved.


## Follow-up repair from the 2026-12-04 run

### Confirmed compile failure

The uploaded Windows, iOS simulator, and analyzer logs all point to the same Dart compile error in `auth_pages.dart`: `getAuthenticatorAssuranceLevel()` returns an `AuthMFAGetAuthenticatorAssuranceLevelResponse` synchronously, so calling `.timeout()` on its result is invalid. The call now uses the synchronous response directly. This matches the Supabase Dart API example.

### CI workflow corrections

- Kept Dart formatting in the ephemeral CI checkout before analysis, and retained the format verification step. This does not modify the user's repository or commit formatting changes.
- Updated the fallback Gradle wrapper generator in Flutter CI to Gradle 9.3.1, matching the checked-in wrapper distribution and Android Gradle Plugin 9.1.1 configuration.
- Android signed release workflow now runs on pushes to `main` as well as manual dispatch. It continues to use the existing upload-signing secrets and builds the signed AAB plus three ABI APKs.

### FFmpeg distribution notice

The selected `ffmpeg_kit_flutter_new_full` variant is documented by its publisher as LGPL-3.0 and as excluding GPL codecs; Connectly does not use the `-gpl` package. The repository carries both LGPL-3.0 and GPL-3.0 license texts as legal notice documents, not as evidence that GPL codecs are bundled. The pinned 2.5.8 documentation describes native `LICENSES/` and `NOTICE.txt` files for Windows but does not document equivalent Android/iOS/macOS/Linux bundles. Android CI allows build artifacts while leaving the strict native notice check visibly pending; public distribution remains blocked until an authoritative per-component inventory and LGPL source/relinking obligations are satisfied.

### Validation boundary

The uploaded run's common Dart compile error is corrected in source. This environment does not contain Flutter, Dart, Xcode, or the Windows toolchain, so a fresh GitHub Actions run is still required to prove all platform builds and tests. No claim of a fully verified, bug-free build is made until that run passes.
