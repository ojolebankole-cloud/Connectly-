# Connectly — Milestone 5: Home feed and social networking

## Product scope and source alignment

This milestone follows the exact scope in `docs/CONNECTLY_COMPLETE_PRODUCT_ROADMAP.txt`: home screen, social feed, text/photo/video/multiple-image posts, reactions, comments, replies, sharing, editing, deletion, saved posts, pagination and a feed-ranking foundation. It extends the existing Flutter/Riverpod/GoRouter architecture and the already-connected Supabase backend. Supabase remains the system of record and private source-media store; Cloudflare Stream is an optional external processor/CDN for adaptive renditions only.

The broader product blueprint specifies that the first feed should use chronological or simple rule-based ordering before any advanced recommendation system. The current ranking is therefore a transparent foundation, not a machine-learning recommender.

## Included application implementation

- Replaced the Milestone 2 design preview home page with a live, authenticated home feed.
- Responsive single-column feed with a constrained desktop content width, adaptive Connectly navigation, pull-to-refresh, compose entry point and saved-post navigation.
- Create text-only posts, photo posts, one-video posts and multi-image posts (up to 10 attachments).
- JPG/JPEG, PNG, WebP and GIF images; MP4, MOV and WebM videos. Each file is limited to 50 MB by client validation and Storage bucket configuration.
- Per-post Public or Followers audience selection. Private-profile posts remain visible only to accepted followers, and blocked users cannot read the author's posts.
- Six reactions: like, love, laugh, wow, sad and angry. Tap toggles Like; long-press opens the reaction selector.
- Comments and one-level reply composition in the feed interface. The database supports parent-comment relationships for future threaded expansion.
- Share/repost records that reference the original post and allow an optional note. The original content is not copied into a second public post.
- Edit post text/audience; delete posts; save and unsave posts; saved-post list.
- Keyset pagination by `(created_at, id)` with a 15-post page size, avoiding offset pagination drift as new posts arrive.
- “Latest” chronological mode and “For you” rule-based ranking using recent activity, reactions, comments, shares and recency. Ranking is currently applied to loaded pages on the client; it is not a global recommendation engine.
- Profile links from post authors and reuse of the existing profile-media avatar URLs.
- Automated pure input-rule tests for post and comment validation.

## Data model and access control

The following Supabase objects were added:

- `public.posts` — author, text, audience, optional shared-post reference and timestamps.
- `public.post_media` — ordered media metadata and Storage object path.
- `public.post_reactions` — one reaction per user per post, with a constrained reaction vocabulary.
- `public.post_comments` — comments and replies with parent references.
- `public.saved_posts` — per-user saved-post collection.
- `public.feed_post_stats` — security-invoker aggregate view for reaction/comment/share counts and the ranking foundation.
- `private.can_view_post` and `private.can_interact_with_post` — non-exposed policy helpers that apply account privacy, accepted follows, blocks and restrictions.

RLS is enabled on every new public table. Policies limit post ownership, editing/deletion, reaction ownership, comment ownership, saves and media metadata. Restricted users cannot add reactions or comments to the restricting author's posts. Blocking is enforced for feed reads. Post and comment identity fields are protected by database triggers.

`feed-media` is a **private** Storage bucket. Files use `<user-uuid>/<post-uuid>/...` paths. Authenticated object reads are authorized against the parent post's privacy and block rules, and the app obtains short-lived signed URLs. This is deliberate: making feed media public would bypass private-account post visibility. The separate `profile-media` bucket remains public for public identity assets, as documented in Milestone 4.

Deleting a post cascades its comments, reactions, saved rows and media metadata. Reposts are intentionally retained and detached from the deleted original. A database trigger queues original video/image objects, generated posters and Cloudflare renditions for deletion through Storage/provider APIs. A two-hour orphan sweep provides a second recovery path. Account deletion enumerates Storage owner metadata and known nested user-folder layouts, and removes Cloudflare assets before deleting the Auth account.

## Database migrations applied to Connectly

Project: `Connectly` (`bgribwhwsdpidawbevcg`, `eu-west-1`).

1. `20261130174340_create_connectly_social_feed`
2. `20261130174746_harden_feed_relationships_and_updated_at`
3. `20261130174849_protect_feed_media_and_content_ownership`
4. `20261130175433_restrict_feed_table_privileges_to_authenticated`

The matching SQL migration files are included in `supabase/migrations/` for source control and future environments. The migrations were applied directly to the existing Supabase project; they do not reset or replace the database.

## Deliberate boundaries / not claimed

- Feed video now has an embedded player, locally generated poster thumbnails, probed duration/dimensions, a durable Cloudflare Stream transcoding queue, signed HLS playback on HLS-capable targets, and a private signed-MP4 fallback. Cloudflare Stream is not yet configured in this Supabase project, so HLS jobs remain queued until the required provider secrets are set.
- Multi-image layout is a responsive grid; there is no carousel editor or image cropper in this milestone.
- Replies are presented one level deep in the current UI; database parent relationships permit a later threaded conversation UI.
- “For you” is a simple activity/recency score, calculated for the fetched page. It is not personalized machine learning, global ranking, trending discovery or a moderation classifier.
- Share/repost references the original post. If the original becomes unavailable to a viewer under RLS, its nested original preview is intentionally not returned to that viewer.
- No reporting, content moderation console, hashtag search, mentions, push notifications or realtime feed subscription is claimed; those belong to later moderation/discovery/notification work.
- Feed source media consumes Supabase Storage and bandwidth quotas. The bucket enforces 50 MB per file and allowed MIME types. Cloudflare Stream is optional and separately billed; without its account ID, API token and customer code configured as Edge Function secrets, the worker leaves adaptive jobs queued and the app continues to play private signed MP4 sources.
- A public account's public posts are readable by authenticated Connectly users. Anonymous public feed browsing is not enabled in this initial authenticated feed.

## Acceptance and validation status

| Phase | Implementation status |
|---|---|
| 5.1 Home screen | Live home feed replaces preview screen |
| 5.2 Social feed | Supabase-backed feed and post cards |
| 5.3 Text posts | Implemented |
| 5.4 Photo posts | Implemented |
| 5.5 Video posts | Embedded in-feed player, private signed MP4 fallback, local posters/metadata, Cloudflare Stream HLS queue and signed playback endpoint (provider secrets pending) |
| 5.6 Multiple-image posts | Up to 10 images, responsive grid |
| 5.7 Likes and reactions | Six reaction types |
| 5.8 Comments | Implemented |
| 5.9 Replies | One-level UI; parent-comment schema supports threading |
| 5.10 Post sharing | Share/repost with optional note and original reference |
| 5.11 Post editing | Text and audience editing |
| 5.12 Post deletion | Owner-checked RPC, relational cascade, repost detachment, durable source/poster/provider deletion queue and orphan recovery |
| 5.13 Saved posts | Save, unsave and saved list |
| 5.14 Feed pagination | Keyset cursor pagination |
| 5.15 Feed ranking foundation | Activity/recency scoring and “For you” ordering of loaded pages |

Supabase migration application and database configuration were performed. The Supabase advisor is checked after schema changes. Flutter/Dart SDK validation (`flutter pub get`, `dart format`, `flutter analyze`, `flutter test`) and Android/iOS/Windows/macOS builds have not been executed in this authoring environment. No real uploaded video was used to test FFmpeg poster extraction or Cloudflare transcoding. GitHub Actions is the intended SDK validation path. Real multi-account privacy, media upload, playback handoff, post lifecycle and platform UI acceptance tests remain required before marking the milestone fully accepted.

**Status: source implementation and Supabase schema delivered; automated, end-to-end and four-platform acceptance validation pending.**
