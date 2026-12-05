# Connectly 2.1.0 — Store, Legal and Release Handoff
Developer: Koledev  
Version: 2.1.0+210  
Application ID / Bundle ID: com.connectly.app

This update adds a store/legal package and in-app legal document access. Read `docs/legal/RELEASE_READINESS_CHECKLIST.md` before attempting a production submission.

## Main deliverables
- `docs/legal/PRIVACY_POLICY.md`
- `docs/legal/TERMS_OF_SERVICE.md`
- `docs/legal/COMMUNITY_GUIDELINES.md`
- `docs/legal/MODERATION_AND_REPORTING_POLICY.md`
- `docs/legal/ACCOUNT_DELETION.md`
- `docs/legal/DATA_COLLECTION_DISCLOSURES.md`
- `docs/legal/STORE_LISTING_COPY.md`
- `docs/legal/SUPPORT_CONTACTS.md`
- `docs/legal/THIRD_PARTY_LICENSE_AUDIT.md`
- `docs/legal/RELEASE_READINESS_CHECKLIST.md`
- `store/legal-site/` — static HTTPS legal-site draft to publish after replacing placeholders.
- `assets/brand/connectly_store_feature_graphic.png` — 1024×500 feature graphic draft.
- `assets/brand/connectly_social_promo.png` — 1080×1080 social promotional artwork.
- `lib/features/legal/presentation/legal_document_page.dart` and router/privacy-settings updates — in-app access to legal information.
- `pubspec.yaml` — version bumped to `2.1.0+210`.

## Important boundaries
- The policies are product-specific and based on the supplied source bundle, but they are not legal advice. Operator identity, jurisdiction, address, support/privacy email, public appeal channel, data regions and processor details were not present in the source. Bracketed fields must be completed and reviewed by qualified counsel.
- The public legal site is a deployable draft, not a hosted URL. No live domain was supplied.
- The promotional graphics are supplied. App screenshots were not fabricated: capture them from a real 2.1.0 release build after final UI acceptance.
- The current launcher icon remains a placeholder pending the approved final logo/icon asset.
- Production signing credentials and Apple/Google account access were not supplied. Existing CI release workflows build signed artifacts only after real secrets are configured; they do not upload/publish to stores.
- `pubspec.lock` and the generated dependency license index are present. Native FFmpegKit component notice/source/relinking audit remains a public-distribution blocker; the pinned 2.5.8 documentation does not document an Android native notice bundle.
- Flutter/Dart SDKs and platform toolchains are unavailable in this environment, so analyzer, tests, AAB/APK and IPA builds were not run.

No signing keys, passwords, store credentials, fabricated contact details or hosted URLs have been added.
