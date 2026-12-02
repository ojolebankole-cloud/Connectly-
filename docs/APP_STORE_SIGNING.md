# Connectly Android and iOS release signing

This repository is configured to produce signed release artifacts only when the real platform signing assets are supplied. Release signing secrets must never be committed to Git.

## Stable application identifiers and version

- Android namespace/application ID: `com.connectly.app`
- iOS bundle ID: `com.connectly.app`
- Auth callback: `connectly://auth-callback`
- Current Flutter version: `2.1.0+210` (marketing version `2.1.0`, Android versionCode/iOS build number `210`)

The Android ID, iOS bundle ID and Supabase redirect must remain aligned. Before creating store records, confirm that `com.connectly.app` is available and registered to the correct developer account. Once the first App Store Connect build is uploaded, Apple does not allow changing that app's bundle ID. If this identifier is not owned/available, choose the final ID before registering the app and update Android, iOS and Supabase redirect configuration together.

Bump the `+buildNumber` on every store submission. Keep the marketing version and build number synchronized with Android `versionCode`/`versionName` and iOS `CFBundleShortVersionString`/`CFBundleVersion`; Flutter derives these values from `pubspec.yaml`.

## Android upload key

Create a dedicated upload keystore on a trusted machine. Do not use the debug keystore and do not commit the generated `.jks` file.

```bash
keytool -genkeypair -v \
  -keystore connectly-upload-key.jks \
  -alias connectly-upload \
  -keyalg RSA -keysize 2048 -validity 10000
```

For local release builds, create the ignored file `android/key.properties`:

```properties
storeFile=connectly-upload-key.jks
storePassword=YOUR_STORE_PASSWORD
keyAlias=connectly-upload
keyPassword=YOUR_KEY_PASSWORD
```

Place the keystore at `android/connectly-upload-key.jks`, or set `storeFile` to its path relative to the `android/` directory. Never paste passwords or keystore contents into chat or commit them.

For GitHub Actions, add these repository Actions secrets:

- `ANDROID_KEYSTORE_BASE64` — base64-encoded contents of the `.jks` file.
- `ANDROID_KEY_ALIAS` — `connectly-upload` (or the alias actually created).
- `ANDROID_STORE_PASSWORD` — keystore password.
- `ANDROID_KEY_PASSWORD` — private-key password.

Generate the base64 value locally with `base64 connectly-upload-key.jks | tr -d '\n'` on Linux/Termux (or the platform equivalent). Store the output directly in the GitHub secret; never commit it.

The manual **Android Release Artifacts** workflow builds an AAB and APK, verifies their signatures and uploads them as workflow artifacts. It does not publish to Google Play. Enrol in Play App Signing when creating the Play Console release.

## iOS App Store signing

An active Apple Developer Program team is required for App Store distribution. In the Apple Developer account:

1. Register the explicit App ID `com.connectly.app` (only if this ID is available and belongs to the correct account).
2. Create an Apple Distribution certificate and export its private key as a password-protected `.p12`.
3. Create an **App Store Connect** provisioning profile for that App ID and the Apple Distribution certificate.
4. Confirm the profile's Team ID and application identifier match the app.

Add these GitHub Actions repository secrets:

- `IOS_DISTRIBUTION_CERTIFICATE_BASE64` — base64-encoded `.p12`.
- `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD` — password used when exporting the `.p12`.
- `IOS_APP_STORE_PROFILE_BASE64` — base64-encoded `.mobileprovision` App Store Connect profile.
- `APPLE_TEAM_ID` — 10-character Apple Developer Team ID.

The manual **iOS App Store Release Archive** workflow imports the certificate into an ephemeral CI keychain, validates the provisioning profile against `com.connectly.app`, archives the app and exports an IPA. It does not upload the IPA to App Store Connect.

The iOS deployment target is set to 15.0 to match the pinned `ffmpeg_kit_flutter_new_full` 2.5.8 package minimum.

## Supabase redirect configuration

Add the exact callback `connectly://auth-callback` to the Supabase project's allowed redirect URLs. The app's Android intent filter and iOS URL scheme are already configured for this callback. Do not replace it with a different host/scheme unless all three places are changed together.

## Permission and privacy declaration review

Current native declarations reflect the implemented capabilities:

- Android: internet/network state, audio playback foreground service, wake lock, microphone, camera, audio routing and Bluetooth headset connection.
- iOS: camera and microphone purpose strings, plus the `audio` background mode for background audio playback.
- Android camera and microphone hardware features are optional, so devices without either can still install Connectly.
- Bluetooth Connect is explicitly marked `neverForLocation`; the app does not request location permission.
- No contacts, location, photo-library-wide or tracking permission has been added because the current inspected source does not demonstrate a need for them. File selection uses the system document picker rather than broad storage access.
- Push-notification permission is intentionally not declared until the push implementation is added.

Before submission, complete the Google Play Data safety form and Apple App Privacy details using the actual production data flows, SDK behaviour, retention and sharing practices. The iOS privacy-manifest required-reason API audit must be completed against the resolved plugin versions after dependency resolution; do not invent API reasons or claim no data collection.

## Release safeguards

- `release` Android variants use a dedicated release signing config and have no debug-signing fallback.
- `verifyReleaseSigning` fails if any release credential is missing or the keystore path is invalid.
- Release artifact workflows are manual (`workflow_dispatch`) and artifact-only; no automatic store upload or rollout is configured.
- Never store signing assets in the repository, app bundle, or Flutter `--dart-define` values.

## Intentionally deferred branding assets

The final brand identity has not been supplied yet, so this change does not invent or replace the logo. Android adaptive/legacy launcher icons and the iOS `AppIcon` asset catalog remain intentionally deferred until the approved Connectly logo and icon artwork are available. Store submission must wait until those assets are added.
