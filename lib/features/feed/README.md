# Feed feature

- `data/feed_repository.dart` owns Supabase feed reads, keyset cursors, post/media writes, reactions, comments/replies, reposts, saved posts and private-media signed URLs.
- `domain/feed_input_rules.dart` contains deterministic composer/comment validation; its tests live in `test/feed/`.
- `domain/feed_providers.dart` exposes the repository through Riverpod.
- `presentation/feed_pages.dart` contains the responsive home feed, composer, post cards, comment/reply sheet and saved-post screen.

The `feed-media` bucket must remain private. The app's signed URL requests depend on the storage policy that checks the owning post's RLS visibility. Never replace the policy with a public bucket setting.


## Feed video pipeline

- Video uploads preserve the original file in the private `feed-media` bucket. The app uses the existing FFmpegKit dependency to extract a JPEG poster and probe width, height and duration before writing `post_media` metadata.
- The feed player is embedded: `video_player` covers Android/iOS/macOS and `video_player_win` covers Windows. Playback is user-initiated; no feed video autoplays.
- Every new video is enqueued for Cloudflare Stream adaptive processing. The worker uploads the private source file, polls processing state, and stores only the provider asset UID. Playback tokens are generated server-side after the caller-scoped `post_media` query passes RLS. HLS is used on Android/iOS/macOS; Windows uses a short-lived signed MP4 URL.
- The pipeline is fail-safe: without Cloudflare credentials, jobs stay queued and the original signed MP4 remains playable. Do not make the bucket public or persist provider bearer tokens in the client.
- Deleting a post cascades comments/reactions/saves/media metadata. A database trigger records source, poster and Cloudflare assets in a private deletion queue; the scheduled worker removes them through Storage/Cloudflare APIs with retries. Reposts are retained and detached from the deleted original.
- The orphan sweeper includes poster paths in its live-reference check. Account deletion enumerates Storage owner metadata plus the app's nested user-folder conventions and removes associated Cloudflare Stream copies before deleting the Auth account.
