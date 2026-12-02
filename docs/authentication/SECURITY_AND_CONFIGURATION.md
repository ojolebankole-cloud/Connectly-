# Connectly authentication: security and setup reference

## Supabase project

- Project name: Connectly
- Project reference: `bgribwhwsdpidawbevcg`
- Region: `eu-west-1`
- Project status at integration: `ACTIVE_HEALTHY`
- Flutter SDK dependency: `supabase_flutter: ^2.18.3` (stable v2 API selected rather than the v3 prerelease/major migration path)
- Client key type: Supabase publishable key only

## Security controls implemented

- Supabase Auth owns credential storage and password verification.
- Auth sessions are persisted by the Supabase Flutter SDK using its default SharedPreferences-backed local-storage implementation. This is supported across the four targets but is not an encrypted Keychain/Android Keystore store. A `flutter_secure_storage` migration is deliberately deferred until Android API 23+, macOS Keychain entitlement/provisioning, Windows ATL build requirements and all four platform builds can be verified together. Do not describe the current session cache as hardware-backed.
- Passwords are never written to the profile table, app preferences or logs.
- The client only receives the project's publishable key; the service-role/secret key is never included.
- Profile rows are protected by RLS. The authenticated SELECT policy exposes only the non-secret profile fields in this table; the UPDATE policy binds the row to `auth.uid()` in both `USING` and `WITH CHECK`.
- Username syntax and uniqueness are enforced in PostgreSQL, not only in the Flutter form.
- The profile-creation trigger reads user metadata only to seed a display name. It does not use user metadata for authorization.
- Trigger functions use a fixed/empty search path where applicable and are not executable by `anon` or `authenticated` client roles.
- Supabase advisor checks returned no outstanding security, performance or health findings after the migration set was applied.

## Email delivery caveat

The app's email confirmation and recovery requests call Supabase Auth. The hosted default email sender currently sends only to addresses belonging to the Supabase organization team and is limited to 2 emails per hour for the whole project. A real public launch needs a configured SMTP provider or another approved email delivery integration. A provider's free tier is not assumed unlimited or permanent. Keep email confirmation enabled; disabling it would allow unverified addresses to register as confirmed.

## Phone delivery caveat

The optional phone-change OTP flow is implemented using Supabase Auth. No SMS provider was connected because SMS delivery is not assumed free. Supabase test phone numbers can use a fixed OTP without sending an SMS, but Supabase still requires the phone provider and an SMS provider configuration to be enabled. Configure a test number and fixed code in Authentication → Sign In / Providers → Phone before testing; remove/expire test numbers before production. Do not add SMS as a mandatory registration step while a reliable zero-cost delivery path is unavailable.

## Dashboard checklist

- [ ] Integrations → Data API exposes the `public` schema (required for the Flutter client to query `public.profiles`); table grants and RLS policies are already applied.
- [ ] Authentication → URL Configuration → Additional Redirect URLs includes `connectly://auth-callback`.
- [ ] Site URL is a valid HTTPS site origin; do not use the custom app scheme as the site URL.
- [ ] Email confirmation remains enabled.
- [ ] Confirmation and recovery templates retain Supabase's supported confirmation URL/token variables.
- [ ] SMTP delivery is configured and verified if accounts outside the organization need email delivery.
- [ ] Phone provider/test numbers are configured only if phone verification is to be tested.
- [ ] Windows installer registers the `connectly` protocol.
- [ ] No secret/service-role key has been added to client assets, source control or CI build arguments.

## Known session limitation

Supabase client sign-out supports the current session and all other refresh-token sessions. This milestone includes current-session sign-out and sign-out-other-sessions. It does not expose a complete list of named devices, IP addresses or last-active timestamps in the app UI. A strict device inventory/revocation centre requires a trusted server-side administrative design and is not simulated here.
