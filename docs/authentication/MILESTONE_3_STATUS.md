# CONNECTLY — MILESTONE 3: AUTHENTICATION AND ONBOARDING

Implementation status: **Source implementation delivered; external delivery configuration and live end-to-end verification remain.**

## Implemented in Flutter

- Splash screen and authenticated-startup routing.
- Welcome screen and three-page onboarding introduction.
- Email/password registration with password confirmation and display-name metadata.
- Email/password sign-in.
- Email confirmation resend and optional six-digit signup OTP entry. Confirmation links are handled by the Supabase Flutter deep-link integration.
- Password recovery request and recovery-password update flow.
- Username creation with client-side validation, server-side format constraint and case-insensitive unique index.
- Initial profile setup and onboarding completion flag.
- Optional phone number change and phone-change OTP verification flow.
- Supabase auth state listener and persisted SDK session handling.
- Current-device sign-out and sign-out-other-sessions action.
- Session summary screen. Supabase's client SDK does not expose a full device inventory here, so named per-device session listings are not claimed.
- Android internet permission and callback URL registration; iOS/macOS callback URL registration; macOS sandboxed outgoing-network entitlements; Windows protocol registration instructions.
- Auth page and onboarding widget tests.

## Supabase project work completed

Connected project: `Connectly` (`bgribwhwsdpidawbevcg`, region `eu-west-1`). The Supabase organization is currently on the **Free** plan; no plan upgrade or paid provider was initiated.

Applied migrations:

- `20261130145500_create_connectly_profiles_for_auth`
- `20261130145708_remove_unused_profiles_created_at_index`
- `20261130145723_restrict_internal_trigger_function_execution`
- `20261130145813_harden_connectly_profile_seed_name`

The migration creates `public.profiles` with:

- `id` linked to `auth.users(id)` with cascade delete.
- Nullable unique username (case-insensitive index), 3–20 lowercase letters/numbers/underscore constraint.
- Display name (2–40 characters), biography (maximum 160 characters), avatar path and onboarding completion state.
- Creation/update timestamps and update trigger.
- RLS enabled. Authenticated users can read profile rows; users can update only their own row.
- An Auth trigger creates the initial profile row after a new Supabase Auth user is inserted.
- No public/anonymous profile table access and no service-role key in the client.

Verification performed after migration:

- Supabase project reported `ACTIVE_HEALTHY`.
- `public.profiles` appeared in the project schema with the expected columns and FK to `auth.users`.
- RLS enabled and two policies present.
- SQL role privileges verified: `anon` has no SELECT/UPDATE on `public.profiles`; `authenticated` has SELECT/UPDATE, constrained by the RLS policies.
- Supabase security/performance/health advisor checks returned no remaining issues after restricting the existing event-trigger helper function and the profile timestamp trigger function from client execution.
- The existing `public.rls_auto_enable()` event trigger remains enabled; only client `EXECUTE` permissions were revoked, preserving automatic RLS enablement while removing its exposed RPC permission.
- Migration recorded in Supabase migration history.
- Initial profile row count was zero before any Connectly test account was registered.

## Required external setup before real-user verification

1. Confirm Integrations → Data API exposes the `public` schema, then add `connectly://auth-callback` to Supabase Authentication → URL Configuration → Additional Redirect URLs.
2. Confirm email provider and confirmation setting. Supabase's built-in hosted email sender currently sends only to organization team addresses and is limited to 2 emails per hour; sending to arbitrary user inboxes requires custom SMTP or an approved email hook. Review provider free-tier limits/terms before using one.
3. Phone verification requires an SMS provider or temporary Supabase test-number configuration. No paid SMS provider was configured. Phone verification remains optional and cannot be claimed live-verified.
4. Register the `connectly` URI protocol for installed Windows desktop builds as documented in `PLATFORM_CALLBACKS.md`.

## Not claimed as verified

The available environment does not have Flutter/Dart SDKs. `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, and native builds were not run here. No live email confirmation, password recovery, SMS OTP, or multi-device sign-in test was performed. The source includes tests and GitHub Actions can run SDK-dependent checks after the repository is pushed, but CI results are still required.

## Security boundaries and limitations

- Supabase Auth owns password hashing, email/phone verification and refresh-token sessions. Connectly does not store passwords.
- Session persistence currently uses the Supabase Flutter SDK default SharedPreferences-backed local storage. This is not an encrypted Keychain/Android Keystore store; a secure-storage migration is deferred until all four native platform builds and the additional macOS/Windows/Android requirements can be validated together.
- The Flutter app contains only the Supabase URL and publishable key. Never add a Supabase secret/service-role key to client code or repository secrets used by the app.
- RLS, not the publishable key, protects profile rows.
- The profile SELECT policy currently allows signed-in users to read profile rows; this is intentional for username discovery and the future social identity layer. Private fields must not be added to this table without revisiting its read policy.
- User-editable metadata is used only to seed a display name; it is not used for authorization.
- Sign out other devices revokes other refresh-token sessions. Existing access JWTs may remain valid until expiry; this is normal Supabase token behaviour.
- The current UI cannot enumerate each remote device's friendly name, IP or last activity using the exposed client SDK.

## Acceptance summary

| Phase | Status |
|---|---|
| 3.1 Splash | Implemented |
| 3.2 Welcome | Implemented |
| 3.3 Onboarding | Implemented |
| 3.4 Registration | Implemented; live email delivery depends on project SMTP limits/settings |
| 3.5 Login | Implemented |
| 3.6 Email verification | Implemented; callback allow-list and email delivery setup required |
| 3.7 Phone verification | Implemented as optional integration; SMS provider configuration required |
| 3.8 Password recovery | Implemented; email delivery/callback setup required |
| 3.9 Username creation | Implemented with database uniqueness constraint |
| 3.10 Profile setup | Implemented |
| 3.11 Session management | Implemented for local sign-out and current session state |
| 3.12 Multi-device authentication | Supabase persistent sessions and sign-out-others implemented; device inventory not available |
| 3.13 Security testing | RLS and migration checks performed; full auth penetration and end-to-end tests pending |

Milestone 3 is therefore **implementation-delivered but not fully acceptance-verified** until the external auth settings are configured and GitHub Actions plus real inbox/device tests pass.
