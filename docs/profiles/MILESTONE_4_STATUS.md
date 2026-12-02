# Connectly — Milestone 4: User profiles and social identity

## Included implementation

- Extended `public.profiles` with cover image path, private-account setting, verification badge state, website and location.
- Profile display, username, biography, avatar and cover image upload, editing and public/private account setting.
- Username normalization and database-enforced uniqueness are retained from Milestone 3.
- People search by username/display name.
- Follower/following counts and lists, follow/unfollow, pending follow requests for private accounts, and request approval.
- Verification request submission and a moderator-controlled verification badge framework. A user cannot set their own verified status from the client.
- Block and restrict records, management lists, unblock/unrestrict actions, relationship cleanup on block, and profile/follow visibility enforcement for blocks.
- Supabase Storage `profile-media` bucket: public delivery for profile image URLs, authenticated owner-folder writes/deletes, JPG/PNG/WebP, 10 MB maximum. Object listing is not exposed.
- RLS policies for every new public table; foreign keys cascade on account deletion.

## Database changes

- `20261130151452_create_connectly_social_identity`
- `20261130151515_harden_profile_visibility_and_media_reads`
- `20261130151644_move_block_policy_helper_to_private_schema`
- `20261130152235_enforce_private_connection_visibility`

These migrations were applied to the connected Supabase project `Connectly` (`bgribwhwsdpidawbevcg`, `eu-west-1`). The final recorded versions are `20261130151452`, `20261130151515` and `20261130151644` (moves the block-policy helper into a non-exposed `private` schema) and `20261130152235` (limits third-party visibility of private-account follow relationships).

## Security and behavior boundaries

- Profile photos and covers are intentionally public identity assets. A public bucket means anyone with an object's URL can download it; do not upload private documents or sensitive images here.
- Uploads are constrained to `<authenticated-user-uuid>/...`; users cannot overwrite another user's folder.
- A private account's follow action creates a pending request; only the recipient can accept it. Third parties cannot enumerate accepted follow relationships involving a private account. Unfollowing or removing a follower deletes the relationship row.
- Blocking removes follow relationships in both directions and prevents new follow rows. Blocked profiles are hidden from authenticated profile queries.
- Restriction is stored and manageable as a moderation relationship. Milestone 5 now prevents restricted accounts from adding reactions or comments to the restricting author’s posts. Messaging-specific effects remain dependent on the future messaging milestone.
- Verification requests are user-submittable, but approval/rejection and badge assignment require trusted moderator/database administration. No moderator console or automatic verification is included.
- Private-account post/story visibility will be enforced by the future feed/story tables and their own RLS policies. Milestone 4 does not invent those not-yet-existing content tables.
- No service-role key is included in the app.

## Acceptance and validation status

Source implementation and database migrations are included. The migrations were applied successfully. Supabase confirmed all five public tables have RLS enabled, the `profile-media` public bucket exists, and the security/performance/health checks returned no security warnings after the helper was moved out of the exposed schema. The info-level advisor still labels several relationship indexes unused because the new tables currently contain zero rows; those indexes are retained for their expected lookup and cascade paths. Full Flutter formatter/analyzer/widget-test execution and Android/iOS/Windows/macOS builds have not been run in this authoring environment because Flutter/Dart SDKs are not installed here. GitHub Actions is the intended SDK validation path. Real image uploads, two-account follow/block scenarios, moderator review, and multi-platform UI QA remain acceptance tests to run after CI and test-account setup.

**Status: implementation delivered; end-to-end and platform acceptance validation pending.**

## Phase acceptance map

| Phase | Delivery status |
|---|---|
| 4.1 User profiles | Profile display and database-backed public identity fields included |
| 4.2 Profile pictures | Avatar upload and public URL rendering included |
| 4.3 Profile cover images | Cover upload and rendering included |
| 4.4 Biography | Editable, database length-constrained bio included |
| 4.5 Usernames | Edit/search, normalized format and unique database index retained |
| 4.6 Followers | Accepted follower counts and lists included |
| 4.7 Following | Following counts and lists included |
| 4.8 Follow requests | Private-account pending requests and recipient approval included |
| 4.9 Verification framework | Request workflow and moderator-controlled badge fields included; human review operations are manual |
| 4.10 Profile editing | Display name, username, bio, website, location and privacy setting included |
| 4.11 Profile privacy | Private-account flag and pending-follow gate included; content RLS follows with future content milestones |
| 4.12 Block and restrict | Block cleanup/visibility enforcement and restrict management included; content interaction effects depend on future feed/messaging tables |
