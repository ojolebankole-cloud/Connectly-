CONNECTLY AIRCOB AI — APP INTEGRATION

Aircob AI is Connectly's single assistant identity backed by specialist provider integrations. The dedicated screen supports text conversation, image understanding, document extraction, audio transcription, voice conversation and speech playback.

Configuration
- Supply the deployed Worker URL through --dart-define=AIRCOB_API_URL=https://<worker>.workers.dev.
- Provider credentials remain in Cloudflare Worker secrets. Never add them to Flutter.
- The app checks the authenticated Worker health endpoint and explains when no configured AI route is available.

Conversation experience
- Conversations can be created, opened, renamed and deleted.
- History and messages are fetched with the current Supabase access token. No cross-account local conversation cache is used.
- Account changes clear the active view and reload history for the new identity.
- Provider and model metadata is displayed on completed answers; the app gives a clear notice when a fallback route was used. Fallback metadata is persisted with the assistant message.
- Text chat uses `POST /v1/chat/stream` and parses `meta`, `delta` and `done` Server-Sent Events. The updated Worker progressively emits the completed provider answer in `delta` events after inference completes; this improves response presentation but is not upstream provider-token streaming. Cloudflare Workers AI is used for lightweight/classification work and as a final text fallback. If an older Worker is still deployed, the app falls back to the existing JSON endpoint and progressively displays that completed answer. Text chat retries carry a request ID so an already-saved response is replayed instead of duplicated.

Privacy and consent
- The private-chat entry point requests consent. The Aircob screen then shows the exact excerpt and asks for a one-time confirmation before issuing a short-lived context grant.
- Only the selected excerpt is passed with the next request. The grant is revoked after the request and expires automatically if revocation cannot be reached.
- Image, document and audio uploads each require an explicit share confirmation describing provider processing.
- Uploads are limited to the backend's configured 12,000,000-byte request limit.
- No private conversation is silently fetched by the Worker.

Voice and media
- Recording can be sent, or discarded locally before upload.
- Audio transcription is presented separately from the AI answer.
- Speech playback has play/pause, seek, stop and speed controls.
- Generated temporary audio files are removed when replaced, when the screen is disposed, and on account change.

Backend dependency
- Deploy the separate Connectly AI Core Worker and apply all backend migrations in timestamp order, including the app-contract migrations for composite ownership, fallback metadata and request idempotency.
- The Worker must expose `PATCH /v1/conversations/:id` for rename and `POST /v1/chat/stream` for SSE response delivery.
- Health must return `chatAvailable` and a provider-availability map; conversation history must include `fallback_used` and `client_request_id`.
- Keep the app and AI Worker as separate source bundles and deploy them independently.
- `aircob_ai_service.dart` uses the current signed-in Supabase access token and maps service, authorization, rate-limit and upload errors into user-facing messages.
