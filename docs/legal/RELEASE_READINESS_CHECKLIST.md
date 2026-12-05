# Connectly 2.1.0 — Store and Legal Release Gate
**Developer:** Koledev | **Package IDs:** `com.connectly.app` (Android/iOS) | **Version:** `2.1.0+210`

## Completed in this source update
- Set Flutter marketing version to 2.1.0 and build number to 210.
- Added Privacy Policy, Terms of Service, Community Guidelines, Moderation/Reporting/Appeals Policy, Account Deletion instructions, Data Collection Disclosure worksheet, Support Contact setup and store listing copy.
- Added in-app legal document pages and Privacy & security links.
- Updated in-app open-source license version display to 2.1.0.
- Added editable feature graphic artwork (SVG and 1024×500 PNG).
- Added third-party licence release audit based on declared dependencies.

## Hard blockers — do not publish until complete
1. Replace all `[INSERT]`, `[CONFIRM]`, `[LEGAL OPERATOR]` and similar fields in `docs/legal/` with verified legal operator identity, jurisdiction, postal address, monitored support/privacy email, public appeal intake and data-region details. Obtain legal review.
2. Publish privacy policy, terms and account deletion instructions at stable public HTTPS URLs. Enter the privacy URL and account deletion URL in Google Play Console; use the privacy URL in App Store Connect.
3. Set up and test support, privacy and external appeal inboxes. Social handles are supplementary only.
4. Confirm production AI subprocessors, Firebase project/notification state, analytics/diagnostics SDK collection, service regions, backup retention and data-sharing terms. Reconcile disclosures with actual backend/dashboard settings.
5. Complete Google Play Data safety and Apple App Privacy answers from actual production flows. Confirm target audience/age rating and UGC safety declarations.
6. Provision and test owner/moderator team. Confirm a signed-out banned user can reach the public appeal channel.
7. Configure Turnstile in Cloudflare and Supabase Auth if intended; test success/failure/expiry/replay. Review IP rate limits. Leaked-password protection is currently disabled due plan constraints; disclose/accept risk rather than claim enabled.
8. `pubspec.lock` and the generated package license inventory are present. Complete the exact FFmpegKit native component notice/source/relinking audit (the pinned 2.5.8 Android/iOS/macOS/Linux documentation does not document native notice bundles); audit native WebRTC/SQLCipher/Firebase notices.
9. Supply the approved Connectly logo/app icon. The current icon SVG remains explicitly a temporary placeholder; Android adaptive/legacy icons and iOS AppIcon are not production-ready.
10. Create signed artifacts using real Android upload keystore and Apple Distribution certificate/profile. Configure GitHub Actions secrets described in `docs/APP_STORE_SIGNING.md`. No signing secrets are included in this archive.
11. Run Flutter format/analyze/tests, Android AAB/APK build and signature verification, iOS archive/IPA validation, privacy manifest review, and physical-device acceptance testing.
12. Upload builds to internal/closed testing, complete reviewer credentials/demo flow, verify account deletion and reporting, then submit staged release.

## Store screenshots and promotional assets
- `assets/brand/connectly_store_feature_graphic.png` is a 1024×500 promotional feature graphic draft. Confirm current console requirements and final brand icon before upload.
- `docs/legal/STORE_LISTING_COPY.md` contains copy and nine screenshot storyboard concepts.
- No screenshots are fabricated. Capture screenshots from the actual release build on supported devices, using test accounts and non-personal demo content. Remove debug overlays, private data and placeholder/error states. Export each store-required device size.

## Build version
`pubspec.yaml`: `version: 2.1.0+210`. Flutter derives Android `versionName`/`versionCode` and iOS marketing/build versions from this value. Increment the build number for each new store submission.
