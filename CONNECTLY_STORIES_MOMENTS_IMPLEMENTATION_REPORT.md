# Connectly — Stories & Moments Improvements

**Scope:** Story reply/inbox integration, notification delivery, story-media expiry and archive retention, media lifecycle hardening, moderation appeals/review workflow, and automated moderation assessment.

## Implemented

### 1. Story replies are now inbox conversations
- Story reply submission calls a server-side transactional RPC instead of inserting only into `story_replies`.
- The RPC validates the signed-in author, story visibility/expiry, reply mode, follower relationship where required, and mutual blocks.
- It creates or reuses the direct conversation, ensures both participants are members, stores the `story_replies` row, and inserts a normal direct message in the same transaction.
- The direct message carries a `story_reply` marker and a bounded caption snapshot so the inbox can render a compact “STORY REPLY” context card even if the story later expires.
- The Story Replies screen can open the corresponding direct chat. The messaging inbox preview labels these messages “Story reply”.

### 2. Story reply notifications
- The normal direct-message notification trigger creates the durable outbox record for the story reply.
- A follow-on database trigger labels the outbox event “Replied to your story” and adds a `story_reply` payload marker.
- The deployed FCM worker (version 4) preserves the existing notification tap route and sends the story-specific notification body.
- The worker remains safe when Firebase is not configured: it leaves pending events queued rather than dropping them.

### 3. Story and archived-media lifecycle
- The existing 15-minute cleanup schedule remains active.
- Expired stories with archive disabled are removed on the next cleanup pass.
- Archived stories stay private to their owner for up to 365 days after the story's 24-hour viewing window ends. At the retention boundary, the story row and dependent story-media metadata cascade away.
- The existing orphan sweeper then deletes the unreferenced Storage object through the Storage API after a two-hour safety grace period. Failed Storage deletions remain eligible for retry on a later pass.
- Story publishing now treats immediate Storage cleanup as best-effort and still removes the failed story record; the scheduled orphan sweep handles transient Storage deletion failures.
- Direct authenticated inserts into `story_replies` are revoked; a database guard rejects forged `story_reply` messages without a matching pending Story reply row, ensuring all replies use the atomic inbox bridge.
- The Story composer now tells users the archive retention period.

### 4. Moderation appeals and independent review
- Appeals reviewers explicitly claim an appeal before making a decision.
- Claims are row-locked and exclusive; a second reviewer cannot take an appeal already assigned to another reviewer.
- The original moderator cannot claim or review their own moderation action.
- The review UI shows whether an appeal is awaiting review, assigned to the current reviewer, or assigned to another reviewer.
- Final decisions still require a written reason of at least 10 characters and up to 3,000 characters.
- Existing overturned-decision restoration logic remains in place for reported Stories, Moments, posts, group/community messages and account restrictions.
- New public RPCs are SECURITY INVOKER wrappers; privileged implementations live in the non-exposed `private` schema with explicit grants and checks. The new RPCs no longer add exposed SECURITY DEFINER findings to Supabase's security advisor.

### 5. Automated moderation assessment
- Automated AI image/video/text moderation was deliberately not enabled. No moderation provider was approved/configured and no user-consent/data-sharing policy exists for sending private uploads to an external classifier.
- Existing report intake and trusted human moderation remain available. A classifier can be added when the project owner chooses a provider, retention policy and consent model.

## Files changed

- `lib/features/stories/data/story_repository.dart`
- `lib/features/stories/presentation/story_pages.dart`
- `lib/features/messaging/data/messaging_repository.dart`
- `lib/features/messaging/presentation/messaging_pages.dart`
- `lib/features/security/data/privacy_security_repository.dart`
- `lib/features/security/presentation/privacy_security_pages.dart`
- `supabase/functions/connectly-message-notification-worker/index.ts`
- `supabase/migrations/20261202090000_connectly_story_inbox_retention_and_appeal_claims.sql`
- `supabase/migrations/20261202090500_connectly_story_reply_notification_labels.sql`
- `supabase/migrations/20261202091000_connectly_story_and_appeal_rpc_hardening.sql`
- `supabase/migrations/20261202091500_connectly_enforce_story_reply_inbox_bridge.sql`
- `docs/moments/MILESTONE_7_STATUS.md`

## Supabase deployment and verification

Project: `bgribwhwsdpidawbevcg`.

- All three migrations applied successfully.
- Verified new message/story-reply/appeal columns exist.
- Verified public RPC wrappers are SECURITY INVOKER and callable by authenticated users; privileged implementations are private.
- Verified the story reply notification trigger exists.
- Verified the media cleanup cron job remains active on `*/15 * * * *`.
- Verified `connectly-message-notification-worker` is ACTIVE at version 4.
- Re-ran Supabase security advisors: the newly added story/appeal RPCs no longer appear in the exposed SECURITY DEFINER warning list. Older project findings remain and are documented in the milestone status.
- No test stories, test accounts, appeal rows or production media were created/deleted for validation.

## Remaining workflow boundary

Appeal submission still requires an authenticated session. The existing app explains that a public appeal intake for accounts that are fully signed out is not configured. I strengthened the in-app claim/review workflow, but did not invent an email-identity verification channel without a configured, secure delivery flow.

## Important remaining external setup

`FCM_SERVICE_ACCOUNT_JSON` is not configured in Supabase. Firebase app configuration (`google-services.json` / `GoogleService-Info.plist`), FCM HTTP v1 and APNs setup also need to be in place. Until then, story-reply notification events are durably queued but real device push delivery is not complete.

## Build/test limitation

Flutter, Dart and Deno are not installed in the authoring environment. I could not run `flutter pub get`, `dart format`, `flutter analyze`, Flutter tests or Android/iOS builds. Lightweight Dart delimiter checks, `pubspec.yaml` parsing, SQL migration application and remote Supabase schema/function/trigger/cron checks passed. Run the app's CI build and test with two real accounts before release.
