# Connectly Journal local encryption

## What is encrypted

- The per-account Journal SQLite database is SQLCipher-encrypted.
- SQLCipher keys are random 256-bit values held in `flutter_secure_storage` and are not written beside the database.
- Attachment files use the `C4JE2` chunked AES-256-GCM format. A distinct random 256-bit attachment key is held in platform secure storage per account. Each 1 MiB chunk has a random 96-bit nonce and authenticated data containing the account ID, attachment ID and chunk index. Existing `C4JE1` encrypted files remain readable; newly encrypted files and files migrated from legacy plaintext use `C4JE2`.
- Document image embeds store `connectly-attachment://<id>` references, not decrypted temporary paths.

## Legacy migration

On the next app start on a supported platform, an existing plaintext SQLite database is opened without a key, copied to a separate SQLCipher database with `sqlcipher_export`, and checked against the original table row counts. Only after the encrypted copy can be opened with its key is it moved into place. The plaintext backup is deleted after verification. Legacy attachment files are encrypted and their database paths updated before Journal UI is shown.

The migration is designed to preserve user data and fail closed. Keep a normal device backup before installing a build that changes local database encryption. App-level deletion cannot guarantee physical erasure of old blocks on flash storage because of filesystem journaling and flash wear-levelling.

## Attachment viewing

Attachments remain encrypted on disk. New local encryption and decryption operate in bounded 1 MiB chunks; a decrypted working copy is written to the OS temporary directory only when the user opens, previews, exports or shares an attachment. Sync stages large files on disk and uses streamed Supabase Storage transfers; TUS upload sessions resume from the server-acknowledged byte offset stored inside the encrypted local database. Supabase expires incomplete TUS sessions after 24 hours; an expired session is recreated and uploaded again from offset zero. The temporary cache is cleared at app startup, explicit sign-out, and attachment deletion. A process crash may leave temporary files until the next startup cleanup.

## Supported platforms

The selected `sqflite_sqlcipher` plugin provides SQLCipher on Android, iOS and macOS. Windows, Linux and web are deliberately blocked from opening the Journal database rather than falling back to plaintext SQLite. Add and test a SQLCipher-compatible database provider before enabling Journal on those platforms.

## Cloud boundary

This is local-at-rest encryption, not end-to-end encryption. During synchronization, attachment bytes are decrypted to a temporary file and uploaded over HTTPS to the private `connectly-documents` Supabase bucket. Cloud Journal content remains readable to the authenticated service under the configured RLS policies.

## Verification still required

This source package was prepared without a Flutter/Dart SDK. Run `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, and Android/iOS/macOS builds. Then test: a fresh encrypted database, migration of a real legacy database with attachments and versions, wrong/missing key behavior, attachment round trips, editor image rendering, PDF open/share, sign-out cache cleanup, and online/offline sync. Do not treat source inspection or ZIP integrity as a successful native build.
