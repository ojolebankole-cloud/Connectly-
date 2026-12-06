# Connectly — Independent Source Fix Report

Source archive: `Connectly--main (14).zip`
Source commit recorded in archive: `d446c8a5e8c0f2872e68d72ff94e58adf8e26304`

## Changes made

1. **Environment bootstrap safety** — `AppEnvironment` now records whether `.env` actually loaded successfully. `_read()` never accesses `dotenv.env` unless loading succeeded, so an absent optional `.env` uses the existing compile-time values and safe fallbacks instead of throwing `NotInitializedError`. A failed load leaves the loader retryable.
2. **Regression test** — added `test/app_environment_fallback_test.dart` to exercise the missing-`.env` fallback path and confirm that the main environment getters remain usable.
3. **Release diagnostics** — error-level application logs remain enabled in product builds. Lower-severity logs remain development-only.
4. **Resource shrinker protection** — added `ic_connectly_notification` alongside the music notification icon in `android/app/src/main/res/raw/keep.xml`.
5. **Launcher icon** — added a native Android vector launcher icon based on the existing Connectly speech-bubble brand mark and declared it in the application manifest.
6. **Formatting CI** — changed the formatting workflow and Flutter CI to check formatting without first modifying the checkout.
7. **Debug artifact output** — Flutter CI now builds and uploads a universal `app-debug.apk` as well as the three ABI-specific debug APKs. The existing three signed release APKs and signed AAB workflow are preserved.

## Files changed

- `.github/workflows/format-check.yml`
- `.github/workflows/flutter-ci.yml`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/res/drawable/ic_connectly_launcher.xml` (new)
- `android/app/src/main/res/raw/keep.xml`
- `lib/core/config/app_environment.dart`
- `lib/core/logging/app_logger.dart`
- `test/app_environment_fallback_test.dart` (new)
- `CONNECTLY-INDEPENDENT-FIX-REPORT.md` (new)

## Validation performed here

- Parsed all Android XML files successfully.
- Parsed the modified GitHub Actions YAML files successfully.
- Reviewed the changed source and workflow sections.
- Confirmed the original archive's signing configuration and release artifact commands were not replaced.

## Not verified in this environment

Flutter and Dart SDKs are unavailable here. Therefore this archive has **not** been run through `dart format`, `flutter analyze`, `flutter test`, Gradle, GitHub Actions, or an Android device. The regression test is added but has not been executed. No APK/AAB was generated, no APK size was measured, and no device launch was verified.

The following require credentials, legal source material, generated artifacts, or device/CI verification and were intentionally not fabricated or bypassed:

- Firebase Android/iOS configuration and push-notification runtime verification.
- FFmpeg native license/notice bundle and public-distribution clearance.
- Actual R8 resource-removal evidence and native-library size breakdown.
- Signed release APK/AAB generation and signature verification.
- Full startup through Supabase initialization and navigation to the Home screen on a physical device.
