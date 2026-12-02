# Connectly — Feed & Media Sharing Implementation Report

**Project:** Connectly (`bgribwhwsdpidawbevcg`, EU West)  
**Scope:** Embedded feed video playback, video posters/metadata, adaptive streaming pipeline, orphan cleanup, account-wide media deletion, post/media deletion integrity, and storage lifecycle hardening.

## Executive summary

The Flutter source and live Supabase backend have been updated. Feed videos now have an embedded player, local poster extraction and metadata probing, a private progressive-MP4 fallback, and a durable Cloudflare Stream adaptive-processing pipeline. Post deletion now queues every associated source/poster/provider asset for deletion. The existing scheduled media cleanup worker now drains this queue and performs a second orphan-object sweep. Account deletion now enumerates all Storage buckets using ownership metadata and the app's known nested path layouts, and removes Cloudflare copies before deleting the Auth user.

The Supabase database migrations were applied, and the related Edge Functions are deployed and ACTIVE. The Cloudflare provider integration is intentionally fail-closed: Cloudflare Stream account credentials/customer code have not been configured in this project. Until they are configured, video jobs remain queued and the app continues to play the private signed MP4 source. No provider charges are incurred by the worker while these settings are incomplete.

## Application changes

### 1. Embedded video playback

- Replaced the previous external playback handoff with an in-feed `video_player` surface.
- Added user-initiated play/pause, scrubbing, duration badge, full-screen playback, and a retry/error state.
- Pauses playback when the app leaves the resumed lifecycle state and before entering full screen. Videos do not autoplay in the feed.
- Uses the existing `video_player` plugin for Android, iOS and macOS, plus the existing `video_player_win` implementation for Windows.
- Android/iOS/macOS can use adaptive HLS when Cloudflare processing is ready. Windows uses signed progressive MP4 because its current Windows player backend does not support HLS. Native codec support still varies by device/OS.
- Linux and Flutter Web are not current project build targets.

### 2. Video poster and metadata generation

Added `lib/features/feed/data/feed_video_processor.dart` using the already-present `ffmpeg_kit_flutter_new_full` dependency:

- Extracts a JPEG poster frame (maximum 960 px edge).
- Probes video width, height and duration.
- Writes the poster to the private `feed-media` bucket and stores `thumbnail_path`, `width`, `height`, and `duration_ms` in `post_media`.
- Poster extraction is best-effort. If a source codec cannot be decoded on a particular device, the original video can still be uploaded and played; the Cloudflare poster can be used after provider processing when configured.
- Original video bytes are not re-encoded on the UI thread.

No new Dart dependency was added. Existing FFmpegKit license/NOTICE obligations remain applicable.

### 3. Adaptive streaming / transcoding pipeline

Added a provider-backed Cloudflare Stream workflow:

1. A database trigger creates a private transcode job for each new feed video. Existing video rows were also backfilled into the queue (there were no existing feed videos at the time of verification).
2. The worker creates a short-lived Cloudflare Direct Creator Upload URL with `requireSignedURLs=true`, reserves only the probed clip duration plus a small safety margin (or uses Cloudflare's unknown-duration mode when metadata is unavailable), uploads the private source file, and records the Cloudflare asset UID.
3. A five-minute cron worker polls processing status and updates `post_media.transcode_status` to `processing`, `ready` or `failed`.
4. The authenticated `connectly-feed-video-playback` Edge Function checks the caller's `post_media` row under RLS, issues a one-hour Cloudflare signed token, and returns the HLS manifest URL only for authorized viewers. It can also return a signed Cloudflare poster URL.
5. If the provider is not configured, a rendition is not ready, or the target is Windows, playback uses the private Supabase signed MP4 URL instead.
6. Failed provider assets are queued for deletion. If a user deletes a post while an upload is in flight, the returned provider UID is still queued for cleanup rather than becoming an orphan.

The worker handles one video per invocation, with a 50 MB source cap and retry/backoff. This keeps memory and execution use bounded relative to the current feed bucket limit.

### 4. Post deletion and associated media

- `FeedRepository.deletePost` now calls the owner-checked `connectly_delete_post` RPC instead of attempting client-side descendant-media enumeration.
- Deleting a post cascades its comments, reactions, saved rows and media metadata.
- Reposts are deliberately retained and detached from the deleted original; they are not silently deleted.
- An `AFTER DELETE` trigger queues the original feed object, generated poster, and Cloudflare asset UID in `private.media_deletion_queue`.
- The queue is private, has retry/backoff and a dead-letter state, and is processed through Storage/Cloudflare APIs rather than direct SQL deletion of Storage objects.

### 5. Orphaned media and storage lifecycle

- Updated the orphan scanner to recognize both `post_media.storage_path` and `post_media.thumbnail_path` as live feed-media references.
- The scanner retains a two-hour grace period to avoid deleting fresh/incomplete uploads.
- The existing cleanup worker now processes durable deletion jobs and then removes old unreferenced Storage objects in batches.
- The cleanup worker remains scheduled every 15 minutes. Provider deletion jobs are left unclaimed while Cloudflare credentials are absent; Storage-only cleanup continues.
- Account deletion enumerates every Storage bucket using `storage.objects.owner_id`, root user-folder paths, and nested user-folder paths used by group, community and shared media. It also includes pending provider-deletion records when enumerating the user's Cloudflare assets.
- Account deletion fails closed if the account has Cloudflare assets but Cloudflare deletion credentials are missing. It does not delete the Auth account while known third-party copies would be left behind.

## Supabase deployment

### Migrations applied

1. `20261202060804_connectly_feed_video_pipeline_and_media_lifecycle`
2. `20261202060853_connectly_reclaim_deleted_during_video_ingest`
3. `20261202061053_connectly_account_video_asset_retention`
4. `20261202061305_connectly_extend_feed_video_worker_timeout`
5. `20261202061343_connectly_reclaim_failed_cloudflare_feed_video_assets`
6. `20261202061439_connectly_index_account_video_cleanup_queue`
7. `20261202061828_connectly_feed_video_duration_aware_ingest`

The migration files are included under `supabase/migrations/` in the ZIP.

### Edge Functions deployed

| Function | Status | Version | Purpose |
|---|---|---:|---|
| `connectly-feed-video-worker` | ACTIVE | 7 | Direct upload to Cloudflare Stream and adaptive-processing polling |
| `connectly-feed-video-playback` | ACTIVE | 3 | RLS-checked signed HLS/MP4 playback and poster URLs |
| `connectly-media-cleanup` | ACTIVE | 3 | Durable media deletion queue and orphaned Storage cleanup |
| `connectly-account-delete` | ACTIVE | 5 | Account-wide Storage and Cloudflare media deletion before Auth deletion |

### Scheduled jobs verified

- `connectly-feed-video-worker-every-5-minutes` — active.
- `connectly-media-cleanup-every-15-minutes` — active.

### Storage configuration verified

`feed-media` remains private, with a 50 MiB per-object limit and the existing allowed MIME types: JPEG, PNG, WebP, GIF, MP4, MOV and WebM.

### Security review

- New transcode and media-deletion queues are in the private schema with RLS enabled and no client policies.
- Queue-claim/finish RPCs are service-role only.
- User-facing post deletion is owner-checked and exposed through a SECURITY INVOKER wrapper.
- Playback uses the caller's JWT and RLS; Cloudflare API credentials are never sent to the app.
- The Supabase security advisor shows no new exposed authenticated SECURITY DEFINER function warnings from this work. Existing warnings from the earlier moderation/auth work remain, including several pre-existing moderator/account SECURITY DEFINER functions and disabled leaked-password protection.
- The performance advisor reports many existing unused/unindexed items in the wider Connectly schema. It also reports two pre-existing duplicate index pairs on `public.messages`; these are unrelated to feed/media and were not changed here. Newly added media queue indexes have not yet been exercised by real media jobs.

## Required provider configuration before adaptive streaming is live

The following production Edge Function secrets must be set by a Supabase project Owner/Administrator in the Edge Function Secrets page:

- `CLOUDFLARE_ACCOUNT_ID`
- `CLOUDFLARE_STREAM_API_TOKEN` — Cloudflare API token with Stream Read and Stream Write permissions.
- `CLOUDFLARE_STREAM_CUSTOMER_CODE` — the customer code used in `customer-<CODE>.cloudflarestream.com` playback URLs.

Do not paste the Cloudflare API token into chat, source code, or the repository. The worker intentionally returns `configured:false` and leaves jobs queued until all three values exist. The original signed MP4 path remains available in the meantime. Cloudflare Stream is a separately billed service; review current storage/delivery pricing and configure usage alerts before enabling it for production.

## Validation and limitations

- Supabase migrations applied successfully; Edge Functions are ACTIVE; both cron jobs are active.
- Database checks confirmed the `post_media` fields, queue functions, trigger definitions, function grants, private `feed-media` bucket and 50 MiB cap.
- No feed videos, transcode jobs or deletion jobs existed at verification time. No user posts, uploaded media or accounts were created/deleted for tests.
- ZIP and project structure checks are performed before delivery.
- Flutter, Dart, Deno and psql executables are not installed in this authoring environment. Therefore `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, native Android/iOS/macOS/Windows builds, and Deno test suites could not be run here.
- No real device video upload, FFmpeg codec poster extraction, Cloudflare ingest, HLS playback, Windows MP4 codec test, Storage object deletion, or MFA account deletion was executed end-to-end. These require the SDK/toolchain, real test media/accounts and the provider secrets above.

**Honest status:** source implementation and Supabase database/Edge Function deployment are delivered. Embedded MP4 playback and local poster extraction are implemented in source but still need a Flutter build/device test. Adaptive streaming is wired and deployed but is not live until Cloudflare secrets are configured and a real video is verified end-to-end.
