# Connectly architecture

Connectly uses a feature-first Flutter application structure.

- `lib/app`: application composition, routing and compatibility theme export.
- `lib/core`: cross-cutting environment, errors and logging.
- `lib/design_system/tokens`: centralized visual tokens and breakpoints.
- `lib/design_system/theme`: Material light/dark themes, theme-mode provider and motion helpers.
- `lib/design_system/components`: shared reusable UI primitives.
- `lib/design_system/layout`: responsive application shell and navigation patterns.
- `lib/features`: product feature modules, isolated by feature boundary.
- `lib/shared`: cross-feature non-visual utilities and other shared helpers.

Feature modules should consume shared components through the design-system barrel and use `Theme.of(context)`/`AppTokens` rather than hardcoded visual values. The design system must not import feature modules. Feature-specific components remain inside their owning feature folder.

The app is intended to share business logic and design tokens across Android, iOS, Windows and macOS, while adapting navigation and layout to screen size and input modality.


## Authentication and backend integration (Milestone 3)

- `lib/features/auth/data`: Supabase Auth and profile repository operations.
- `lib/features/auth/domain`: Riverpod providers for the auth repository, Supabase client and auth-state stream.
- `lib/features/auth/presentation`: splash, welcome/onboarding, account registration/sign-in, verification, recovery, username, profile setup and session-management screens.
- `supabase/migrations`: versioned SQL migrations applied to the connected Connectly Supabase project.
- Supabase Auth is the single identity provider. PostgreSQL `public.profiles` stores only public-facing profile fields and onboarding state; RLS is enabled.
- The Flutter client contains only the project URL and publishable key. Privileged Supabase keys and provider credentials must remain server-side.

## User profiles and social identity (Milestone 4)

- `lib/features/profiles/data`: Supabase profile, media, relationship, block/restrict and verification-request operations.
- `lib/features/profiles/domain`: Riverpod profile repository and profile lookup providers.
- `lib/features/profiles/presentation`: profile view/edit, image upload, people search, follow requests, follower/following lists, privacy settings and moderation relationship screens.
- `public.profiles` remains the canonical identity row keyed to `auth.users`. `user_follows`, `user_blocks`, `user_restrictions` and `verification_requests` hold social relationships separately.
- `profile-media` is a public bucket for public identity imagery; writes are limited to each authenticated user's UUID folder. Do not store private content in it.
- RLS policies and database triggers enforce relationship ownership, private-account follow requests, block cleanup, block visibility and moderator-only verification fields.


## Home feed and social networking (Milestone 5)

- `lib/features/feed/data`: feed queries, keyset cursors, post/media lifecycle, reactions, comments/replies, reposts and saved-post operations.
- `lib/features/feed/domain`: pure composer validation and Riverpod repository providers.
- `lib/features/feed/presentation`: responsive home feed, compose flow, post cards, comments sheet and saved-post list.
- `public.posts`, `post_media`, `post_reactions`, `post_comments` and `saved_posts` are protected by RLS. `feed_post_stats` is a security-invoker view for simple activity/recency ranking signals.
- `feed-media` is a private Storage bucket. Media object reads use the parent post's RLS visibility and are delivered to the app through short-lived signed URLs. Do not change this bucket to public: that would bypass private post visibility.
- Feed pagination uses `(created_at, id)` keyset cursors. The current “For you” score reorders loaded pages only; it is an initial ranking foundation, not a global recommendation engine.


## Stories (Milestone 6)

- `lib/features/stories/data`: story creation, private media upload/signing, tray and archive reads, view tracking, reactions, replies and deletion.
- `lib/features/stories/domain`: story input validation and Riverpod providers.
- `lib/features/stories/presentation`: Stories tray, creation form, full-screen photo/video viewer, viewer/reply lists and archive.
- `public.stories`, `story_media`, `story_views`, `story_reactions` and `story_replies` store story metadata and interactions.
- `private.can_view_story`, `private.can_interact_with_story` and `private.can_reply_to_story` centralize audience, profile privacy, block, restriction, expiry and reply-permission checks.
- `stories-media` is a private bucket. Storage object reads are authorized against the parent story; signed URLs for non-owners are limited to one hour and no later than `expires_at`.
- Expiration is evaluated by PostgreSQL at read time. It does not rely on a periodic worker or client clock. Expired stories remain accessible only to the author when archive was enabled at publication.


## Moments module (Milestone 7)

`lib/features/moments/` contains Moment rules, Supabase repository, providers and discovery/create/player UI. Moment media is private in the `moments-media` bucket. Public/follower audience, block relationships and moderation visibility are checked in Postgres RLS. Captions are parsed client-side for hashtag and username references; the database stores normalized associations.


## Groups and communities module (Milestone 9)

`lib/features/groups_communities/` contains the repository, Riverpod provider and responsive group/community screens. Group chats use dedicated group membership and message tables rather than overloading the one-to-one conversation schema. Communities use separate membership, channel, message, report and moderation-action tables. PostgreSQL RLS is the authority for membership and role permissions; private Realtime topics and private Storage buckets are scoped to active memberships. Owners are seeded with their initial membership and default community channels by database triggers.

## Media and file sharing (Milestone 10)

`lib/features/media/` centralizes attachment rules, image compression, standard/TUS uploads, private signed URLs, media gallery queries and local download management. Direct conversations, group chats and community channels reference media paths in the private `connectly-media` bucket. The `media_assets` table records owner, scope, file type, size and compression metadata; RLS and Storage policies enforce scope membership and uploader-folder ownership.


## Voice and video calling (Milestone 11)

`lib/features/calls/` provides peer-to-peer WebRTC calling, Supabase call/session/signaling persistence, foreground incoming-call alerts and call history. Direct calls are scoped to `conversation_members`; group calls are scoped to active `chat_group_members` and limited to four participants. SDP/ICE signals are addressed to a single participant and protected by RLS. Voice notes use the private media repository and the direct-message attachment lifecycle. The default ICE configuration uses STUN; a TURN relay must be configured separately for reliable connectivity across restrictive NATs.

## Music feature (Milestone 13)

`lib/features/music/` contains the offline library, Apple iTunes Search API adapter, audio-service/just_audio handler, playback UI, queue, playlists and device-local listening state. Local audio files are copied into app-private documents storage; online sources are accepted only as direct HTTPS audio streams the user is authorised to play. The Moments feature stores optional validated soundtrack reference metadata, not a copy of commercial audio. See `docs/music/MILESTONE_13_STATUS.md` for licensing boundaries and platform-specific limitations.


## Connectly Camera (Milestone 14)

`lib/features/camera/` contains the camera capture screen, camera media repository, capture editor and private local camera gallery. Android/iOS use the Flutter `camera` plugin; Windows uses `camera_windows`; macOS uses its AVFoundation-based `camera_macos` adapter. Captures are saved in app-private documents storage and shared through the platform share sheet. No camera media is uploaded to Supabase automatically. Platform controls are capability-probed; zoom, flash, autofocus/tap-focus and image streaming are attempted only through the active camera backend and unsupported operations degrade gracefully. Windows recording pause/resume uses segmented MP4 capture and local FFmpeg concatenation. The stock Windows camera plugin still lacks native flash/focus/orientation/frame-stream support, so those capabilities are not falsely emulated. Photo filters and editor overlays are rendered into exported PNG images. Video filter/effect overlays remain preview-only; video files are copied without a re-encoding pass. See `docs/camera/MILESTONE_14_STATUS.md`.


## Video Studio (Milestone 15)

`lib/features/video_studio/` contains a local-first, non-destructive editing project model, project/media repository, FFmpeg/FFprobe exporter and responsive editing workspace. Project edit decisions are persisted as JSON under app-private documents storage; imported source files, voice-over, overlays, subtitle files and exports remain inside the project directory. The FFmpeg filter graph performs trim, speed, crop, rotation, colour, transitions, PNG text/sticker/drawing overlays, SRT subtitle burn-in and clip/music/voice-over audio mixing. Exported MP4 files are copied into the existing private Connectly Camera collection and can be passed into the existing Moments composer. The selected `ffmpeg_kit_flutter_new_full` package is the LGPL Full variant, not the Full-GPL variant; release builds must retain required FFmpeg/third-party notices and comply with LGPL terms. Platform encoder availability remains device/OS-dependent and must be tested independently.
