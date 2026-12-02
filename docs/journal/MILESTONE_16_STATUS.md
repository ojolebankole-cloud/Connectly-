# Milestone 16 — Connectly Journal & Documents

Status: source implementation delivered; Flutter/native acceptance remains pending.

## Architecture

- Offline-first, account-isolated SQLCipher databases in the platform application-support directory. Per-account database keys are stored in platform secure storage. A cached last-authenticated account identity lets the Journal route open offline after a cold start; explicit sign-out clears that offline identity and decrypted attachment cache.
- Local document edits commit before any network operation. A pending sync queue tracks documents, folders and attachment operations.
- Supabase sync uses the signed-in user's JWT. No service-role key is embedded in the application.
- Cloud tables: `journal_folders`, `journal_documents`, `journal_document_versions`, `journal_attachments`.
- Private Storage bucket: `connectly-documents`, 45 MiB per object, owner-prefixed object paths. The limit is below Supabase Free's 50 MB global ceiling; larger project plans can raise it after checking the global Storage limit.
- RLS limits all cloud rows to their owner. Composite foreign keys enforce same-owner folder nesting and document-folder assignment. Local database files are separated by authenticated account and encrypted with SQLCipher.
- Sync pulls remote documents, folders, versions and attachment streams. Local edits are pushed after reconnection. If the cloud copy changed since the local base revision, the cloud version is preserved as a conflict copy before the local edit is uploaded, and the conflict copy retains the original document ID for navigation.

## Phase delivery

| Phase | Delivered capability |
|---|---|
| 16.1 | Journal home with responsive document grid, sync status and storage usage |
| 16.2 | Create and edit journal entries |
| 16.3 | Flutter Quill rich-text editor |
| 16.4 | Bold, italic, underline, strike, font, colour, alignment, lists, quote, code and links |
| 16.5 | Paragraphs and heading levels |
| 16.6 | Native editable table blocks with a cell editor, row/column add/remove, and portable Quill Delta payloads |
| 16.7 | Local image insertion with private attachment copy and synced attachment reference |
| 16.8 | Arbitrary file attachments with local copies |
| 16.9 | Create, filter and move documents between folders |
| 16.10 | Local title/content search |
| 16.11 | Debounced autosave to SQLite, with opportunistic cloud sync |
| 16.12 | Version snapshots, restore and cloud snapshot synchronization; local retention capped at 50 snapshots per document |
| 16.13 | PDF viewing using pdfrx |
| 16.14 | Rich Delta-based PDF generation with headings, inline formatting, alignment, lists, images and multi-page tables |
| 16.15 | Save/share PDF export |
| 16.16 | DOCX import of paragraph text from WordprocessingML |
| 16.17 | DOCX export to a standards-based minimal Office Open XML package |
| 16.18 | TXT import and export |
| 16.19 | OS share sheet for PDF, TXT and attachments |
| 16.20 | Native print dialog via printing package |
| 16.21 | Local attachment storage usage, attachment list and delete controls |
| 16.22 | Offline-first document/folder/version/attachment sync and conflict copies |
| 16.23 | Per-account local database isolation, Supabase owner RLS and private Storage policies |
| 16.24 | App-wide sync coordinator, lifecycle/auth triggers, foreground retry timer and account-wide sync lock |
| 16.25 | Resumable TUS uploads with persisted session/offset and streaming SHA-256-verified downloads |
| 16.26 | Conflict review UI with compare previews, keep-both and confirmed cloud-version restore |
| 16.27 | Post-confirmation local account purge including SQLCipher DB, attachments, decrypted staging, keys and account-scoped exports |

## Important first-release boundaries

- DOCX conversion intentionally targets reliable text-first interoperability. Complex Word layouts, floating objects, tracked changes, advanced styles and exact table/image fidelity are not guaranteed. DOCX import currently extracts paragraph text; export writes basic paragraphs and a title.
- PDF export preserves supported Quill formatting (bold, italic, underline, strike, named/numeric font sizes, text colour/highlight, headings, alignment, lists, indentation and blockquotes), local embedded images and structured table blocks. Images are orientation-corrected and downscaled to a 1,800 × 2,200 px ceiling; transparency is retained for PNG-like artwork and photographs are recompressed. A corrupt/unsupported image or source image above 20 MiB is represented by a clear placeholder. Advanced font families, arbitrary embed types, complex floating layouts and every Quill extension are not guaranteed to match a desktop word processor pixel-for-pixel.
- Journal tables are editable cell grids stored as a custom Quill block. They support cell text and row/column management; they are not spreadsheet tables and do not include formulas, merged cells or spreadsheet calculations.
- Image embeds and attachments are stored locally as authenticated AES-256-GCM ciphertext. Images attached through the dedicated image action are synced through the private bucket. Unsupported/third-party embed forms are not guaranteed to sync.
- SQLCipher Journal storage is supported on Android, iOS and macOS with the selected plugin. Journal storage intentionally fails closed on Windows, Linux and web until a SQLCipher provider is integrated for those platforms. Do not describe this as end-to-end encrypted storage; cloud Journal content remains server-readable under normal Supabase account/RLS controls.
- Legacy plaintext SQLite databases and attachment files are migrated on the next supported-platform app start. SQLCipher export row counts are verified before replacing the database. Filesystem flash wear-levelling means application code cannot guarantee forensic erasure of old physical plaintext blocks.
- PDF imports are saved as attachments and can be opened in the built-in viewer. PDF annotations, form filling and OCR are not included.
- Sync runs after local changes, on auth changes, on app pause/resume, and on a two-minute foreground retry timer. A static per-account sync lock prevents the app-wide coordinator and feature screens from running overlapping sync passes. Flutter timers are suspended when the OS suspends or terminates the process; this does not promise scheduled background execution after force-quit. Offline edits remain on device until the next successful sync.
- Sync conflict policy preserves the cloud version as a separate conflict-copy document and uploads the local version under the original document ID. This is a recovery strategy, not character-level collaborative merge.
- Attachments are encrypted on disk in independently authenticated 1 MiB AES-256-GCM chunks. Supabase downloads stream to disk; large uploads use TUS resumable chunks (6 MiB), with the upload URL and server-acknowledged offset persisted in SQLCipher so a retry can resume after process interruption. Supabase TUS sessions expire after 24 hours; an expired session is recreated and the upload restarts safely. Downloads are SHA-256 verified and completed uploads are idempotent. The bucket currently allows 45 MiB; files above that remain local-only and are reported by sync.
- Account deletion removes the local SQLCipher database (including WAL/journal/migration backups), per-account encrypted attachment folder, decrypted staging/cache, secure-storage keys, and account-scoped PDF/DOCX/TXT exports only after the server confirms deletion. User-picked original files outside Connectly's app-owned directories are intentionally not deleted. The server deletion function also removes the user-owned Storage objects before deleting the Auth user.
- A successful Supabase schema/advisor check does not replace multi-user auth tests, offline/online device testing, or platform builds.

## Supabase migrations applied

1. `20261130204225_create_connectly_journal_workspace`
2. `20261130204440_harden_connectly_journal_folder_scope`
3. `20261130204445_fix_connectly_journal_rls_recursion`
4. `20261202065713_connectly_journal_large_attachments_and_conflicts`

Earlier ownership-hardening migrations replace recursive RLS subqueries with composite ownership foreign keys. The latest migration adds conflict-source metadata and raises the private bucket limit to 45 MiB. The private bucket and all four tables were verified.

## Validation

Completed in this authoring environment:
- ZIP baseline integrity check before editing.
- Supabase project status checked as `ACTIVE_HEALTHY`.
- All four cloud tables confirmed with RLS enabled.
- Private `connectly-documents` bucket confirmed with a 45 MiB object limit.
- Journal cloud schema verified with `conflict_of_id`; attachment size constraint verified at 45 MiB.
- Supabase security and performance advisors were re-run. Existing project-wide warnings remain (including older exposed SECURITY DEFINER RPCs, disabled leaked-password protection, unused indexes and duplicate indexes on `messages`).
- Folder ownership constraints verified in Postgres.
- Local Dart source/configuration inspection and ZIP integrity checks are performed before delivery.

Not run here:
- `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`.
- Real SQLCipher database conversion and chunked AES-GCM attachment round-trip tests on Android/iOS/macOS.
- Android, iOS, Windows and macOS builds.
- Real-device PDF rendering/printing with rich text, large images and long tables; DOCX interoperability; offline cold-start; multi-device sync; resumable-upload interruption/restart acceptance; and conflict-resolution acceptance tests.

The authoring environment has no Flutter/Dart SDK. Do not treat the source ZIP as a platform-build or production-acceptance certificate.
