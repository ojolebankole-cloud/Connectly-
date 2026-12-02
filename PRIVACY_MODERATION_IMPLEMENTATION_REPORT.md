# Connectly privacy & moderation implementation report

## Delivered in this update

- Automated Story expiry/archive cleanup and orphaned Storage object removal through a 15-minute scheduled Edge Function, with a 2-hour upload grace period and bounded batches.
- Turning Story archive off now marks existing Story rows as unarchived so expired files become eligible for cleanup.
- Shared group/community block enforcement for message reads, media reads and metadata, plus blocked-user invitation prevention without ejecting either person from shared spaces.
- Restrictive account-wide RLS rules across all RLS-enabled public tables and Storage, plus a Supabase Auth ban/unban sync path for temporary suspensions and long-term bans.
- App-level account restriction guard and a restricted-account screen; active sessions can still reach their moderation decision/appeal screen.
- Trusted moderator roles (owner, lead moderator, moderator, appeals reviewer), one-time owner bootstrap, username-based provisioning/revocation, roster view and MFA/AAL2 requirement.
- Independent appeals submission/review, decision reasoning, appeal outcome visibility and restoration of account/content on overturned decisions.
- Scheduled moderation retention with evidence redaction and defined report, appeal and audit retention periods.
- Turnstile signup UI/token handoff, environment configuration points and operational setup instructions.
- Additional account-restriction checks in local call-related Edge Function sources so those service-role paths do not bypass restrictions when deployed.

## Live Supabase work

Project: `bgribwhwsdpidawbevcg`.

Applied database migrations covering the controls above. Deployed and activated:
- `connectly-media-cleanup` (JWT gateway verification disabled; protected by a high-entropy scheduler header checked against a SHA-256 digest in the function)
- `connectly-moderation-action` (JWT required; synchronizes database restrictions with Supabase Auth bans)
- `connectly-review-appeal` (JWT required; synchronizes unban after an overturned appeal)

Scheduled jobs:
- Media cleanup every 15 minutes.
- Moderation retention daily at 03:30 UTC.

A cleanup smoke test returned HTTP 200 with `success: true`, `removed: 0`, `failedBuckets: 0`. The database had no expired unarchived Stories, orphaned media metadata or eligible orphaned Storage objects at the time of the check. No user content or account was deleted/modified during the smoke test.

The platform moderator table currently has zero active moderators. Owner provisioning is intentionally not guessed or assigned to an arbitrary account; the project owner must claim it with the single-use bootstrap token supplied in the delivery response, after signing in and completing MFA.

## Configuration still requiring owner credentials/action

- Cloudflare Turnstile site key, matching app hostname/origin and server-side secret must be created by the owner and configured in Cloudflare + Supabase Auth Dashboard. The Flutter widget and token handoff are implemented, but CAPTCHA is not active until those values are supplied.
- Supabase Auth's IP-based rate limits are platform defaults; this update did not change project Auth rate-limit values. Review/tighten them in Authentication → Rate Limits.
- Supabase Auth leaked-password protection was reported disabled by the project security scan. Enable it in Authentication → Password Security before production.
- A public/email-verified appeal intake for a banned user who has already been signed out is not configured. In-app appeals work while the user retains a valid session. The owner must configure an external support/appeal contact for fully signed-out banned users.

## Validation and limitations

- Supabase migrations applied successfully.
- Edge Functions deployed and active; cleanup HTTP smoke test passed.
- SQL inspection confirmed all public tables have RLS enabled, account-restriction policy coverage is installed, the appeals table has RLS enabled, scheduled jobs are active, and no moderator has been provisioned yet.
- Flutter and Dart SDKs are not installed in this execution environment. I therefore could not run `flutter pub get`, `flutter analyze`, `flutter test` or device-level UI testing. The Dart changes passed delimiter/structure checks only. Run Flutter dependency resolution, analyzer, tests and Android/iOS device checks before release.
- Existing local migration `20261201220000_connectly_call_push_and_liveness.sql` was preserved and not applied as part of this moderation task.
