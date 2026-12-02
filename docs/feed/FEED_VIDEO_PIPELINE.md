# Connectly Feed Video Pipeline

## Client behavior

1. The selected source is uploaded unchanged to the private `feed-media` bucket.
2. Before upload, the app uses the existing `ffmpeg_kit_flutter_new_full` dependency to extract a 960 px maximum-edge JPEG poster and probe video dimensions/duration. Poster extraction is best-effort; a valid video upload is not rejected if a device codec cannot generate a poster.
3. `post_media` stores the source path, optional poster path, media dimensions, duration and transcode state. A database trigger enqueues every video.
4. Feed playback is embedded and user initiated. Android/iOS/macOS use `video_player`; Windows uses `video_player_win`. The player requests a short-lived playback URL from `connectly-feed-video-playback`.
5. When adaptive processing is ready, HLS is returned on Android/iOS/macOS. Windows and provider-not-ready states use the private signed MP4 source.

## Adaptive streaming provider setup

The deployed worker uses Cloudflare Stream. Set these Supabase Edge Function secrets in the project's Edge Function Secrets page (never commit them or send them in chat):

- `CLOUDFLARE_ACCOUNT_ID` — the Cloudflare account identifier.
- `CLOUDFLARE_STREAM_API_TOKEN` — an API token scoped to Stream Read and Stream Write for the target account.
- `CLOUDFLARE_STREAM_CUSTOMER_CODE` — the customer code shown in the Cloudflare Stream manifest URL (the `customer-<CODE>.cloudflarestream.com` hostname).

Cloudflare Stream is a separately billed service. Review its storage/delivery pricing and set usage alerts/limits before enabling it for production. The worker is scheduled every five minutes. It uploads one source video per run (maximum 50 MB), reserves provider storage using the probed clip duration plus a small margin (or unknown-duration mode when metadata is unavailable), polls processing state, and uses `requireSignedURLs=true`. Playback URLs are signed for one hour and are not written into public rows.

The worker deliberately leaves jobs queued until all three secrets are configured, avoiding provider charges for a partially configured pipeline. Feed playback continues through the signed Supabase MP4 fallback. Once the secrets are set, verify a test video reaches `post_media.transcode_status='ready'` and that the playback function returns HLS only for an authorized viewer.

## Deletion and retention

- Deleting a post is an authenticated, owner-checked database RPC. Relational children cascade; reposts are detached rather than deleted.
- An `AFTER DELETE` trigger enqueues the source object, generated poster and Cloudflare asset UID in a private deletion queue.
- `connectly-media-cleanup` processes the queue using the Storage API and Cloudflare API, with exponential retries and a dead-letter state after repeated failures. The same worker retains the existing two-hour orphan sweep and 15-minute schedule.
- Account deletion removes all Storage objects owned by the account, including known nested path layouts, and deletes Cloudflare assets before deleting the Auth user. If Cloudflare assets exist but provider credentials are missing, account deletion fails closed rather than leaving third-party copies behind.

## Platform and licensing notes

- Current configured app targets: Android, iOS, macOS and Windows. Linux/Web are not currently built targets.
- HLS support depends on platform player/codec support. Windows uses the original MP4 path for compatibility.
- FFmpegKit is already a project dependency; no new Dart package was added. Preserve its exact per-platform native license/NOTICE files and LGPL compliance materials before publishing application binaries.
- No server-side video bytes are processed by a Supabase SQL function. Large-file ingest and transcoding run in the Cloudflare Stream service; the Edge Function only transfers files up to the existing 50 MB feed limit.
