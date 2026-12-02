# Connectly Account Deletion Instructions
**In-app route:** Settings → Privacy & security → Permanently delete account.

1. Sign in to the Connectly account you want to delete.
2. Open Settings and choose **Privacy & security**.
3. Select **Permanently delete account**.
4. Complete the recent MFA verification required by the app.
5. Read the confirmation and type exactly: `DELETE MY CONNECTLY ACCOUNT`.
6. Confirm. The app sends the deletion request to the Connectly account-deletion backend.
7. After the server confirms deletion, the app purges the local Journal database and encrypted attachment cache for that account and signs you out.

Deletion is irreversible. You lose access to the account and associated cloud content. Some moderation audit records, legal-hold material and backup copies may remain for limited periods as described in the Privacy Policy. Physical erasure of flash storage cannot be guaranteed.

**If you cannot sign in:** contact **[INSERT MONITORED SUPPORT EMAIL]** and include your username and the email associated with the account. Do not send passwords, MFA codes, recovery codes or identity documents through Instagram/X DMs. This external request path must be operational before launch.

**Public web deletion request URL for Google Play:** publish this document on a stable HTTPS page and enter that exact URL in Play Console. A file inside the app repository is not a publicly accessible deletion URL.
