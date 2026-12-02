# Connectly Messaging & Communities — Implementation Report

## Scope and preservation

This update is layered onto the supplied `CONNECTLY_PRIVACY_MODERATION_UPDATE-1.zip` source. Existing direct messages, group conversations, community channels, membership, reactions, media uploads, voice notes, moderation, and call flows are retained. No conversation history was deleted or rewritten.

## Implemented

### 1. Older-message pagination and large histories

- Direct, group, and community message queries now use keyset pagination with a stable `(created_at, id)` cursor.
- Each request loads 60 messages. Older pages are fetched only when the user scrolls near the top.
- New/reaction/receipt realtime events merge into the currently loaded history instead of replacing it with only the latest page.
- Scroll position is compensated when older messages are prepended.
- Database indexes support the conversation/group/channel cursor order.
- Conversation unread counts no longer download every message ID and receipt. A scoped count query uses the member's `last_read_at` cursor and respects blocks.
- Direct-message send retries use a stable UUID `client_nonce` and a unique `(sender_id, client_nonce)` index. A retry after an ambiguous network timeout cannot create a duplicate message or duplicate notification.
- Offline direct text messages retain their nonce and reply target in secure local queue storage. Only transport-level failures are queued; server-side validation/auth errors are shown instead of being silently retried.

### 2. Replies and community attachments

- Added `reply_to_id` to community messages, with a self-reference and same-channel validation.
- Direct, group, and community replies are validated server-side: the target must be in the same conversation/scope, must not be deleted, and must not be hidden by a block.
- Added reply selection and a reply composer strip to group and community chats.
- Community channels support images, video, audio, documents/files and recorded voice notes through the existing scoped media upload flow.
- Community voice notes are uploaded as audio media and displayed through the shared attachment preview.
- Group voice-note recording is now exposed in the group composer; reply targets are retained for group attachments and voice notes.

### 3. Shared-group and direct-message blocking

- Direct-message SELECT access now filters messages from a user who is blocked in either direction.
- Group and community visibility continues to use the existing per-message block filter. A blocked pair can remain in the same group/community; each side's messages are hidden from the other, while the rest of the group continues normally.
- Group/community message notifications are not queued for a recipient who has blocked the sender or is blocked by the sender.
- Replying to a blocked member's message is rejected server-side. This prevents reply previews and notification events from becoming a side-channel around the block.

### 4. Replies, mentions and push notifications

- Added user notification preferences for direct, group and community messages, including an optional "mentions and replies only" mode.
- Database insert triggers create durable, idempotent outbox events for direct, group and community messages.
- Notifications identify replies and typed `@username` mentions. Notification content is intentionally generic and does not include the message body, so private message text is not copied into push payloads or lock-screen previews.
- Added an authenticated device-token registration Edge Function and a service-role notification worker.
- Added an every-minute worker schedule, bounded batches, retry/backoff, dead-letter status after repeated failure, and removal of invalid FCM tokens.
- Flutter registers its FCM token, shows foreground message notifications locally, relies on FCM/OS notification presentation while backgrounded or terminated, and routes notification taps to the relevant direct chat, group, or community channel.
- Added an in-app notification-preferences dialog.

## Supabase deployment

The connected Supabase project has the following deployed functions:

- `connectly-register-message-device` — ACTIVE, JWT verification enabled.
- `connectly-message-notification-worker` — ACTIVE, protected by a private cron secret; JWT verification disabled because it is invoked only by the scheduled worker with its separate secret.

The database migrations add:
- message cursor indexes and community reply support;
- server-side reply validation and direct block-aware reads;
- notification preferences, push-device registry and notification outbox;
- message notification triggers and service-role claim/finish RPCs;
- stable direct-message nonce uniqueness and unread cursor counting;
- a one-minute notification worker schedule.

The notification worker currently remains in a safe queued state until the project owner configures the Firebase service-account secret described below. It returns a non-error `configured:false` status while that secret is absent; it does not discard queued notifications.

## Required owner configuration for actual push delivery

Set the Supabase Edge Function secret `FCM_SERVICE_ACCOUNT_JSON` to the Firebase service-account JSON for the same Firebase project used by the Android/iOS app. Enable the Firebase Cloud Messaging HTTP v1 API and configure APNs credentials in Firebase for iOS. Do not commit the service-account JSON to this repository and do not send it in chat.

After setting the secret, verify that:
1. the app has its Firebase platform configuration (`google-services.json` on Android and `GoogleService-Info.plist` on iOS);
2. notification permission is granted on the device;
3. the device appears in `public.connectly_push_devices`;
4. a test message produces a `sent` row in `public.connectly_message_notification_outbox`;
5. foreground, background, and terminated-state notification taps open the correct conversation/channel.

Until this external Firebase configuration and a fresh mobile build are completed, server-side outbox creation is active but actual push delivery is not yet proven end-to-end.

## Signal Protocol encryption — intentionally not activated

The supplied source already contains Supabase E2EE device-directory/envelope scaffolding and a migration guard that prevents Signal mode from being enabled before a reviewed client release. This update preserves that guard.

The source contains no production Dart Signal client, no durable Signal stores, no per-device session serialization, no safety-number verification UI, and no encrypted attachment pipeline. Those are not interchangeable with simply encrypting the `body` column.

I did not add the currently available Dart `libsignal` wrapper as an unreviewed dependency. Its pub.dev listing identifies an unverified uploader and AGPL-3.0 licensing; its own documentation also warns that in-memory stores are demo-only and that production stores must durably commit every ratchet/pre-key mutation before releasing ciphertext/plaintext, with operations serialized per remote device. Its bundled native `libsignal` license and static-link notices require separate review. A partial client implementation or an in-memory store could cause message-key reuse and loss of forward secrecy after a crash/restore. Therefore `signal_v1` remains guarded and existing messages are not falsely labelled end-to-end encrypted.

A proper Signal release still requires an explicit licensing decision, reviewed library/version, durable encrypted implementations of all six stores (identity, session, one-time pre-key, signed pre-key, Kyber pre-key and sender-key), transaction/fsync guarantees, per-device serialization, pre-key replenishment, multi-device fan-out, safety-number/key-change verification, encrypted media, and interoperability/security tests. Until those pass, the app must continue to describe the existing server-side transport/storage protection accurately rather than claim Signal E2EE.

## Validation and limitations

- Supabase migrations were applied successfully and the two Edge Functions are deployed and ACTIVE.
- Database checks confirmed the pagination indexes, community reply column, three notification triggers, notification cron job and private cron secret.
- The FCM service-account secret is not present in the project, so actual FCM sends were not attempted.
- No real user messages, device tokens, memberships or media objects were changed for test purposes.
- Flutter, Dart and Deno are not installed in this execution environment. `flutter pub get`, `dart analyze`, `flutter test`, Edge Function local tests and physical Android/iOS foreground/background tests could not be run.
- Run `flutter pub get`, `dart format`, `flutter analyze`, and `flutter test` before building. Then validate FCM on physical devices with the Firebase configuration above.
