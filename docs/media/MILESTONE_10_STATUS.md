# Milestone 10 — Media and File Sharing

## Implemented

- A shared media service now supports direct conversations, group conversations and community channels using one private `connectly-media` bucket.
- Image, video, audio and common document formats are supported (JPEG, PNG, WebP, GIF, MP4, MOV, WebM, MP3, M4A, AAC, WAV, OGG/Opus, FLAC, PDF, TXT, DOC/DOCX, XLS/XLSX, PPT/PPTX and CSV).
- Attachments can be sent from direct chats, group chats and community channels. Message records retain the private storage path, display name, MIME type and byte size.
- JPEG photos are optionally resized to a 2048-pixel maximum edge and re-encoded at quality 82 using the pure-Dart `image` package. PNG, WebP and GIF are left untouched to preserve transparency/format fidelity. If decoding/compression fails or the compressed JPEG is larger, the original is uploaded.
- The composer displays upload progress. Small files use the Storage standard upload endpoint; files larger than 6 MB use Supabase Storage's TUS resumable endpoint with 6 MB chunks.
- TUS upload URLs and pending object paths are stored locally. Selecting the same file again (same scope, name and content) resumes from the server-reported offset after an interruption. TUS upload URLs expire after Supabase's documented validity window (up to 24 hours).
- The Media & Files gallery lists accessible shared assets, filters by media type, shows visible storage usage, and supports deletion of owned assets.
- Video and audio attachments have in-app playback controls. Images are previewed inline. Documents open through the platform's external handler.
- Downloads are saved in the app-private `Connectly Downloads` directory with progress feedback and a local download-history list. Users can remove local downloads from the history. Deleting an owned shared asset also detaches its message references and replaces the attachment with a removal notice.
- Media metadata is scoped to the conversation/group/community. Signed URLs are short-lived (one hour).

## Security and storage

- `connectly-media` is private, limited to 50 MB per object, and restricts allowed MIME types.
- RLS is enabled on `public.media_assets`; anonymous access is revoked. Metadata visibility is limited to members of the referenced conversation, group or community. Only the uploader can delete the asset metadata.
- Storage reads require current conversation/group/community membership. Upload paths must include the authenticated user's UUID as the uploader folder. Storage writes are not public and upsert is disabled.
- Client-side extension/MIME validation improves UX but is not a malware scanner or a cryptographic content inspection system. No antivirus/content moderation service is included.
- The new media bucket is independent from legacy feed, story, moment, profile and earlier group media buckets; existing assets are not automatically migrated.

## Phase map

- 10.1 Image sharing — implemented in direct chats, groups and community channels.
- 10.2 Video sharing — implemented with inline playback controls.
- 10.3 Audio sharing — implemented with playback controls.
- 10.4 Document sharing — implemented for common office and PDF formats.
- 10.5 File previews — inline images/video/audio; external document preview via OS/browser handler.
- 10.6 Upload progress — implemented for TUS chunk uploads; standard small uploads report start/completion rather than byte-level progress because the Dart Storage SDK call does not expose a byte stream callback.
- 10.7 Download management — local downloads, progress, history and deletion.
- 10.8 Media compression — JPEG image resizing/re-encoding; PNG/WebP/GIF and video/audio are not transcoded.
- 10.9 Media galleries — shared media gallery with image/video/audio/document filters.
- 10.10 Storage management — visible asset usage, ownership-aware asset deletion and local download cleanup. This is a client-visible usage summary, not a full project quota meter.
- 10.11 Resumable uploads — Supabase TUS uploads for files over 6 MB, local URL/path persistence and offset recovery.
- 10.12 Media security — private bucket, RLS, scoped signed URLs, MIME allowlist and size cap.

## Remaining acceptance work / limitations

- Flutter SDK is unavailable in the authoring environment. `flutter pub get`, `dart format`, `flutter analyze`, `flutter test` and Android/iOS/Windows/macOS builds were not run. Use the included GitHub Actions workflows.
- No authenticated two-account upload/download acceptance test was run. Verify direct-chat, group and community attachment access using separate member and non-member accounts.
- TUS uses `dart:io` and is intended for the project's Android, iOS, Windows and macOS targets; Flutter Web is not a target and is not supported by this implementation.
- Resumability is available when the user reselects the same file with the same name/content and same destination before the TUS URL expires. It is not a background OS upload task and does not continue while the app is terminated.
- Video/audio preview depends on platform codecs and the existing `video_player` platform implementations. Windows playback depends on supported Media Foundation codecs.
- Chat-attachment video/audio transcoding and poster generation remain outside the chat-media pipeline; feed videos have a separate embedded player, local poster extraction and optional Cloudflare Stream adaptive pipeline. Malware scanning, end-to-end encryption, cloud download-to-device background tasks and server-side quota accounting are not included.
- Existing legacy bucket attachments remain readable through their existing feature-specific code; the new unified gallery only indexes assets uploaded after this migration.
- The Supabase Free plan has storage/bandwidth quotas. The 50 MB per-object cap is a product setting, not an increase to the plan's included storage quota. Feed post deletion now uses a durable media deletion queue; account deletion includes nested Storage object paths and configured Cloudflare Stream copies.

## Supabase migration

- `20261130190516_create_connectly_media_sharing`
- `20261130191101_harden_connectly_media_asset_scope`
- `20261130191125_enforce_media_upload_permissions_by_scope`
- `20261130191258_detach_deleted_media_assets_from_messages`

The migration adds attachment metadata columns to direct, group and community messages; creates `public.media_assets`; enables RLS and authenticated-only grants; provisions the private `connectly-media` bucket; and adds scope-aware Storage policies.
