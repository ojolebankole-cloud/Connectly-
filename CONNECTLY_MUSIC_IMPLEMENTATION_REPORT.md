# Connectly Music — Platform Media Session & Metadata Update

## Scope

This update builds on the supplied `CONNECTLY_VIDEO_STUDIO_UPDATE.zip` source tree. It preserves the existing Connectly Music player, queue, playlists, favourites, local-library storage, chat sharing, Moment soundtrack integration, and the existing Android/iOS/macOS/Windows project structure.

## Implemented changes

### 1. Windows native System Media Transport Controls

- Added `audio_service_win: ^0.1.0`, the Windows platform implementation for the existing `audio_service` handler.
- Removed the previous Windows bypass that constructed `MusicAudioHandler` directly. Windows now calls `AudioService.init`, using the same `BaseAudioHandler` queue, metadata, and playback-state contract as the other supported platforms.
- Existing `AudioServiceConfig` supplies the required non-empty channel ID and channel name.
- The handler publishes current title, artist, album, duration, artwork URI, playback state, queue index, play/pause, previous/next, and seek actions.
- `just_audio_windows` 0.2.4 explicitly opts out of claiming the SMTC itself; this avoids a blank duplicate session and leaves the single system session to `audio_service_win`.
- If the Windows media-session platform implementation fails to initialise, the app falls back to in-app playback controls rather than blocking music playback.

### 2. Cross-platform background/media-session behaviour

- Android continues to use the existing `audio_service` foreground media-playback service and media-button receiver.
- iOS continues to use the existing `UIBackgroundModes` audio capability and `audio_service` lock-screen/Control Center controls.
- macOS continues to use `audio_service` media integration. Closing the last window no longer terminates the process; the app remains available from the Dock while music plays. Reopening the app restores the existing window. The user can still quit explicitly from the app menu.
- Windows now uses the `audio_service_win` SMTC platform implementation. Playback remains available while the app is minimized or unfocused; closing the app exits the process, as expected for the current Windows runner.
- Added `audio_service_mpris: ^0.2.1` for Linux MPRIS integration if/when a Linux runner is added. The supplied project has no `linux/` runner scaffold, so Linux is not represented as a currently buildable target.

### 3. ID3 and FLAC tag extraction

- Added `audio_metadata_reader: ^1.8.1`, a pure-Dart parser.
- Reads MP3 ID3v1 and ID3v2 metadata and FLAC Vorbis comments on supported Flutter targets.
- Extracts title, artist, album, album artist, year, genre, track/disc number and totals, duration, sample rate, language, lyrics, performers, and embedded pictures where present.
- Parser work runs in a worker isolate so large tag blocks and embedded pictures do not block the UI isolate.
- Malformed or unsupported tags do not prevent import or playback; the filename and safe fallback metadata remain available.

### 4. Technical audio metadata

- Added `media_metadata: ^2.2.2` as a native supplement for technical properties exposed by the host platform.
- Persists audio codec, bitrate (native bits-per-second field), channel count, bit depth, and other available technical metadata.
- The native reader is best-effort. Missing native technical fields do not discard valid ID3/FLAC tags.

### 5. Embedded artwork

- Prefers the ID3/FLAC front-cover picture; falls back to another embedded picture and then the native metadata reader's artwork.
- Accepts common JPEG, PNG, WebP, HEIC, GIF and BMP MIME/type labels.
- Ignores empty or oversized artwork above 12 MiB.
- Stores extracted artwork in the app-private Application Support directory using a content hash, avoiding duplicate cover files.
- Persists a local `file://` URI in the track record. The original imported audio file is never rewritten.
- Updated the library tiles, mini-player, Now Playing view, and media-session `MediaItem` to support both local file artwork and remote catalogue artwork.
- Added a library action to re-read metadata for existing local tracks. Updated metadata is propagated into saved favourites, recent history, playlists, the in-memory playback queue, and the active media-session item.

### 6. Track metadata model and compatibility

- Expanded `MusicTrack` with album artist, genre, year, track/disc numbers, technical audio fields, comments, lyrics, language, track/disc totals, and additional performers.
- Added backward-compatible JSON decoding defaults, so existing saved library, queue, favourite, recent and playlist entries remain readable.
- Media-session extras carry the additional metadata without exposing private local file paths to Supabase or Moment soundtrack records.

### 7. Licensing notes

New package license entries were added to `assets/licenses/THIRD_PARTY_NOTICES.md`:
- `audio_metadata_reader` — MIT
- `media_metadata` — MIT
- `audio_service_win` — MIT
- `audio_service_mpris` — MIT

These are declared dependency constraints, not resolved versions. Run `flutter pub get` and the repository's `tool/collect_package_licenses.py` to collect the exact resolved package licenses and transitive notices into `assets/licenses/dependencies/` before distribution.

## Dependency additions

```yaml
audio_service_win: ^0.1.0
audio_service_mpris: ^0.2.1
media_metadata: ^2.2.2
audio_metadata_reader: ^1.8.1
```

## Validation

Passed in the authoring environment:
- `pubspec.yaml` parsed successfully.
- Android manifest and iOS Info.plist XML parsed successfully.
- Structural delimiter checks passed for the modified Dart files.
- Source checks confirmed Windows now enters `AudioService.init`, local file artwork is supported, and library metadata refresh is wired into the active queue.
- Existing project files and prior features were preserved in the cumulative ZIP.

Not run:
- `flutter pub get` / Pub dependency resolution.
- `dart format`, `flutter analyze`, `flutter test`.
- Android, iOS, macOS or Windows native builds.
- Real Windows SMTC interaction with the volume flyout, hardware media keys, Bluetooth controls, artwork and lock/unlock.
- Physical Android/iOS background playback, phone-call/audio-focus interruption, headset unplug, or macOS close-window/reopen acceptance.
- MP3 ID3 and FLAC sample-file fixture tests on each platform.
- Resolved dependency license collection.

The Flutter and Dart SDKs are not installed in the authoring environment. Therefore this report does not claim that the app has been compiled or that native media sessions have passed device acceptance. The source integration is in place; platform builds and hardware tests remain required.

## Platform acceptance checklist

### Windows
1. Run `flutter pub get` and build `windows/`.
2. Play a local MP3 and a FLAC file.
3. Confirm Connectly appears in Windows volume flyout / media controls.
4. Confirm title, artist, album and artwork update when tracks change.
5. Test play, pause, next, previous and seek from system controls and keyboard media keys.
6. Minimize the app and confirm playback/session continues; close the app and confirm the process/session ends.

### macOS
1. Build and sign the macOS app.
2. Start playback, close the last window, and confirm playback continues.
3. Reopen from Dock and confirm the player window returns.
4. Confirm the user can explicitly quit from the app menu and that Now Playing controls reflect the active track.

### Android and iOS
1. Confirm foreground/background playback and system controls on physical devices.
2. Test lock-screen artwork, play/pause, next/previous, audio focus, phone-call interruption and headphone removal.
3. Confirm imported files and artwork remain app-private.

### Metadata fixtures
1. Import MP3 files containing ID3v1 and ID3v2 tags, including APIC cover art.
2. Import FLAC files containing Vorbis comments and one or more PICTURE blocks.
3. Verify front-cover selection, Unicode metadata, empty/malformed tag fallback, duration and artwork size limits.
4. Confirm the original audio files' hashes remain unchanged after import and metadata refresh.

## Files changed

- `pubspec.yaml`
- `lib/features/music/data/music_audio_handler.dart`
- `lib/features/music/data/music_library_repository.dart`
- `lib/features/music/data/music_metadata_service.dart` (new)
- `lib/features/music/domain/music_track.dart`
- `lib/features/music/presentation/music_artwork.dart` (new)
- `lib/features/music/presentation/music_pages.dart`
- `lib/features/music/presentation/music_widgets.dart`
- `macos/Runner/AppDelegate.swift`
- `macos/Runner/MainFlutterWindow.swift`
- `test/music/music_rules_test.dart`
- `docs/music/MILESTONE_13_STATUS.md`
- `assets/licenses/THIRD_PARTY_NOTICES.md`
- `README.md`
