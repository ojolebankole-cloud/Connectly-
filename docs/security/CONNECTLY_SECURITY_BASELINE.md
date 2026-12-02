# Connectly Security Baseline (standard messaging)

Connectly intentionally uses conventional server-mediated messaging. It does not
implement Signal Protocol, E2EE, ratchets, device key directories, or encrypted
message envelopes. The server can process message content to provide chat,
moderation, search, export, and other app features. Do not describe chats as
end-to-end encrypted.

## 1. Transport security

- Supabase project URL and configured AI/API endpoints are validated as HTTPS
  outside loopback development.
- Supabase Realtime uses the secure WebSocket transport selected by the HTTPS
  Supabase endpoint.
- Android disables cleartext traffic (`usesCleartextTraffic=false`).
- iOS App Transport Security disallows arbitrary cleartext loads.
- The app only embeds the Supabase publishable key. Secret/service-role keys
  must remain server-side.

## 2. Data at rest

- Supabase-managed Postgres, Storage objects, and database backups are encrypted
  at rest by the hosting platform using AES-256. Supabase project APIs accept
  HTTPS/TLS 1.2 and TLS 1.3. This is provider-managed infrastructure encryption,
  not application-level field encryption and not E2EE.
- Supabase Auth sessions and PKCE verifier values are stored using
  `flutter_secure_storage`.
- Pending offline message drafts and resumable Storage upload URLs are stored
  using platform secure storage. A one-time migration moves the legacy
  SharedPreferences message queue into secure storage.
- The offline Journal database uses SQLCipher with a per-account random key
  stored in platform secure storage. Existing plaintext SQLite databases are
  converted with SQLCipher `sqlcipher_export`, checked table-by-table for row
  count preservation, then replaced only after the encrypted copy opens with
  the new key. An original plaintext backup is retained until verification
  succeeds and is then removed on a best-effort basis.
- Journal attachment files are encrypted locally with AES-256-GCM using a
  separate per-account key in platform secure storage. Each file uses a random
  nonce and account/attachment-bound authenticated data. Temporary decrypted
  copies are written to the OS temporary directory only when an editor, PDF
  viewer or share action needs the plaintext; the cache is cleared at startup
  and on explicit sign-out. Physical erasure of flash-media blocks cannot be
  guaranteed by an application.
- SQLCipher-backed Journal storage is currently supported by the selected
  plugin on Android, iOS and macOS. Journal storage fails closed on Windows,
  Linux and web rather than silently falling back to plaintext SQLite. Those
  platforms need a separately integrated SQLCipher provider before Journal
  can be enabled there.

## 3. Authentication and authorization

- Supabase Auth is the account identity provider.
- Auth sessions are stored in platform secure storage.
- TOTP MFA enrollment/challenge flows and AAL2 route checks are present.
- Device-session inventory is scoped to the signed-in owner.
- Database authorization is enforced with PostgreSQL Row Level Security (RLS),
  membership checks, ownership checks, block/privacy rules, and role checks.
- The client uses only the public Supabase publishable key. Never add a
  service-role/secret key to Flutter source, build variables, or app bundles.

## 4. Private uploaded media

- `connectly-media`, `group-media`, `community-media`, `feed-media`,
  `moments-media`, `stories-media`, and `connectly-documents` are private
  buckets. Downloads require an authorized JWT or a time-limited signed URL.
- Storage RLS scopes access to conversation/group/community membership,
  content visibility, owner folders, and account ownership.
- Profile media is intentionally public identity artwork (`profile-media`).
  Do not upload private documents or conversation attachments to that bucket.
- The security migration fixes the group/community scope checks for
  `connectly-media` uploads and ensures group/community bucket uploads respect
  each space's `media_enabled` setting.

## 5. Database migration and verification

Apply the migration
`20261201205812_remove_signal_use_harden_private_media.sql` to the connected
Supabase project before distributing this app version. Its preflight guard
stops if any non-standard conversation/group or encrypted message envelope is
found. It removes dormant Signal-only schema/guards and fixes private media
policy checks without deleting ordinary message data.

## 6. Supabase password-protection plan boundary

Leaked-password screening remains disabled by choice. The connected Supabase
organisation is on the Free plan, and this Auth feature requires a paid Pro
plan or above. Connectly will not upgrade or incur a paid subscription for this
setting. The Security Advisor warning is therefore an acknowledged limitation,
not a claim that the setting is enabled.

## 7. Validation status

- Source-level inspection and archive integrity checks were performed.
- Flutter format/analyze/tests and native builds require the Flutter SDK and
  platform toolchains; they have not been run in this environment.
- SQLCipher migration and AES-GCM file flows are implemented in source but
  still require Android/iOS/macOS device acceptance tests before production.
- Supabase's live schema, RLS policies, and Storage buckets were inspected.
  The SQL migration was applied to the live Supabase project and verified. The same migration is included in this package for reproducibility.
- A third-party security review/penetration test is still required before
  public production launch.
