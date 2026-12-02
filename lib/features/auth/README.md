# Authentication feature

- `data/`: Supabase Auth and profile repository operations.
- `domain/`: Riverpod providers and feature-level auth state access.
- `presentation/`: splash, welcome/onboarding, registration, login, verification, recovery, username, profile setup and session management screens.

Keep authentication and account lifecycle logic in this feature. Do not add password storage or privileged Supabase keys to the client.

## MFA recovery

Connectly supports multiple verified TOTP authenticators. Users should enrol a backup on a separate device and verify it before replacing or removing an existing authenticator. The security screen prevents removal of the last verified factor through the normal replacement action. If every authenticator is lost, the user must complete Connectly's verified support recovery process; password reset is not an MFA bypass.

Hosted Supabase Auth currently does not enable recovery-code enrollment for Connectly end users. Do not create custom recovery codes in application tables or store them on-device: a custom code verifier cannot upgrade a Supabase session to `aal2`. See the project-root `MFA_RECOVERY_IMPLEMENTATION.md` for the platform limitation and operational procedure.
