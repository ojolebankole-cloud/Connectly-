# Connectly privacy, moderation and abuse operations

## Scope and enforcement

Connectly uses Supabase Auth, PostgreSQL RLS, private moderation tables and Storage policies. A block between two people is bilateral for their interaction: each person can remain in a shared group/community, while the two blocked accounts cannot see one another's messages, shared media or media metadata. Other group members continue to see the conversation normally. A blocked account cannot be newly invited by the other person into a shared group/community.

A platform suspension is account-wide, not merely a posting lock. The database's restrictive `connectly_active_account_required` policies deny authenticated reads and writes across RLS-protected public tables and Storage. The app checks account status on startup and every 45 seconds while open. Moderator actions synchronize a temporary or long-term ban through Supabase Auth Admin; this prevents new sign-ins/refreshes as well. An Auth synchronization error is reported explicitly and the database restriction remains active until the moderator retries.

Platform moderation, owner provisioning and appeals review require an AAL2 (MFA-verified) session. Use a verified TOTP authenticator before claiming owner access or moderating.

## Story and media cleanup

- Stories expire after 24 hours.
- Archived stories remain available to their owner after expiry while archive is enabled.
- Turning the story archive preference off marks existing story rows as unarchived. Expired, unarchived story rows and their dependent metadata are removed on the next cleanup run.
- A 2-hour grace period protects in-flight uploads and metadata commits.
- Every 15 minutes, a scheduled Edge Function asks the database for a bounded batch of unreferenced objects in the Connectly media buckets. The Edge Function removes objects through the Supabase Storage API (not by deleting Storage metadata rows directly).
- The cleanup compares objects against profile/avatar/cover paths, post media, stories, moments, group/community messages, managed media assets and journal attachments. It processes at most 200 candidate objects per run, in batches of 100 per bucket. Repeated runs drain larger backlogs.
- Failures are reported by the cleanup function and are retried by the next scheduled run. The 2-hour grace period is intentional.

## Moderation retention schedule

These are Connectly's default operational retention periods. They should be reviewed against the jurisdictions in which the service operates and any legal hold or child-safety reporting duties.

| Record | Retention |
| --- | --- |
| Open or unresolved reports | Retained until resolved; never auto-purged while open |
| Closed report narrative/evidence text | Redacted 180 days after closure |
| Closed content, user, community and moment report rows | Deleted 2 years after closure/review |
| Resolved appeals | Deleted 3 years after decision |
| Platform moderation audit actions | Retained 7 years |
| Community moderation audit actions | Retained 7 years |
| Media objects no longer referenced by a record | 2-hour grace, then eligible for cleanup |

A daily database job runs at 03:30 UTC to apply the report/appeal retention schedule. It does not purge open reports. Moderator action history is retained separately from the report record so decisions remain auditable for the defined seven-year period.

## Trusted moderator roles

- **Owner:** controls platform moderator provisioning and escalation; can review appeals.
- **Lead moderator:** can provision/revoke non-owner moderators and handle high-severity moderation; can review appeals.
- **Moderator:** triages reports, warns users, removes violating content and applies temporary or long-term account restrictions.
- **Appeals reviewer:** reviews appeals independently; cannot review a decision they originally made.

Use the least privileged role. Provision only an existing, verified Connectly account by exact username. Revoke access promptly when a person leaves the team or no longer needs it. Do not share moderator accounts or bootstrap credentials. Owner bootstrap is single-use and expires after 30 days. Keep the token in a password manager and do not put it in source control or app configuration.

## Moderator responsibilities

1. Review reports only for legitimate platform-safety purposes and access only the minimum information needed.
2. Treat report details, user identifiers, evidence and moderation history as confidential.
3. Check the reported content/context before acting; do not act solely on popularity, personal disagreement or an unverified allegation.
4. Record a concise, factual reason for warnings, content removals, suspensions, bans and restorations.
5. Use the least restrictive effective action. A permanent account ban is a last resort for severe or repeated abuse.
6. Never investigate, moderate or appeal-review a matter involving a personal conflict; refer it to another reviewer.
7. Do not disclose reporter identities to reported users unless legally required.
8. Escalate credible threats, child-safety concerns, imminent harm, doxxing and suspected exploitation immediately to the platform owner/lead and follow applicable legal reporting obligations.

## Operational review timelines (targets)

- Imminent safety threats, child-safety reports, credible violence or active account compromise: immediate triage; target under 1 hour.
- Other high-severity reports (credible harassment, threats, impersonation, scams or exposure of private information): initial review within 24 hours.
- Routine reports: initial review within 72 hours.
- Appeals: acknowledge/assign within 7 calendar days and target a reasoned decision within 14 calendar days.

These are operational targets, not a guarantee of response. If a queue exceeds its target, the moderator must flag it to the lead/owner and record the delay reason.

## Standard moderation procedure

1. Open the platform moderation queue and sort oldest/highest-risk reports first.
2. Check the target, content, context, report history and any relevant prior actions.
3. Preserve only the minimum evidence needed for a fair decision. Avoid copying sensitive material into external chat or personal devices.
4. Select the least restrictive action and provide a reason. Account suspension/ban blocks sign-in and account data access, not just posting.
5. Confirm the result. If Auth ban synchronization fails, the UI reports that condition; retry the same action rather than assuming sign-in has been blocked.
6. Review follow-up reports for the same target and escalate repeat/severe cases.
7. Do not close an appeal yourself if you made the original decision.

## Appeals

Users with a still-valid signed-in session can open **Privacy & security → My reports & decisions**, select an appealable warning, content removal, suspension or ban, and submit a reason of at least 20 characters. One appeal is accepted per moderation action. Appeals are reviewed by a separate appeals reviewer, lead moderator or owner. Outcomes are **upheld**, **overturned** or **dismissed**, with a recorded explanation. An overturned account restriction is removed and the Auth ban is synchronized back to unbanned status; removed content is restored where the underlying row still exists. **Current limitation:** a user who has already been signed out by a long-term ban cannot sign back in to submit the in-app appeal. A public, email-verified appeal intake/support contact has not yet been configured; the owner must provide that external contact before production launch.

## Signup abuse protection and IP limits

Connectly's Flutter signup now supports a Cloudflare Turnstile challenge and passes its short-lived token to Supabase Auth. To activate it:

1. Create a Turnstile widget for the real Connectly app hostname in Cloudflare.
2. Put only the public site key in `TURNSTILE_SITE_KEY` and the matching verified HTTPS origin in `TURNSTILE_ORIGIN` (or pass them as Dart defines).
3. In Supabase Dashboard → Authentication → Bot and Abuse Protection, enable CAPTCHA, choose Cloudflare Turnstile and save the matching **secret key**. Never put the secret key in Flutter, `.env`, or source control.
4. Add the actual production hostname to the Turnstile widget's allowed hostnames. Use a separate development widget/hostname for local testing.
5. Test successful, expired, failed and replayed challenges before enabling signup in production.

The project security scan also found Supabase Auth leaked-password protection disabled. Enable Authentication → Password Security → Leaked Password Protection (HaveIBeenPwned check) before production. The code deliberately does not ship fake site keys or a fake CAPTCHA. Until a real site key/origin and server-side secret are configured, the challenge is not active. Supabase Auth has built-in IP-based endpoint rate limits separate from Connectly's account-based database rate limits. Supabase's documented defaults include 30 signup/sign-in/recovery/resend/OTP requests per 5 minutes per IP, 30 verification requests per 5 minutes per IP, and 150 token-endpoint requests per 5 minutes per IP (with burst behavior). These are platform defaults, not a custom rate-limit configuration applied by this update. Review and tighten Authentication → Rate Limits for signup, verification, recovery and OTP endpoints. The native app calls Supabase Auth directly, so Auth sees the client IP; do not proxy these calls through a server without correctly forwarding the end-user IP. For additional edge/WAF controls, use a supported custom Auth domain behind an IP-aware WAF; account-based limits alone are not IP protection.

Turnstile provides the primary signup bot challenge. Keep email confirmation enabled, monitor repeated signup/verification failures, and review suspicious report/message bursts. Do not rely on client-only checks or account ID throttles as bot detection.

## Outstanding operational dependencies

- The project owner must claim the single-use owner bootstrap using the one-time token supplied with this delivery, after signing in and completing MFA.
- The Cloudflare Turnstile site key, verified app hostname/origin and server-side secret must be created in the owner's Cloudflare/Supabase dashboards; they cannot be invented or enabled without those credentials.
- Review the retention periods against local law and configure a legal hold process before using this policy in a regulated production environment.
