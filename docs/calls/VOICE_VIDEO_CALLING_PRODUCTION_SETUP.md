# Connectly Voice & Video Calling — Production Integration

This package advances the existing Supabase + WebRTC calling implementation. It does not change the existing peer-to-peer mesh topology or its four-person group-call limit.

## Implemented in source

- Dynamic ICE configuration fetched per authenticated call from `connectly-turn-credentials`.
- Cloudflare TURN credentials are generated on the server with a six-hour TTL. The TURN key and API token are never compiled into Flutter.
- ICE server refresh and `setConfiguration()` before recovery restarts; long calls proactively refresh six-hour TURN credentials after five hours.
- UDP, TCP and TLS TURN endpoints are passed through from Cloudflare's ICE server response.
- Connection state, ICE state, RTT, packet loss and available outgoing bitrate are monitored.
- Video sender bitrate, frame rate and encoder scale are adapted across good, unstable and poor network tiers. Audio tracks are not downscaled.
- Reconnect backoff, ICE restart, resumed-app recovery, pending signaling replay and call heartbeats.
- A database liveness RPC and stale-participant cleanup path for force-close/network-loss recovery.
- Native incoming/outgoing call UI via `flutter_callkit_incoming`: Android self-managed Telecom `ConnectionService`, native call notifications, system ringtone/vibration and iOS CallKit.
- Android high-priority FCM data-message background handler.
- iOS PushKit registration and native VoIP push reception in `AppDelegate.swift`, with CallKit accept/decline/end/timeout callbacks.
- Supabase Edge Functions for TURN credential issuance, device-token registration, authenticated call alert delivery, short-lived action-token issuance and one-use signed native call actions (including when the Flutter engine is not running).
- Push-token storage is private and service-role-only.
- The existing DTLS-SRTP transport remains. This does **not** add E2EE against signaling or service infrastructure.

## Backend deployment

Run these commands from the Flutter project root after linking the existing Supabase project:

```sh
supabase functions deploy connectly-turn-credentials
supabase functions deploy connectly-register-call-device
supabase functions deploy connectly-send-call-alert
supabase functions deploy connectly-call-action-token
supabase functions deploy connectly-call-action
```

### TURN relay

1. In Cloudflare, create a Realtime TURN key. The Cloudflare API token used to create/operate it needs the Calls Write permission.
2. Store the TURN key ID and API token only as Supabase Edge Function secrets:

```sh
supabase secrets set \
  CONNECTLY_TURN_KEY_ID="YOUR_TURN_KEY_ID" \
  CONNECTLY_TURN_API_TOKEN="YOUR_TURN_API_TOKEN" \
  CONNECTLY_CALL_ACTION_SECRET="$(openssl rand -hex 32)"
```

The signing secret authorizes only one native action for one recipient/call and expires after two minutes. Keep it server-side; never add it to Flutter or native build configuration.

3. Deploy `connectly-turn-credentials` after setting the secrets.

The app requests TURN credentials after authentication and receives only the temporary ICE username/credential. The long-lived Cloudflare key is not returned to Flutter.

**Free-tier cost boundary:** Cloudflare documents 1,000 GB of TURN traffic before usage charges, then $0.05/GB. Cloudflare STUN is free and unlimited. This is the only managed TURN option selected here because it has a substantial free allowance; it is not guaranteed to remain free above that quota. Monitor usage and disable TURN before the allowance is exceeded if zero spend is mandatory. If the Edge Function is not configured, the app falls back to public STUN and cannot guarantee traversal through restrictive NATs/firewalls.

## Android push and native call integration

1. Create a Firebase project (FCM is free for this use).
2. Add Android app package `com.connectly.app`.
3. Download `google-services.json` into `android/app/google-services.json`.
4. Build again. The Google Services Gradle plugin is applied only when that file exists.
5. In Firebase Console, enable the Firebase Cloud Messaging API and create a service account with permission to send messages.
6. Store the service account JSON as an Edge Function secret:

```sh
supabase secrets set FCM_SERVICE_ACCOUNT_JSON="$(cat /path/to/firebase-service-account.json)"
```

7. Android 13+ notification permission is requested at runtime. Android 14+ may require the user to allow full-screen intent in system settings. OEM battery/autostart restrictions can still delay background delivery. Android's explicit Force stop action suppresses FCM until the user opens the app again.

The CallKit plugin provides Android's self-managed Telecom `ConnectionService`; `MainActivity` uses the plugin-recommended `singleInstance` launch mode so accept/decline actions return to one Flutter engine. The plugin's native ringtone/vibration handling is used instead of a second competing Flutter ringtone loop.

## iOS CallKit and PushKit

1. Add the iOS app `com.connectly.app` to the Firebase project if FCM fallback is desired.
2. Download `GoogleService-Info.plist` and add it to the `Runner` target in Xcode (Copy Bundle Resources). Upload the APNs authentication key to Firebase Console → Project Settings → Cloud Messaging if iOS FCM fallback is also needed.
3. Enable **Push Notifications** and **Background Modes → Voice over IP + Remote notifications + Audio** for the Runner target.
4. Use a provisioning profile containing the `aps-environment` entitlement. The project includes Debug and Release entitlement files.
5. Create an APNs authentication key (`.p8`) and record its Key ID and Team ID. Configure the VoIP push topic as `com.connectly.app.voip`.
6. Set the Edge Function secrets:

```sh
supabase secrets set \
  APNS_VOIP_KEY_P8="$(cat /path/to/AuthKey_XXXXXXXXXX.p8)" \
  APNS_KEY_ID="XXXXXXXXXX" \
  APNS_TEAM_ID="YOUR_APPLE_TEAM_ID" \
  APNS_VOIP_TOPIC="com.connectly.app.voip" \
  APNS_ENVIRONMENT="production"
```

Use `APNS_ENVIRONMENT="sandbox"` for a development provisioning profile/device. Deploy `connectly-send-call-alert` again after setting secrets.

**Important platform restriction:** PushKit/CallKit wake-from-terminated-state must be tested on a real iPhone with valid Apple signing, Push Notifications capability, provisioning and APNs VoIP credentials. Apple distribution signing requires Apple Developer Program membership, which is paid. iOS may also suppress relaunch after a user force-quits the app; PushKit delivery is governed by Apple's system policy. The source integration is included, but that iOS delivery path cannot be activated or certified under a strict zero-budget constraint. Do not send VoIP pushes to devices that have not registered a valid PushKit token.

## Database migration

Apply the new migration to the same Supabase project:

```sh
supabase db push
```

Migration: `20261201220000_connectly_call_push_and_liveness.sql`

It adds private device-token storage, participant heartbeats and stale active-participant cleanup. The call repository updates liveness every 20 seconds and invokes cleanup when call lists are refreshed. The migration also creates one-use native call-action nonce storage, attempts to enable Supabase's built-in `pg_cron` extension and schedules a one-minute database cleanup job. If extension creation is restricted in the project, enable Cron from Supabase Integrations and re-run the migration; client-side opportunistic cleanup remains as a fallback.

## Security and privacy

- Never add Cloudflare TURN API tokens, TURN keys, FCM service-account private keys, or APNs `.p8` keys to Dart defines, Flutter assets, Git, or the ZIP.
- The three Edge Functions require a valid Supabase user JWT. The send function checks that the authenticated user is the call initiator and sends only to currently ringing participants.
- Device tokens are stored in a table with RLS enabled and no client grants. Edge Functions use the service role.
- Push payloads contain call ID, call type, caller display name and a short-lived one-use signed action token; no message content or SDP/ICE data is sent through push.
- WebRTC media remains DTLS-SRTP encrypted in transit. The signaling/service infrastructure can still access call signaling and this is not end-to-end encryption.

## Build and device acceptance

The authoring environment does not contain Flutter/Dart or Xcode/Android SDKs. These checks are therefore still required on a machine with the toolchains:

```sh
flutter pub get
dart format lib/features/calls lib/main.dart
flutter analyze
flutter test
flutter build apk --debug
```

Also test with two real accounts and real devices:
- Android foreground, background, locked screen and force-stopped app.
- Android notification permission denied/granted and full-screen intent denied/granted.
- iPhone foreground/background/locked/terminated (terminated requires valid PushKit provisioning).
- Wi-Fi to mobile-data handoff, weak 3G/4G, UDP blocked, TCP/TLS TURN fallback, and TURN expiry during a long call.
- Answer, decline, timeout, caller cancellation, remote hangup, force-close, app process kill, device restart, Bluetooth/headset route changes, microphone/camera permission denial.
- Confirm call records reach `ended`, `declined` or `missed` and stale participants are eventually reaped.

Do not ship as a certified release until these builds and real-device tests pass.
