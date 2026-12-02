# Connectly — Milestone 7: Stories and Moments

## Delivered source scope

- Moments discovery screen with For You, Following and Trending feeds, pull-to-refresh and cursor-style page loading.
- Full-height vertical media cards with video playback controls and photo display.
- Photo/video upload (JPG, PNG, WebP, MP4, MOV, WebM), 100 MB client and private-bucket limit, caption up to 2,200 characters.
- Caption hashtag extraction and normalized hashtag records; @username extraction and mention linking to existing profiles.
- Like/unlike, comments, bookmark/save, copy-share reference and creator profile navigation.
- Story tray, single-photo/video story publishing, reactions, views, replies, archive preference and private archive.
- Story replies now atomically create a direct conversation message, preserve a compact story-caption context, and appear in the normal messaging inbox.
- Story reply notifications enter the existing durable messaging notification outbox and are labelled as story replies by the FCM worker.
- Expired non-archived story rows are removed by the scheduled media cleanup job. Archived stories are retained privately for up to 365 days after the 24-hour viewing window, then their metadata is removed and the orphaned Storage object is swept.
- Story upload failure cleanup is best-effort and leaves any failed Storage deletion for the scheduled orphan sweep.
- Report workflow for spam, nudity, violence, harassment, hate, misinformation, copyright and other concerns.
- Appeals now have exclusive reviewer claiming, independent-reviewer enforcement, required written decision reasoning and protected restoration logic for overturned actions.
- Private Storage media with signed URLs and RLS-aware visibility, accepted-followers/private-profile checks and block protection.

## Backend model and lifecycle

`stories`, `story_media`, `story_views`, `story_reactions`, `story_replies`, `moments`, `moment_hashtags`, `moment_mentions`, `moment_likes`, `moment_comments`, `moment_bookmarks`, `moment_reports`, `moment_views`, and `moment_shares`; private `stories-media` and `moments-media` buckets. Story reply RPC validates story visibility, expiry, reply permissions and blocks, then creates the story reply and direct message in one transaction. Existing direct-message notification triggers enqueue the reply for delivery.

The existing media cleanup Edge Function remains scheduled every 15 minutes. It gives orphaned uploads a two-hour safety window, removes expired unarchived stories, and retains archived story assets for 365 days after story expiry. Actual object deletion is performed through the Supabase Storage API, not by deleting rows from `storage.objects`.

## Moderation boundary

Story and Moment reports are handled by the existing protected moderation queue. Appeals are claimed by one eligible reviewer at a time; the reviewer must be independent from the original moderator. Decisions require a 10–3,000 character reason, are recorded in moderation history, and overturned actions restore the affected content/account restriction through the protected workflow.

An external AI image/video/text classifier has not been enabled. There is no approved moderation-provider secret or configured user-consent/data-sharing policy in the project, so silently transmitting private user uploads to a third party would be inappropriate. Human review and user reporting remain active; a classifier can be added later once the owner chooses the provider and consent model.

## Known limitations / validation

- Appeal submission remains authenticated-session only. A public appeal intake for fully signed-out accounts still needs a secure identity-verification and email-delivery flow.

- FCM delivery for story reply notifications uses the existing Connectly notification pipeline. The worker is deployed, but `FCM_SERVICE_ACCOUNT_JSON` is still not configured in Supabase; notifications remain safely queued until Firebase credentials and app platform configuration are supplied. End-to-end push delivery is therefore not yet proven.
- Media uploads are standard Supabase Storage uploads, not resumable/TUS uploads; 100 MB is a hard cap, not a guarantee every mobile network will upload reliably.
- Playback uses platform video-player codecs; there is no transcoding, adaptive bitrate ladder, CDN rendition pipeline, thumbnails or preloading queue.
- Feed pagination and profile feed still need live data testing. Trending is a rule-based sort, not a trained recommendation model.
- No test accounts or sample stories were created and no production user content was changed for verification.
- Supabase migrations applied successfully and database schema/function/trigger/cron state was inspected. The Supabase security advisor no longer flags the newly added story-reply or appeal RPC wrappers as exposed SECURITY DEFINER functions. Existing project-wide findings remain, including earlier moderator/bootstrap RPC warnings and disabled leaked-password protection.
- Flutter/Dart SDKs are not installed in the authoring environment. `flutter pub get`, `dart format`, `flutter analyze`, automated Flutter tests and Android/iOS builds could not be run here. Lightweight delimiter/YAML checks passed; CI and real multi-account/device testing are still required.

## New Supabase migrations

- `20261202090000_connectly_story_inbox_retention_and_appeal_claims`
- `20261202090500_connectly_story_reply_notification_labels`
- `20261202091000_connectly_story_and_appeal_rpc_hardening`
- `20261202091500_connectly_enforce_story_reply_inbox_bridge`
