# Connectly MFA Recovery and Authenticator Replacement

## Implementation status

Connectly now uses a **verified second TOTP authenticator** as its supported recovery factor. The app does not generate or store custom recovery codes.

This is intentional. The connected project is a hosted Supabase project. Supabase's current Auth server implementation includes recovery-code endpoints and internal database tables, but the recovery-code enrollment and verification switches default to disabled. The hosted end-user Auth service does not currently expose a supported project setting to enable those switches. The experimental client APIs being documented for some SDKs do not override a server-side `mfa_recovery_codes_enroll_not_enabled` response.

A home-grown recovery-code table or Edge Function would not securely upgrade a Supabase session to `aal2`. It would create a second, weaker authentication system and could not safely satisfy Supabase's MFA gate. Therefore, no plaintext recovery codes, hashed custom codes, or MFA-bypass RPCs have been added.

## User experience delivered

- Users can enroll and verify additional TOTP authenticators.
- Enrollment uses a distinct friendly name for each factor and respects Supabase's ten-factor ceiling.
- A factor is not treated as a backup until Supabase confirms it as `verified`.
- Cancelling enrollment attempts to remove the pending, unverified factor from Supabase rather than merely hiding its QR code.
- The normal remove action is blocked unless at least two verified TOTP factors exist.
- Before removal, the app reloads the factor list from Supabase and checks again that another verified factor will remain.
- Removing a backup requires a separate confirmation and states that the other verified authenticator remains active.
- Turning MFA off is a separate, clearly labelled destructive action and requires a current TOTP challenge to be verified first.
- The sign-in challenge accepts any verified TOTP factor and lets the user choose a backup authenticator.
- The sign-in screen explains that a password reset does not bypass MFA and that losing all authenticators requires a verified support recovery process.

## Recommended user setup

1. Open **Privacy & security → Two-factor authentication**.
2. Set up the first authenticator and verify a current six-digit code.
3. Select **Add backup authenticator**.
4. Enrol it on a different device, or in a separately protected authenticator/password-manager vault.
5. Verify the backup code and confirm that both verified authenticators are listed.
6. Keep the setup key private. Do not send QR codes, setup keys, or one-time codes to support or anyone else.
7. When replacing an authenticator, add and verify its replacement before removing the old factor.

## Lost-device procedures

### One authenticator is unavailable

At sign-in, select the other verified authenticator from the factor selector and enter its current TOTP code. After signing in, enrol and verify a replacement backup before removing the lost factor.

### Every authenticator is unavailable

There is deliberately no “skip MFA” button. Password recovery alone must not be treated as proof that the MFA factor can be bypassed. The user must contact Connectly through its verified support channel and complete an account-ownership review. Support staff must never ask the user to disclose a TOTP code, QR code, authenticator seed, or password.

Any eventual support-operated factor reset must be performed server-side with a narrowly scoped administrative credential kept in a trusted server environment, require a documented identity-verification procedure, revoke affected sessions, and require the user to enrol a new authenticator immediately. The service-role key must never be shipped in the Flutter app.

## Native recovery-code enablement: future prerequisite

If Supabase enables end-user recovery-code support for hosted projects, Connectly should use Supabase Auth's native recovery-code lifecycle only:

- generate only after a different factor is already verified and the session is at `aal2`;
- display the plaintext set once and make the user explicitly acknowledge secure storage;
- fetch status without ever trying to retrieve the original codes;
- regenerate only after recent `aal2` verification, warning that the old set becomes invalid immediately;
- verify a single code through the Auth server during the MFA challenge and let Supabase upgrade the session to `aal2`;
- never mirror the code values into `public` tables, analytics, logs, crash reports, or app preferences.

Do not enable recovery codes by editing application `supabase/config.toml`; hosted Auth runtime flags are not controlled by that local CLI file.

## Files changed

- `lib/features/security/presentation/privacy_security_pages.dart`
  - backup factor enrollment, verified-factor replacement guard, pending-enrollment cancellation, explicit MFA disable confirmation, and recovery guidance;
  - backup authenticator selection and lost-all-factors guidance on the sign-in MFA challenge.
- `lib/core/security/security_rules.dart`
  - reusable TOTP format validation, factor-removal guard, and factor-count guard.
- `test/security/security_rules_test.dart`
  - tests for TOTP validation and the authenticator replacement safety rules.

## Backend impact

No production database migration, Auth user mutation, Edge Function deployment, or secret change was made for this work. The connected project's existing Auth schema contains Supabase-managed recovery-code relations, but schema presence alone does not mean that hosted Auth has enabled the recovery-code endpoints. No user MFA factors were read, changed, or removed during inspection.

## Validation limitations

The environment used for this source update does not contain the Flutter or Dart SDK. The source and test changes were inspected, but `flutter analyze`, `flutter test`, and physical-device Auth flows must still be run in the project's Flutter build environment. Hosted recovery-code enablement was not claimed or simulated.
