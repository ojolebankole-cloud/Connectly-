# Connectly Music — Milestone 13 Status

**Source implementation:** completed in this milestone ZIP.
**Production acceptance:** pending Flutter dependency resolution, platform builds, and real-device audio tests.

## Product implementation

- A dedicated, responsive Connectly Music experience with a premium gradient hero, discovery, offline library, playlists, favourites, recent listening and a full now-playing screen.
- A persistent mini-player is integrated into Connectly's main mobile navigation and desktop shell.
- `just_audio` powers local-file and HTTPS stream playback; `just_audio_windows` supplies the Windows WinRT MediaPlayer implementation. `audio_service` owns the platform media session; `audio_service_win` adds Windows System Media Transport Controls (SMTC), while Android/iOS/macOS use their existing native media-session paths.
- Playback controls include play/pause, previous/next, seeking, repeat-off/all/one, shuffle and a reorderable/removable queue. The queue is restored on app startup.
- Local audio imports are copied into the app's `Connectly Music` documents folder so the imported copy remains available offline. Supported extensions are MP3, M4A, AAC, WAV, OGG, Opus, FLAC, AIFF, AIF and ALAC. Actual codec support still depends on the operating system and device.
- User-provided online audio can be added only as a direct HTTPS audio URL. The UI asks users to confirm they own or are authorised to stream the source.
- The iTunes Search API is used for Apple catalogue discovery in the Nigerian storefront (`country=ng`). Connectly reads track/artist/album metadata and opens the Apple store listing. It deliberately does not play Apple's `previewUrl` samples or display Apple promo artwork: Apple's terms restrict those assets to promotional use with an approved Apple badge and attribution, not standalone in-app entertainment. Full commercial playback stays in Apple Music/iTunes or another licensed provider.
- Track sharing supports both Connectly private chats and the operating system share sheet. Apple catalogue tracks share the Apple store link; authorised online streams share their HTTPS link; locally imported tracks share their title/artist reference, not the private local file path.
- Moments can attach the currently selected local track as a metadata-only reference, or an authorised direct HTTPS stream as a playable soundtrack link. The original Moment media is not remixed with the song, and no commercial full-track audio is uploaded. A local-file reference is visible by title/artist only to other users because the private device file is never uploaded.
- Playback metadata, Android media notification, iOS lock-screen/Control Center controls, macOS Now Playing integration and Windows SMTC metadata/transport commands are routed through `audio_service`. Audio-session interruption and headphone-unplug events pause playback. Windows media controls are registered through the `audio_service_win` platform implementation; if that native service cannot initialise, local playback remains available through the in-app controls.
- Android has a native multi-band equalizer using `just_audio`'s Android equalizer effect. Other platforms display a clear unavailable message rather than pretending DSP is applied.
- Desktop playback includes in-app mini-player controls and keyboard/media-key shortcuts on the Now Playing screen. Windows system-wide SMTC is now included through the Windows `audio_service` platform implementation. Linux MPRIS support is declared through `audio_service_mpris`, but this repository currently has no Linux runner scaffold, so Linux is not a buildable target in this source package.

## Apple/iTunes catalogue and rights

Apple's public iTunes Search API is a discovery API, not a full commercial streaming entitlement. Apple's terms restrict promotional preview audio and artwork to promoting the relevant store content, require approved Apple badge placement and attribution for previews, and prohibit standalone entertainment use. To avoid misusing those assets, Connectly uses the API for catalogue metadata and store links only; it does not consume preview audio or artwork. Full-length Apple Music playback would require a separate authorised MusicKit integration and the user's Apple Music membership/permissions; this project does not bypass subscriptions or DRM.

## Data and privacy

- Local library, playlists, favourites, recently played history and queue are stored on the current device with SharedPreferences metadata and app-private copied audio files. They are not cloud-synchronised in this milestone.
- Local audio file paths are not sent to Supabase.
- Moment soundtrack references are stored as validated JSON metadata on the existing `moments` row.
- No service-role key, commercial music catalogue key, or paid streaming credentials are included.

## Platform notes and remaining acceptance work

- Android: audio foreground service, media button receiver, wake lock and media-playback foreground-service permissions configured. Test Android 13+ notification behavior and Android 14+ foreground service behavior on real devices.
- iOS: `audio` background mode configured; verify lock-screen artwork/transport controls, interruption handling and background continuation on a physical iPhone.
- macOS: `audio_service` background playback and supported media integration are configured; closing the last window no longer terminates the app, so audio can continue until the user quits from the app menu. Reopening from the Dock restores the window. The existing network-client entitlement is preserved. Verify actual media controls on a signed macOS build.
- Windows: local/HTTPS playback uses WinRT MediaPlayer; `audio_service_win` registers Windows System Media Transport Controls (SMTC) for system media UI, media keys and metadata. Verify on a Windows 10/11 machine.
- Equalizer: Android only. A true cross-platform DSP equalizer would require a separate audio-processing engine and acceptance tests on each OS.
- Local imports now read MP3 ID3v1/ID3v2 and FLAC Vorbis comments with the pure-Dart `audio_metadata_reader` parser on supported Flutter targets, including Windows, macOS, iOS and Android. Embedded APIC/FLAC picture blocks are extracted (front cover preferred), copied into the app-private support directory and referenced by a `file://` URI; original imported audio is not modified. `media_metadata` supplements codec, channel-count, bit-depth and native technical details where available. A library refresh action can re-read metadata for older imports.
- Playlists, favourites, recent history and queue are device-local, not synced between a user's devices.
- Apple Search API usage is subject to Apple's request limits and terms. The documented limit is approximately 20 calls per minute and may change; the client searches only on explicit user submission, spaces uncached requests by at least three seconds, and caches a query in memory for one hour. Apple's promotional preview/artwork assets are intentionally not used in this implementation.
- Full commercial catalogue streaming, subscription billing, DRM, server-side licensed catalogue integration, audio file tag editing, automatic cloud backup and cross-device sync are not included.

## Phase checklist

| Phase | Status | Notes |
|---|---|---|
| 13.1 Music player interface | Implemented | Responsive dedicated experience and mini-player. |
| 13.2 Audio playback engine | Implemented | `just_audio` with audio-session integration. |
| 13.3 Play and pause | Implemented | In-app, notification and supported system controls. |
| 13.4 Previous and next | Implemented | Queue-aware. |
| 13.5 Seek controls | Implemented | Position slider and media-session seek. |
| 13.6 Repeat and shuffle | Implemented | Off/all/one and shuffle. |
| 13.7 Playlists | Implemented | Create, delete, add and remove tracks; device-local. |
| 13.8 Queue management | Implemented | Restore, reorder, remove and select. |
| 13.9 Favourite tracks | Implemented | Device-local. |
| 13.10 Recently played | Implemented | Device-local history, capped at 100 tracks. |
| 13.11 Background playback | Implemented in source | Android/iOS/macOS audio-service setup plus Windows SMTC service; device acceptance pending. |
| 13.12 Lock-screen controls | Implemented in source | Android and iOS; verify physical devices. macOS has its supported media integration. |
| 13.13 Audio equalizer | Platform-limited | Native multi-band equalizer on Android only. |
| 13.14 Music discovery | Implemented | Apple iTunes catalogue metadata and store links; no Apple preview playback or full-catalogue entitlement. |
| 13.15 Sharing music with friends | Implemented | Send a track reference/link into an existing Connectly private chat or use the native share sheet. |
| 13.16 Music integration with Moments | Implemented with limits | Attach local metadata or an authorised online stream link; local files are not shared. |
| 13.17 Desktop media controls | Implemented in source | Windows SMTC via `audio_service_win`; macOS via `audio_service`; Linux MPRIS dependency declared but Linux runner is not scaffolded. |
| 13.18 Audio metadata extraction | Implemented in source | Pure-Dart ID3/Vorbis parser plus native codec/technical metadata; enriched tags persisted locally. |
| 13.19 ID3 and FLAC tags | Implemented in source | MP3 ID3v1/ID3v2 and FLAC Vorbis comments read by the Dart parser across supported targets. |
| 13.20 Embedded artwork | Implemented in source | Artwork extracted to app-private cache and displayed in library, mini-player, Now Playing and media session. |

## Validation performed

- Added focused unit tests for accepted file extensions, HTTPS stream validation, title cleanup and backward-compatible music-track metadata serialization.
- Dependency resolution, Dart analysis, Flutter tests, Windows SMTC, iOS/macOS background controls and physical-device playback still require the matching SDKs and target devices.
- Applied three Moment soundtrack migrations to the connected Connectly Supabase project and recorded them in `supabase/migrations/`: `20261130193949_add_music_soundtracks_to_moments`, `20261130194724_restrict_moment_soundtracks_to_licensed_streams`, and `20261130195120_reject_unlicensed_moment_soundtrack_assets`. The final database constraint rejects Apple preview/artwork fields and permits only HTTPS stream/store references. Supabase security, performance and health advisors reported no issues after these migrations.
- Static project/file checks and ZIP integrity checks are performed during packaging.
- Flutter/Dart SDK is not available in the authoring environment, so `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, and Android/iOS/Windows/macOS builds have not been run. No claim of a successful compile or device playback test is made.
