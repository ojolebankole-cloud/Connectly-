# Connectly Moderation, Reporting and Appeals Policy
**Operational owner:** Koledev | **Policy version:** 1.0 | **Effective:** 2 December 2026

## Reporting
In-app reports are available for user accounts, content, moments and community messages where the relevant report action is exposed. Submit the item and a concise factual explanation. Do not submit false, malicious or duplicate reports to harass another user. Reporters should not publish the report or evidence publicly.

## Triage priorities and service targets
- Imminent safety threats, child-safety concerns, credible violence or active account compromise: immediate triage; target under 1 hour.
- High-severity harassment, threats, impersonation, scams or exposure of private information: initial review target within 24 hours.
- Routine reports: initial review target within 72 hours.
- Appeals: acknowledge/assign within 7 calendar days; target reasoned decision within 14 calendar days.
These are operational targets, not guaranteed response times.

## Review standard
Review the target, reported material, relevant context, history and available evidence. Preserve only the minimum evidence necessary. Do not decide solely on popularity or an unverified allegation. Apply the least restrictive effective response and record a concise reason. Do not disclose reporter identity except where legally required.

## Possible actions
No action; content removal; warning; temporary account suspension; long-term/permanent account ban; or referral to the platform owner or competent authority where appropriate. Suspensions/ban restrictions are account-wide and can block access to authenticated data, not merely posting. Severe or repeated abuse may receive stronger action.

## Appeals
A user with a valid signed-in session can select an eligible warning, removal, suspension or ban under **Privacy & security → My reports & decisions** and submit an explanation of at least 20 characters. One appeal is accepted per moderation action. Appeals are assigned to a separate appeals reviewer, lead moderator or owner; a reviewer must not decide their own original action. Outcomes are upheld, overturned or dismissed, with an explanation. Overturned account restrictions are removed and eligible content may be restored if the underlying row remains available.

**Known access limitation:** a user signed out by a long-term ban cannot currently sign back in to use the in-app appeal flow. Before launch, configure a public, email-verified appeal/support intake: **[INSERT PUBLIC APPEAL EMAIL OR HTTPS FORM]**. Do not launch with this unresolved.

## Moderator access and confidentiality
Moderator roles are owner, lead moderator, moderator and appeals reviewer. Privileged moderation and provisioning require an MFA/AAL2 session. Use individual accounts, least privilege and prompt revocation. Treat reports, evidence, account identifiers and action history as confidential. Escalate conflicts of interest.

## Retention
Current operational defaults: open reports retained until resolved; closed report narrative/evidence text redacted 180 days after closure; closed report rows removed 2 years after closure/review; resolved appeals removed 3 years after decision; moderation audit actions retained 7 years. Legal holds and mandatory reporting duties override routine deletion where lawful. Review these periods with counsel for each launch jurisdiction.

## Abuse and platform protection
Turnstile integration exists but is inactive until the production site key, origin and server-side secret are configured. Auth IP rate limits are platform defaults and must be reviewed in the production dashboard. Leaked-password protection is currently disabled due to the connected organisation's plan boundary; do not claim it is enabled. Monitor abuse patterns and keep email confirmation enabled.
