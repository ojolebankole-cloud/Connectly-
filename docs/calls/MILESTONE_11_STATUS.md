# Milestone 11 — Voice and Video Calling

## Implemented in this source package

- Added `flutter_webrtc: ^1.7.0` for cross-platform WebRTC media transport and `record: ^6.2.1` for native voice-note capture.
- A new `calls` feature module provides a Supabase-backed call repository, call rules, incoming-call center, call history and a dedicated in-call interface.
- One-to-one voice and video calls can be started directly from a private conversation.
- Group voice and video calls can be started from group chats. Group calls use a peer-to-peer mesh and are capped server-side at four total participants (including the caller).
- Incoming calls are surfaced through a foreground in-app ringing dialog and the Calls screen. Users can answer or decline. Call state and participant state are persisted; unanswered participants are marked as missed when a call ends; ringing calls expire after 45 seconds while a participant app is active or checks incoming calls.
- The in-call screen supports microphone mute/unmute, camera on/off, camera switching, speakerphone toggle on supported mobile platforms, call end, participant tiles and connection status.
- WebRTC signaling uses authenticated Supabase rows for SDP offers/answers and ICE candidates. Signaling rows are addressed to one participant and deleted by that recipient after processing.
- ICE candidates arriving before the remote description are queued until the offer/answer is applied.
- Network quality is summarized from WebRTC connection state and available round-trip/packet-loss statistics. The production hardening patch adds dynamic ICE refresh, exponential ICE restart/recovery, app-resume recovery, call heartbeats, and adaptive video bitrate/frame-rate/resolution tiers.
- Voice notes can be recorded in private one-to-one and group chat composers using the native recorder, uploaded into the existing private `connectly-media` bucket, and sent as a distinct `voice_note` message type. They reuse the existing audio playback preview and respect group media permissions.
- Android, iOS and macOS microphone/camera permissions and macOS audio-input/camera entitlements have been added. Android min SDK is set to 23 for the recorder dependency; the iOS WebRTC active-architecture workaround and Android WebRTC ProGuard keep rules are included.

## Architecture and security

- `lib/features/calls/data/call_repository.dart` manages calls, participants, history and addressed signaling.
- `lib/features/calls/presentation/call_pages.dart` contains the call center, foreground incoming-call alert and WebRTC call interface.
- `lib/features/calls/domain/call_rules.dart` contains testable call type, group capacity and network quality rules.
- `call_sessions`, `call_participants` and `call_signals` have RLS enabled. Anonymous/public access is revoked.
- Only conversation members or active group members can create calls in their scope. Call creation and participant invitations are performed atomically by a security-invoker database function; only the initiating user can create the call and invite eligible scope members. The participant roster is visible only to participants.
- SDP/ICE signaling is visible only to its addressed recipient, and only joined call members can send signaling to participants in the same call.
- A private-schema helper is used for participant checks; internal helper execution is not exposed to anonymous users.
- WebRTC media transport uses DTLS-SRTP encryption provided by WebRTC. This implementation is **not end-to-end encrypted against the signaling/service infrastructure**; call metadata and transient signaling remain on the Supabase backend under RLS.
- ICE configuration is requested from the authenticated `connectly-turn-credentials` Edge Function. The function obtains six-hour Cloudflare Realtime TURN credentials server-side; no permanent TURN secret is embedded in Flutter. Public STUN fallback remains available when the function is not configured.

## Phase map

- 11.1 Voice calling — implemented using WebRTC peer connections.
- 11.2 Video calling — implemented with local and remote video renderers.
- 11.3 Incoming call interface — implemented as foreground ringing dialog and Calls screen.
- 11.4 Call notifications — native CallKit/Android call UI, FCM background handler, PushKit registration and Edge Function push sender are implemented in source. Firebase/APNs credentials and native provisioning still need to be supplied.
- 11.5 Microphone controls — mute/unmute implemented.
- 11.6 Camera controls — camera on/off and camera switch implemented for supported devices.
- 11.7 Speaker controls — speakerphone toggle implemented on iOS/Android. Desktop audio output remains controlled by the operating system/device selection.
- 11.8 Call history — recent call records and state shown in Calls screen.
- 11.9 Group voice calls — implemented with peer-to-peer mesh, up to four participants total.
- 11.10 Group video calls — implemented with a video tile for each connected participant, up to four participants total.
- 11.11 Network quality handling — connection state, RTT, packet loss and outgoing bitrate are monitored; video encoding bitrate, frame rate and resolution scale adapt to three network tiers. TURN credential refresh and bounded exponential ICE-restart recovery are included.
- 11.12 Call security — authenticated participant-scoped RLS, addressed signaling, bounded payloads and WebRTC DTLS-SRTP transport implemented. Full E2EE key management and independent security audit are not included.
- 11.13 Voice note — recording, private upload and message delivery implemented.

## Important limitations and acceptance work

- The project uses peer-to-peer mesh rather than an SFU. Four participants is a deliberate small-group cap; CPU and bandwidth grow as participants increase.
- STUN alone cannot connect every NAT/firewall combination. Reliable production calling requires a TURN relay. The app requests temporary TURN credentials from the authenticated Edge Function. The owner must configure the Cloudflare TURN key and server-side API token before restrictive-NAT relay is available. Never place permanent TURN secrets in the Flutter application.
- Native incoming-call presentation uses `flutter_callkit_incoming`, including Android self-managed Telecom `ConnectionService`, native ringtone/vibration and iOS CallKit. Background delivery depends on FCM/APNs secrets, Android notification/full-screen permissions, and iOS PushKit signing/provisioning. iOS wake-from-terminated-state must be verified on a physical iPhone.
- Desktop speaker routing is controlled by the operating system; the speakerphone toggle is only supported on iOS/Android.
- Dynamic video bitrate/resolution changes are implemented but still require real-device codec/network acceptance testing.
- Voice notes are stored in the same private media bucket and subject to the existing 50 MB per-object and Supabase Free storage/bandwidth quotas.
- No call recording, screen sharing, call transcription, noise suppression tuning UI or call E2EE key exchange is included. A database heartbeat/liveness migration and scheduled stale-call cleanup are included; the migration attempts to enable Supabase `pg_cron` and retains client-side cleanup as fallback.
- Real multi-account calls, camera/microphone permissions, Bluetooth routes, NAT traversal, and each native target still require acceptance testing.
- The authoring environment has no Flutter/Dart SDK. `flutter pub get`, `dart format`, `flutter analyze`, `flutter test` and Android/iOS/Windows/macOS builds have not been run. The included GitHub Actions workflow remains the build verification path.

## Supabase migration

- `20261130192209_create_connectly_calls_and_voice_notes`
- `20261130192245_harden_connectly_call_lifecycle_and_scope`
- `20261130192401_authorize_private_call_realtime_topics`
- `20261130192413_harden_call_realtime_topic_policy`
- `20261130192619_prevent_call_terminal_state_reopening`
- `20261130192649_add_group_voice_note_message_type`
- `20261130192706_mark_unanswered_call_invites_missed`
- `20261130192834_secure_stale_call_expiry`
- `20261130192848_avoid_expiring_answered_calls`
- `20261130192928_remove_security_definer_from_stale_call_expiry`
- `20261130193013_create_atomic_connectly_call_start`
- `20261130193146_support_private_conversation_call_membership`

The migrations create the call tables and indexes, RLS policies, private participant-check, private-conversation membership and participant-cap functions, immutable call/participant identity guards, terminal-state transition protection, guarded missed-call marking and participant-authorized stale-call expiry, terminal-call signaling cleanup and missed-invite recording, private Realtime topic authorization, Postgres Changes publication for call signaling/state, direct-message and group-message type constraints for voice notes. The twelve migrations listed above were applied to the connected Connectly Supabase project. The new call push/liveness migration at the end of this document is included in this package but has not yet been applied.


## Production hardening patch (December 2026)

Additional files in this package:
- `lib/features/calls/data/call_network_config.dart`
- `lib/features/calls/data/call_platform_service.dart`
- `supabase/functions/connectly-turn-credentials/`
- `supabase/functions/connectly-register-call-device/`
- `supabase/functions/connectly-send-call-alert/`
- `supabase/functions/connectly-call-action-token/`
- `supabase/functions/connectly-call-action/`
- `android/app/src/main/kotlin/com/connectly/app/ConnectlyApplication.kt`
- `ios/Runner/AppDelegate.swift` (PushKit, CallKit actions and WebRTC audio-session callbacks)
- `supabase/migrations/20261201220000_connectly_call_push_and_liveness.sql`
- `docs/calls/VOICE_VIDEO_CALLING_PRODUCTION_SETUP.md`

The migration and Edge Functions are source-controlled but are not automatically deployed by packaging the Flutter app. See the production setup guide for required free-tier provider configuration and secrets. Cloudflare TURN includes a documented 1,000 GB free allowance; usage above it is billed, so it must be monitored to maintain a zero-spend policy. iOS PushKit delivery requires Apple Developer signing/provisioning and therefore cannot be activated on a strict zero-budget account.
