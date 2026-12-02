# Connectly Data Collection and Store Privacy Disclosure Worksheet
**Product:** Connectly 2.1.0 | **Developer:** Koledev

This is a source-informed implementation worksheet, not a substitute for the Google Play Data safety form or Apple's App Privacy questionnaire. Reconcile it against production dashboards, SDK behaviour, backend logs, data regions and legal advice before submission.

| Data category | Source-grounded examples | Purpose | Store form follow-up |
|---|---|---|---|
| Account identifiers/contact | Supabase Auth user ID, email, username/profile | Account creation, login, recovery, profile | Confirm whether email/phone collected and linked |
| User content | Posts, comments, stories, moments, messages, community content, journal entries | Core social/product features, storage, moderation, export | Distinguish user-generated content, messages, files |
| Photos/videos/audio | Camera captures, uploaded media, voice notes, call media | Capture, upload, calling, playback, editing | Confirm collection vs transient processing and retention |
| Documents/files | Selected uploads, attachments, AI file uploads | User-requested document and AI features | Identify file types and processors |
| App activity | Reactions, likes, follows/memberships, read receipts, privacy settings | Feature operation and user controls | Confirm analytics/event logging separately |
| Messages | Direct/group/community message content and metadata | Messaging, delivery, moderation, search/export | Do not claim E2EE; disclose server processing |
| AI prompts and outputs | Prompts, conversations, uploaded images/documents, generated output | AI assistance | Confirm all model providers, retention, training use and sharing |
| Reports and safety data | Reports, evidence text, moderation actions, appeals, blocks | Safety, abuse prevention, appeals, audit | Confirm retention schedule and reviewer access |
| Diagnostics/security | Error logs, auth events, device/app details, service logs | Reliability, security, fraud prevention | Inspect each SDK/backend; avoid guessing collection |
| Local data | Secure auth/session storage, encrypted Journal DB/attachments on supported platforms | Offline functionality and secure session persistence | Explain local vs server data and deletion behaviour |

## Permissions visible in the source
Android declares Internet, network state, notifications, camera, microphone, audio routing, Bluetooth connection (neverForLocation), wake lock and foreground service permissions. iOS declares camera and microphone purpose strings and background modes. No Android contacts or location permission is declared in the inspected manifest. File picking uses system document picker. Verify merged manifests and final IPA entitlements before release.

## Known third-party/service processing
Supabase (Auth, database, Realtime, Storage); configured Aircob AI backend/model providers; Firebase packages; optional Cloudflare Turnstile after owner configuration; native platform and media libraries. Complete a named provider/subprocessor inventory and verify each provider's data processing terms and regions.

## Retention facts presently documented
Stories expire after 24 hours; archive may retain stories for the owner while enabled. Moderation records use the retention table in `PRIVACY_MODERATION_OPERATIONS.md`. Account deletion is server mediated and then purges local Journal data; backup expiry window and all backend table/storage cascade behaviour require production verification.

## Mandatory submission checks
- Confirm actual data collected by each enabled SDK and server-side provider.
- Confirm whether data is shared with service providers, and whether providers use it for their own purposes.
- Determine data linked to identity, tracking status, advertising use and deletion request handling.
- Confirm account creation/deletion web URLs are live, public, stable HTTPS pages.
- Confirm age rating, target audience, UGC controls, reporting/blocking, moderation staffing and response process.
- Never select “no data collected”, “not shared”, “encrypted in transit”, or “data deletion available” without confirming every applicable field against the shipped binary and backend.
