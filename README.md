# Connectly

**One Platform. Endless Possibilities.**

Connectly is a Flutter application targeting Android, iOS, Windows and macOS. It is developed milestone by milestone. This repository contains the project foundation and the incremental implementations through Milestone 17. It is being developed milestone by milestone and is not yet the complete Connectly ecosystem.

## Milestone 3 authentication and onboarding

- Supabase Auth registration, sign-in, email verification callback/OTP, password recovery and password update.
- Session persistence uses the SDK default SharedPreferences-backed storage; it is not encrypted Keychain/Android Keystore storage. The secure-storage migration is documented for a later hardening pass after four-platform compatibility checks.
- Splash, welcome and onboarding flow; username creation and initial profile setup.
- Optional phone-change OTP flow (requires an SMS provider or Supabase test-number setup).
- Persistent Supabase sessions, current-device sign-out and sign-out-other-sessions.
- Profile table migration with username constraints, profile seed trigger and RLS policies.
- Auth callback scheme configured for Android, iOS and macOS; Windows protocol registration is documented.
- Supabase project `Connectly` is connected on the Free organization plan. Email SMTP, SMS delivery, Windows protocol registration and end-to-end verification still require setup.

Read `docs/authentication/MILESTONE_3_STATUS.md` and `docs/authentication/SECURITY_AND_CONFIGURATION.md` for implementation and limitations.


## Milestone 4 — user profiles and social identity

- Profile view/edit, usernames, biography, website and location.
- Avatar and cover image upload through the Supabase `profile-media` bucket.
- Public/private accounts, follower/following counts and lists, follow/unfollow and approval of private-account follow requests.
- People search, verification request submission and moderator-controlled verification badge state.
- Block/restrict management and database-enforced block relationship cleanup/visibility.

See `docs/profiles/MILESTONE_4_STATUS.md` for security boundaries, database changes and validation status.


## Milestone 5 — home feed and social networking

- Live Supabase-backed home feed with refresh, cursor pagination and responsive layouts.
- Text, photo, single-video and multiple-image posts with per-post public/followers audience controls.
- Six reactions, comments, replies, reposts/shares, post editing/deletion and saved posts.
- Private feed-media Storage bucket with owner-folder upload rules, post-visibility-aware reads and short-lived signed media URLs.
- Simple “For you” activity/recency ranking foundation plus chronological “Latest” mode.
- RLS policies enforce private-profile visibility, accepted-follower access, block visibility and restrict-based reaction/comment limits.

Feed videos now play inline with a cross-platform embedded player (Android, iOS, macOS and Windows), locally extracted poster thumbnails and duration/dimension metadata. An optional Cloudflare Stream adaptive HLS pipeline is deployed but intentionally remains disabled until its separately billed provider credentials are configured and approved; signed private MP4 playback remains the fallback. Post deletion queues source, poster and provider copies for cleanup, while account deletion includes owned Storage objects and configured provider assets. “For you” is a simple rule-based score over loaded pages, not machine learning. See `docs/feed/MILESTONE_5_STATUS.md` and `docs/feed/FEED_VIDEO_PIPELINE.md` for the pipeline, setup requirements and validation boundaries.


## Milestone 6 — Stories

- Stories tray grouped by author, with unseen-first ordering and a current-user add-story shortcut.
- Photo and video story creation with captions, public/followers audience selection and reply permissions.
- Full-screen story viewer with timed photo progression and embedded video playback on Android, iOS, macOS and Windows (Windows uses the OS Media Foundation codecs).
- Six story reactions, persisted text replies, author-only viewer and reply lists, story deletion and a private archive.
- PostgreSQL enforces the 24-hour expiry timestamp for active story queries and private Storage access. Private stories media is stored in the `stories-media` bucket; non-owner signed URLs never outlive the story expiry.
- Archive preference is captured when each story is published; expired stories remain visible only to their author when archived.

See `docs/stories/MILESTONE_6_STATUS.md` for data model, access-control design, expiration semantics, and outstanding platform validation.



## Milestone 7 — Moments

- Dedicated Moments discovery with For You, Following and Trending modes, vertical full-screen media viewing, creator profile navigation and pagination.
- Photo and video publishing, 2,200-character captions, extracted hashtags and linked @mentions.
- Likes, comments, bookmark saving, copy-share references and report workflow.
- Private `moments-media` bucket, signed media delivery, RLS audience rules and block protection.
- Rule-based trending signals and database-maintained like/comment counters.
- Reports are persisted for trusted moderation; no in-app moderator console or automated classifier is included yet. Playback uses native platform codecs without transcoding/adaptive streaming.

See `docs/moments/MILESTONE_7_STATUS.md` for the implementation map and remaining validation.

## Milestone 2 design system

- Centralized design tokens for colours, typography, spacing, radii, blur, opacity, motion and responsive breakpoints.
- Light and dark Material 3 themes with a theme extension and Riverpod theme-mode provider.
- Reusable glass surfaces with a solid fallback and configurable gradient backdrops.
- Reusable buttons, icon buttons, text fields, cards, avatars, badges, dialogs, tabs, navigation, progress, loading, empty/error states and other shared primitives.
- Responsive mobile bottom navigation and desktop navigation rail.
- Shared motion helpers with reduced-motion fallbacks.
- A design-system preview screen and component usage documentation.
- A temporary speech-bubble mark, explicitly **not** the approved Connectly logo.

Read `docs/design_system/BRAND_AND_DESIGN_SYSTEM.md` for the complete design specification and `docs/design_system/COMPONENT_USAGE.md` for examples. `docs/design_system/MILESTONE_2_STATUS.md` records delivery and validation status.

## Foundation contents

- Flutter/Dart application scaffold and feature-first source layout.
- Riverpod for state management and GoRouter for navigation.
- Environment loading with safe defaults.
- Centralized error reporting and structured logging.
- Unit/widget tests and static analysis configuration.
- Native project scaffolding for Android, iOS, Windows and macOS.
- GitHub Actions CI for formatting, analysis, tests and platform builds.

## Requirements and commands

Flutter stable (Dart 3.10 or newer), Git, and platform toolchains for native builds. Android builds need Android SDK/JDK. iOS and macOS builds require macOS with Xcode. Windows desktop builds require Windows with Visual Studio C++ build tools.

```bash
flutter pub get
dart format lib test
flutter analyze
flutter test
```

The checked-in `.env.example` is a reference only; `.env` is deliberately not bundled as a Flutter asset. The app uses safe public Supabase defaults and accepts build-time overrides through `--dart-define` (shown below). Never commit private credentials.

## Architecture

`lib/app` contains app composition and routing. `lib/core` contains cross-cutting configuration, error and logging services. `lib/design_system` contains tokens, themes, shared components and responsive layout primitives. `lib/features` contains product feature modules, including `lib/features/feed`, `lib/features/stories`, `lib/features/moments` and `lib/features/discovery` for their respective social content, media lifecycle, search, discovery, privacy and presentation. Feature modules depend inward on core/shared abstractions. Cross-feature UI integration uses explicit public widgets/providers rather than reaching into another feature’s private data implementation.

## Zero-budget policy

The connected Supabase organization is currently on its Free plan. No paid SMTP, SMS or media-streaming provider has been configured. The optional Cloudflare Stream integration is present but disabled until its pricing is reviewed and explicit approval is given. Free-plan quotas, inactivity policies and limits apply; do not upgrade or enable paid services without explicit approval. Supabase Flutter and Shared Preferences are open-source client dependencies. Production usage must continue to respect Connectly's zero-budget requirement. Never put private keys or service-role credentials in a Flutter app. Free CI allowances and third-party free tiers are quota-limited and not guaranteed unlimited.

## Validation honesty

The source package has been inspected and modified. Supabase database migrations and advisor checks were executed successfully, but Flutter/Dart SDK commands and native platform builds were not executed in this environment. Use GitHub Actions to run formatting, analysis, tests and platform builds. A source package or successful ZIP integrity check is not evidence that all platform builds pass.

## Authentication and Supabase

Connectly uses Supabase Auth as its only account identity provider. The app initializes the Connectly Supabase project using its public project URL and publishable key. The publishable key is safe for client distribution; database access is protected by Row Level Security. Never add a Supabase secret/service-role key to Flutter, `.env`, GitHub source, or build artifacts.

The auth feature lives in `lib/features/auth/` and includes registration, email/password sign-in, email confirmation link/OTP handling, password recovery, username creation, profile setup, optional phone verification, local sign-out, sign-out-other-sessions, and auth callback routing.

The database migration is in `supabase/migrations/`. It creates `public.profiles`, its username constraints and indexes, RLS policies, an updated-at trigger, and an `auth.users` trigger that creates a profile row for each new account.

### Required Supabase Dashboard settings

1. Ensure Integrations → Data API exposes the `public` schema. In Authentication → URL Configuration, add `connectly://auth-callback` to Additional Redirect URLs. Set a valid HTTPS Site URL for the project (the callback scheme is an additional redirect, not a website URL).
2. Keep email confirmation enabled. The hosted default email sender currently sends only to organization team addresses and is limited to 2 emails per hour; for arbitrary public addresses, configure custom SMTP or an approved email hook. Do not assume custom SMTP is free—check its current terms and quotas before enabling it.
3. Phone verification is optional. Configure a supported SMS provider or a temporary Supabase test number before expecting SMS delivery. SMS is not assumed free and Connectly does not enable a paid provider.
4. Configure the confirmation and recovery email templates to use the project redirect URL. The app handles Supabase Flutter deep links through `connectly://auth-callback`.
5. For Windows desktop protocol callbacks, register the `connectly` URI scheme on the target Windows machine. See `docs/authentication/PLATFORM_CALLBACKS.md`.

### Build-time configuration

The current Connectly project URL and publishable key are defaults in `lib/core/config/app_environment.dart`. Override them in CI/builds with:

```bash
flutter build apk --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
```

Only use the publishable/legacy anon key in the client. Never use a secret/service-role key.


## Milestone 8 — Private Messaging
Direct conversations, live message subscriptions, typing broadcasts, reactions, replies, forwarding support, editing/deletion, receipts, search, archive/pin settings, offline text queue and emoji stickers are implemented. See `docs/messaging/MILESTONE_8_STATUS.md` for acceptance gaps and setup notes.


## Milestone 8 — Private Messaging

- One-to-one conversation list and chat, real-time delivery, replies, reactions, forwarding, editing/deletion, typing indicators, active-chat presence, delivery/read receipts, search, archive/pin settings, a local pending text queue and built-in emoji stickers.
- See `docs/messaging/MILESTONE_8_STATUS.md` for security boundaries and remaining validation.

## Milestone 9 — Group Messaging and Communities

- Private group creation and conversations with owner/admin controls, invitations, membership management, configurable posting/invite/media permissions, reactions and private image/video/PDF attachments.
- Public/private community creation, discovery, join approval, invitation-only private communities, channels, announcement channels and moderator tools for member actions, message reports and content removal.
- Group and community tables use RLS; realtime topics are private and membership-authorized. Private Storage buckets enforce member reads and uploader-folder writes.
- See `docs/groups_communities/MILESTONE_9_STATUS.md` for the phase map, migration names and acceptance gaps.


## Milestone 10 — Media and File Sharing

- Unified private media sharing in direct messages, group chats and community channels for images, videos, audio and common documents.
- Inline image previews, video/audio playback controls, external document preview, attachment metadata and one-hour signed URLs.
- Image compression, upload progress, Supabase TUS resumable uploads for files larger than 6 MB, and a shared media gallery.
- Download manager with local progress/history, storage usage summary and ownership-aware deletion.
- Private `connectly-media` bucket (50 MB per file), membership-scoped Storage RLS and authenticated-only media metadata.
- See `docs/media/MILESTONE_10_STATUS.md` for all phase mappings, migration details, security boundaries and remaining validation.


## Voice and video calls

Milestone 11 adds WebRTC one-to-one and small-group calling, incoming foreground call alerts, call history, call controls and voice notes. See `docs/calls/MILESTONE_11_STATUS.md` for setup requirements, TURN configuration and remaining acceptance tests. Background push notifications are not configured.


## Connectly Music (Milestone 13)

A dedicated offline-first local music library, licensed HTTPS stream support, Apple iTunes catalogue discovery and store links, playlists, favourites, recent history, queue controls, Windows System Media Transport Controls, Android/iOS/macOS background media sessions, ID3/FLAC metadata and embedded artwork extraction, Connectly chat sharing, and Moment soundtrack references. See `docs/music/MILESTONE_13_STATUS.md` for platform limitations and acceptance requirements.


## Aircob AI integration
The app includes the Aircob AI Companion screen at `/aircob` and an explicit-consent entry point inside one-to-one chats. Configure `AIRCOB_API_URL` with the separately deployed Connectly AI Core Worker URL. The app does not contain provider API keys. See the separate Connectly AI Core backend package for deployment and Supabase migration instructions.

## Aircob AI Companion integration

The Aircob AI screen is available at `/aircob` and from the Messages area. It supports text conversations, progressive long-response presentation, image understanding, PDF/DOCX/TXT/Markdown/CSV/JSON assistance, voice recording and transcription, and speech playback with seek and speed controls. Conversation history can be opened, renamed and deleted. Provider/model details and fallback routing are surfaced in the conversation.

The private-chat toolbar requests consent, then Aircob shows the exact selected excerpt for a second, one-time confirmation before creating a short-lived context grant. Image, document and audio uploads each require their own confirmation. The app clears visible conversation state when the signed-in account changes. The backend uses Supabase RLS plus a composite conversation-owner foreign key, and text retries carry idempotency IDs to avoid duplicate turns.

Configure `AIRCOB_API_URL` at build time to the separately deployed Connectly AI Core Worker. Provider keys must never be placed in this Flutter project. Chat uses SSE token streaming for Groq, Gemini and OpenRouter; Cloudflare Workers AI fallback/lightweight responses are chunked after buffered inference. If the old Worker is still deployed, the app falls back to the JSON chat endpoint. Flutter SDK tooling was unavailable in the authoring environment, so run the repository GitHub Actions workflow and platform builds before accepting the app update.

## Connectly Camera

Milestone 14 adds a dedicated cross-platform camera capture experience with photo/video capture, platform-aware controls, creative photo editing, stickers, text, drawing, local capture storage and sharing. See `docs/camera/MILESTONE_14_STATUS.md` for platform support and current limitations.


## Connectly Video Studio (Milestone 15)

A non-destructive multi-clip video editor with local media import, Connectly Camera import, trim/split/reorder/merge-on-export, crop/rotation/speed, transitions, text and emoji overlays, colour filters, music, audio extraction, voice-over recording, volume mixing, timed subtitles, configurable MP4 export and progress/cancellation. Finished videos are saved in the private Connectly Camera collection and can be handed directly to the existing Moments composer. FFmpeg/FFprobe uses the LGPL Full package variant; platform codec and encoder verification remains an explicit release gate. See `docs/video_studio/MILESTONE_15_STATUS.md` for the phase map, platform requirements, licensing notes and limitations.

## Connectly Journal & Documents (Milestone 16)

An offline-first personal document workspace with account-isolated SQLCipher storage, a rich-text Quill editor, autosave, folders, local search, version snapshots, rich PDF export (formatting, images and tables), editable table blocks, text-first DOCX import/export, TXT support, image/file attachments and OS sharing. Journal attachments use chunked AES-GCM at rest and streamed downloads and resumable TUS uploads up to the configured 45 MiB bucket limit. Documents, folders, versions and attachments synchronize when the app is active or resumes; conflict copies remain separately preserved and link back to the original. Account deletion also purges the account's local Journal database, encrypted/decrypted attachment files, resumable-upload state, exports and device-held keys after server confirmation. See `docs/journal/MILESTONE_16_STATUS.md` for the phase map, sync/security design and format-fidelity limitations.

## Milestone 17 — Search, discovery and recommendations

- One global search experience with People, Posts, Moments, Hashtags and public Communities categories.
- PostgreSQL full-text search plus `pg_trgm` typo-tolerant matching, ranked results, indexed search vectors and paginated category results.
- Post hashtags are extracted and normalized automatically when posts are created or edited; Moments use their existing normalized hashtag records.
- Trending topics use a rolling seven-day window and minimum activity thresholds (at least three content items from at least two creators); no artificial trending labels are seeded.
- Recommended public creators are ranked using mutual follows and follower counts, with per-user hide feedback and account-level recommendation controls.
- Per-account search history is capped at 30 entries, deduplicated for repeated searches within five minutes, and can be disabled or cleared.
- Search privacy settings let each account hide its profile from people search, opt out of creator recommendations and disable search history.
- Search results remain subject to existing profile, block, post, Moment and community RLS policies. Private/invite-only communities and banned-member community results are excluded.
- Recent result caching is account-keyed and expires after 12 hours. Only globally public post/Moment results and public trend aggregates are stored in the local cache; people results and creator profile suggestions are not cached, and follower-only or private-profile content is never cached offline.
- Private messages, group/channel conversations, Journal documents, document attachments and Stories are deliberately excluded from global search.

Search uses the connected Supabase PostgreSQL database and does not add a paid search provider. The first release is keyword-based: it does not perform video/audio transcription, image OCR, semantic search or machine-learning recommendations. See `docs/discovery/MILESTONE_17_STATUS.txt` for the full phase map, privacy model, database migrations and validation status.

## Milestone 19 — Privacy, Security & Moderation

M19 provides conventional secure messaging (no Signal Protocol or E2EE), HTTPS/WSS transport enforcement, platform-secure Auth session storage, TOTP MFA flows, device-session inventory, user/content reporting, platform moderation, database-enforced write limits, account data export, MFA-protected account deletion, private Storage buckets with membership/ownership RLS, and locally encrypted Journal storage (SQLCipher database plus AES-256-GCM attachments on Android/iOS/macOS). Leaked-password screening remains disabled to keep the Supabase organisation on the Free plan. See `docs/security/CONNECTLY_SECURITY_BASELINE.md` for platform boundaries and release validation requirements.

### Privacy, moderation and abuse operations update

Automated 24-hour Story/media retention, orphaned Storage cleanup, shared-group block filtering, full account restrictions with Supabase Auth bans, moderator MFA/role provisioning, independent appeals, audit retention, operational review timelines and Turnstile signup integration are documented in [`docs/PRIVACY_MODERATION_OPERATIONS.md`](docs/PRIVACY_MODERATION_OPERATIONS.md). Production CAPTCHA activation still requires a real Cloudflare Turnstile widget/site key and matching Supabase Auth secret; do not commit the secret.

Implementation notes and live-project validation: [`PRIVACY_MODERATION_IMPLEMENTATION_REPORT.md`](PRIVACY_MODERATION_IMPLEMENTATION_REPORT.md).


## Messaging & communities update

See [MESSAGING_COMMUNITIES_IMPLEMENTATION_REPORT.md](MESSAGING_COMMUNITIES_IMPLEMENTATION_REPORT.md) for pagination, attachments, block semantics, push notifications, deployment status, Firebase setup, and the Signal Protocol release gate.
