# Milestone 9 — Group Messaging and Communities

## Implemented in source
- Group creation with owner membership seeded by a database trigger, description, configurable member posting/invites/media permissions.
- Private group conversations with real-time message updates, member roster, owner/admin roles, invitations and invitation acceptance, leave/remove flows, message reactions, soft deletion and private group media uploads.
- Group media upload supports images, MP4/MOV video and PDF attachments up to the configured 50 MB Storage limit.
- Community creation with unique discoverable slug, public/private visibility, discovery toggle, join approval and membership settings.
- Community owner membership and default `#general` and `#announcements` channels are seeded transactionally by a database trigger.
- Community discovery and My Communities views, public join/request flow, private invitation-only access with explicit invitation acceptance, channel creation and chat/announcement channel types.
- Community moderation tools for role assignment, approving pending join requests, banning/unbanning members, message reports, report resolution and message removal with an audit-action record.
- Realtime private channel subscriptions for group and community message/membership changes.
- Private Storage buckets for group and community media with member-scoped reads and uploader-folder writes.
- Database RLS and server-side permission checks for membership, group roles, community roles, channel posting, private community visibility, and moderation actions.
- Routes and navigation integration for group chats, communities, community channels and moderation.

## Supabase migrations applied
- `20261130184138_create_groups_and_communities`
- `20261130184531_harden_group_community_permissions_and_realtime`
- `20261130184825_reduce_policy_overlap_and_support_private_community_invites`
- `20261130185217_guard_channel_reaction_identity_and_complete_realtime_publication`
- `20261130185408_limit_pending_member_roster_visibility`
- `20261130185449_revoke_anon_group_community_table_access`

## Important acceptance gaps
- Flutter/Dart SDK is not available in the authoring environment; `flutter pub get`, formatting, static analysis, unit/widget tests and Android/iOS/Windows/macOS builds have not been run. Run the repository GitHub Actions workflows to compile and test.
- No authenticated two-account end-to-end test has been run. Group invitations, role boundaries, private community joins, realtime updates, media signed URLs and moderation workflows need live-account acceptance tests.
- Group and community media is private and signed URLs are short-lived, but video playback is delegated to the platform/open-file handler rather than an in-app transcoded streaming pipeline.
- Community media storage is provisioned for future community attachments; the current channel composer sends text and announcements. Group chat supports image/video/PDF uploads.
- Private communities are invitation-only in this milestone. Public communities can be discoverable and optionally require moderator approval.
- Group/community realtime uses Supabase Realtime and depends on project-level Realtime availability and quotas. Push notifications are not included.
- Group and community timelines currently load the latest 80 and 100 messages respectively; older-history pagination is not yet implemented.
- Community channel media upload is not wired into the composer; the private community-media bucket and policies are provisioned, while group chats support uploads.
- Group and community messaging is server-mediated and protected by HTTPS/WSS transport, authenticated access, membership checks, and RLS. It is not end-to-end encrypted; the server can process message content.
- The Supabase Free plan has service quotas and is not a production availability guarantee.

## Phase mapping
- 9.1 Group creation — implemented.
- 9.2 Group conversations — implemented.
- 9.3 Group administration — implemented.
- 9.4 Member management — implemented.
- 9.5 Group permissions — implemented.
- 9.6 Group media — implemented.
- 9.7 Community creation — implemented.
- 9.8 Community discovery — implemented.
- 9.9 Channels — implemented.
- 9.10 Announcements — implemented.
- 9.11 Community moderation — implemented.
- 9.12 Community privacy — implemented.
