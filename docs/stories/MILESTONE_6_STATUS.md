# Connectly — Milestone 6: Stories

## Scope delivered

- 6.1 Stories tray: grouped by author, unseen-first ordering, current-user story entry and add-story shortcut.
- 6.2 Story creation: one photo or video, optional caption, audience and reply controls.
- 6.3 Photo stories: image rendering with timed progression and tap navigation.
- 6.4 Video stories: embedded playback through Flutter `video_player`, with Windows support supplied by `video_player_win`.
- 6.5 Story viewer: full-screen viewer, progress, author identity, caption, previous/next navigation, and close/delete controls.
- 6.6 Story reactions: six quick reactions, one current reaction per viewer/story.
- 6.7 Story replies: text replies persisted in Supabase and visible to the story owner in a replies screen.
- 6.8 Story viewers: unique viewer records and author-only viewer list.
- 6.9 Story privacy: public or accepted-followers audience, profile-private gating, mutual block prevention, restriction-aware reactions/replies, and per-story reply permissions (everyone/followers/none).
- 6.10 Automatic 24-hour expiration: `created_at`, `expires_at` and the archive preference snapshot are forced by a PostgreSQL before-insert trigger; `expires_at` is set to server time + 24 hours; active story queries and RLS/storage policies reject expired stories. Expiration is time-based and does not depend on the app being open or a client cleanup task.
- 6.11 Story archive: expired stories with archive enabled remain privately accessible to their owner; archive preference applies to new stories. Owners can view or delete archived stories.

## Backend objects

- `public.stories`
- `public.story_media`
- `public.story_views`
- `public.story_reactions`
- `public.story_replies`
- `profiles.story_archive_enabled`
- `private.can_view_story`
- `private.can_interact_with_story`
- `private.can_reply_to_story`
- Private Storage bucket `stories-media`

RLS is enabled on all five new public tables. `anon` and `public` table privileges are revoked. Audience, expiry, profile privacy, accepted follows, blocks, reply permissions, author ownership and private media access are enforced by PostgreSQL policies. Story media is never placed in a public bucket.

## Expiration and archive semantics

A story expires exactly 24 hours after its server-side `created_at` timestamp. It immediately disappears from other users' active queries and its media cannot be signed for other viewers after expiry. Non-owner media URLs are capped at one hour and never outlive the story's expiry timestamp. The owner may continue to read an expired story only if archive was enabled for that story when it was created. No cron job is required for expiry correctness: the database evaluates `expires_at` at read time. Expired rows and media remain stored until the owner deletes them, or until a future retention/cleanup subsystem is introduced. Stories published while archive is disabled become inaccessible to the owner after expiry, so their storage objects require that future cleanup subsystem. The archive screen currently retrieves the most recent 200 archived stories; the tray fetches up to 250 active stories.

## Validation and known boundaries

- Automated input-rule tests were added; they have not been executed because the authoring environment has no Flutter/Dart SDK.
- Supabase migration and RLS/storage configuration are applied and checked separately (see delivery notes).
- Real multi-account tests, video codec/device tests and four-platform builds remain pending in GitHub Actions / platform environments.
- One media item per story is intentional in this milestone; multi-segment story composition is not included.
- Story replies are persisted in Connectly's story-reply table and shown to the author; they are not yet mirrored into the messaging inbox or push notifications.
- Video decoding depends on installed platform codecs; Windows playback uses the OS Media Foundation codecs.

## Supabase migrations applied

1. `20261130180400_create_connectly_stories`
2. `20261130180649_harden_connectly_stories_table_privileges`
3. `20261130180728_enforce_server_story_expiry_and_archive_preference`
4. `20261130180822_enforce_story_archive_visibility`
5. `20261130180903_enforce_single_media_per_story`
6. `20261130181111_enforce_story_interaction_restrictions`

The connected Supabase project reports all five Stories tables with RLS enabled, zero `anon` table grants, exactly the required authenticated table privileges, a private 50 MB `stories-media` bucket, and no current security/performance/health advisor warnings.
