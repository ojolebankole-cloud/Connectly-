CONNECTLY — AIRCOB AI APP INTEGRATION STATUS

Implemented in this update
- Refined responsive Aircob conversation interface with accessible labels, keyboard-safe composer and responsive message width.
- Conversation history supports open, rename and delete.
- Active conversation and history state reset when the signed-in Supabase account changes.
- SSE progressive response delivery through the Worker `/v1/chat/stream` contract. In this backend update, provider inference completes before the answer is emitted in `delta` events; true upstream provider-token streaming remains a future enhancement. Cloudflare Workers AI provides lightweight/classification inference and final text fallback and compatibility fallback to the previous JSON endpoint. Cancel/stop controls, clearer waiting/error/rate-limit/unavailable states and idempotent text-turn retries.
- Provider/model metadata and explicit backup-route feedback.
- Image preview and file details before upload, file-size checks, explicit per-upload consent and cancellable requests.
- Voice recording can be reviewed, sent or discarded; audio-file uploads remain supported.
- Transcription is rendered as a distinct message.
- Speech playback supports play, pause, seek, stop and playback speed.
- Exact private chat excerpt is previewed and confirmed for one-time sharing inside Aircob; the short-lived grant is revoked after use.
- Backend health check explains when the Worker or all configured AI routes are unavailable.

Backend changes
- Rename endpoint: PATCH /v1/conversations/:id.
- Conversation message history verifies ownership before returning messages.
- Successful responses report provider, model and fallback use.
- Added a composite database constraint requiring each AI message's user_id to match its conversation owner.

Known scope and validation
- Groq, Gemini and OpenRouter chat responses stream provider token deltas over SSE. Cloudflare Workers AI fallback/lightweight requests are buffered by the Workers AI binding before chunked delivery. The current Worker buffers provider inference before sending SSE deltas, so this partial-token fallback limitation does not apply to its present implementation. True upstream token streaming remains a later enhancement.
- Flutter/Dart SDK is not available in the authoring environment. Run pub get, format, analyze, tests and native builds in CI before release.
- Live microphone, speech, image/document provider processing, cancellation under poor connectivity and two-account isolation require staging/device acceptance tests.

Backend contract alignment (Connectly 2.1.0)
- Worker must implement PATCH conversation rename and POST `/v1/chat/stream`.
- Chat request IDs are persisted on user and assistant rows and replayed on retry.
- Assistant messages persist `fallback_used`; history returns it with `client_request_id`.
- Health reports actual provider configuration and `chatAvailable`.
- The standalone AI Worker is maintained and deployed as a separate project/archive from the Flutter app.
