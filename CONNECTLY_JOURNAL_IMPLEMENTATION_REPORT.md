# Connectly Journal & Documents — Implementation Report

## Delivery status

The Journal document improvements have been implemented in the cumulative Connectly project source. The Supabase schema/bucket migration was applied to the connected project and verified. Source-level checks and archive integrity checks were completed.

**Important validation boundary:** this authoring environment does not contain the Flutter or Dart SDK. `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, and native platform builds were not run. The changes must still pass those checks and device acceptance before release.

## What changed

### 1. Rich PDF export

`lib/features/journal/data/journal_export_service.dart`

- Exports the original Quill Delta rather than flattening the document to plain text.
- Preserves bold, italic, underline, strike-through, numeric and named font sizes, text colour, highlight/background colour, headings, alignment, lists, indentation and blockquotes.
- Handles blank paragraphs and page breaks through `MultiPage`, with document title and page numbering.
- Renders custom Journal table blocks as bordered PDF tables with a styled first/header row.
- Resolves local image embeds after the repository has materialized their encrypted attachments.
- Corrects EXIF orientation, downsizes images to a 1,800 × 2,200 px ceiling and recompresses photographs while preserving transparency for artwork. Image decoding/compression runs in an isolate.
- Unsupported/corrupt images and image sources larger than 20 MiB are represented by an explicit placeholder instead of silently disappearing.

### 2. Editable Journal tables

New file: `lib/features/journal/presentation/journal_table_embed.dart`

- Replaced the old pipe-separated helper with a custom Quill block embed.
- The table is stored as a versioned JSON payload inside the Quill Delta, so it persists through local saves, cloud sync, conflict copies and document versions.
- Added a cell editor with add/remove row and add/remove column actions, editable cells, a first-row header convention and a rendered table preview.
- The PDF exporter and `JournalDocument.plainText` understand the same table payload.

This is a document table, not a spreadsheet: formulas, merged cells and calculation features are not included.

### 3. Background/reconnect synchronization

New file: `lib/features/journal/data/journal_sync_coordinator.dart`

- Starts at application startup and coordinates sync outside the Journal screen.
- Triggers on sign-in/token refresh, app pause/inactive and app resume, plus a two-minute foreground retry timer.
- Added a static per-account sync lock so the coordinator and feature screens cannot run overlapping sync passes for the same account.
- Repeated sync requests during an active pass request a follow-up pass rather than being silently lost.
- Existing full pagination/reconciliation of documents, folders, versions and attachments is retained for long-offline recovery; pending local edits are checked against cloud revisions before upload.

**Platform limitation:** Flutter timers and lifecycle callbacks cannot guarantee execution while the OS suspends/terminates the app or after a force-quit. This delivers app-wide reconnect/background-resume synchronization, not a guaranteed OS-scheduled job while the process is dead. A platform WorkManager/BGTaskScheduler integration remains a separate native acceptance task.

### 4. Extended-offline conflict handling

- Conflict copies now persist `conflict_of_id` so the source/original document can be opened directly.
- The editor shows a clear conflict banner.
- Added a conflict review sheet with previews of both versions and explicit actions to keep both, open the device version, or use the cloud version for the original.
- Replacing the original with the cloud version first creates a version-history snapshot of the device copy; the conflict copy is retained.
- Attachment cleanup is deferred until remote document and attachment reconciliation has completed. This prevents a cloud conflict copy from losing image references when the original document is deleted.

### 5. Large attachment synchronization

`lib/features/journal/data/journal_crypto.dart`

- Introduced `C4JE2`, a chunked AES-256-GCM attachment format.
- New attachments are encrypted/decrypted in 1 MiB authenticated chunks, with account ID, attachment ID and chunk index included in each chunk's authenticated data.
- Existing `C4JE1` encrypted files remain readable. Legacy plaintext attachment migration writes the new chunked format.
- Temporary plaintext staging is stored under the account-specific decrypted-cache directory and cleared on app startup/account deletion.

`lib/features/journal/data/journal_resumable_upload_service.dart`

- Added Supabase TUS resumable uploads in 6 MiB chunks.
- The TUS upload URL and last server-acknowledged offset are stored in the SQLCipher attachment row.
- On retry/restart the client HEAD-checks the server offset, reconciles uncertain PATCH responses, and resumes from the server's actual position.
- Expired sessions are recreated. Completed object existence is checked so an upload that finished just before process interruption is not needlessly repeated.
- Access tokens are refreshed when expired; uploads use the authenticated user's token and public/publishable API key, never a service-role key.

`lib/features/journal/data/journal_repository.dart`

- Downloads use Supabase's byte stream and write to a temporary file instead of downloading the whole object into a `Uint8List`.
- SHA-256 verification is streamed from disk before encrypting the downloaded attachment locally.
- Upload plaintext is decrypted to a temporary file and sent through TUS; no whole-file byte buffer is used.
- New attachment size is capped at 45 MiB. Oversized legacy files remain local-only and are explicitly reported in sync status.

### 6. Safe local cleanup after account deletion

`lib/features/security/data/privacy_security_repository.dart`

- Local Journal cleanup runs only after the server's account-deletion endpoint confirms success.
- It closes and removes that account's SQLCipher database, WAL/SHM/journal and migration backups, encrypted attachment directory, decrypted staging/cache, secure-storage database/attachment keys, and account-scoped PDF/DOCX/TXT exports.
- The client then signs out even if local cleanup reports an error.
- User-picked originals outside Connectly's app-owned directories are deliberately not deleted.

The existing account-deletion Edge Function also removes the account's owned Storage objects before deleting the Auth user.

## Supabase change applied

Migration applied and present in the remote migration history:

`20261202065713_connectly_journal_large_attachments_and_conflicts`

It:
- Adds `public.journal_documents.conflict_of_id uuid`.
- Sets the `journal_attachments.size_bytes` check to 0–47,185,920 bytes (45 MiB).
- Sets the private `connectly-documents` bucket's `file_size_limit` to 47,185,920 bytes and keeps `public = false`.

Post-migration verification confirmed:
- `journal_documents.conflict_of_id` exists as `uuid`.
- `connectly-documents.file_size_limit = 47185920`.
- `connectly-documents.public = false`.
- The migration appears in the remote migration history.

The remote bucket limit is intentionally below Supabase Free's 50 MB global upload ceiling. A higher per-file limit requires checking/changing the project's global Storage plan limit first.

## Tests and validation

Completed:
- Parsed `pubspec.yaml` successfully.
- Checked structural delimiter balance in modified Dart files.
- Reviewed Flutter Quill custom-embed API compatibility and Supabase TUS/storage API contracts against package documentation.
- Verified the remote migration history, `conflict_of_id` column and private bucket limit.
- Re-ran Supabase security and performance advisors. Existing project-wide warnings remain, including older exposed SECURITY DEFINER RPCs, disabled leaked-password protection, unused indexes and duplicate indexes on `messages`; these are not introduced by the Journal migration.
- Added model tests for conflict-source serialization and structured-table plain-text extraction.

Not run because the Flutter/Dart SDK is unavailable in this environment:
- `flutter pub get`
- `dart format`
- `flutter analyze`
- `flutter test`
- Android/iOS/macOS builds
- SQLCipher migration and `C4JE1`/`C4JE2` round-trip tests on real devices
- PDF print/share acceptance with real documents, images and large tables
- TUS upload interruption/restart/24-hour-expiry acceptance against the live Storage endpoint
- Multi-device offline conflict acceptance and account-deletion filesystem acceptance

## Files added/updated

- `lib/features/journal/data/journal_export_service.dart`
- `lib/features/journal/data/journal_crypto.dart`
- `lib/features/journal/data/journal_database.dart`
- `lib/features/journal/data/journal_repository.dart`
- `lib/features/journal/data/journal_resumable_upload_service.dart` (new)
- `lib/features/journal/data/journal_sync_coordinator.dart` (new)
- `lib/features/journal/domain/journal_models.dart`
- `lib/features/journal/presentation/journal_pages.dart`
- `lib/features/journal/presentation/journal_table_embed.dart` (new)
- `lib/features/security/data/privacy_security_repository.dart`
- `lib/main.dart`
- `test/journal/journal_models_test.dart`
- `supabase/migrations/20261202065713_connectly_journal_large_attachments_and_conflicts.sql`
- `docs/journal/MILESTONE_16_STATUS.md`
- `docs/journal/LOCAL_ENCRYPTION.md`
- `README.md`

## Release acceptance note

The remote schema/bucket change is deployed, but the source package is not yet a release-certified build. The remaining acceptance gate is to run the Flutter/Dart toolchain and verify real-device PDF output, SQLCipher migration, TUS interruption/resume, extended-offline conflicts, and account deletion on the supported Android/iOS/macOS targets.
