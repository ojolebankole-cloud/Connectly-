# Aircob AI — Flutter Integration Status

- Dedicated Aircob AI assistant with responsive conversation interface.
- Conversation history: open, rename and delete.
- History state is scoped to the current authenticated account; account changes clear the active view.
- Text chat, image understanding, supported document upload, audio transcription, voice conversation and text-to-speech.
- SSE token streaming for Groq, Gemini and OpenRouter, progressive delivery for buffered Cloudflare Workers AI fallback/lightweight tasks, request cancellation and clearer loading/error/unavailable states.
- Provider/model metadata and persisted backup-route feedback; chat retries use idempotency keys.
- Per-provider budget controls backed by user-specific backend settings.
- Explicit upload consent and exact private-chat excerpt confirmation before a one-time, revocable context grant.
- Recording can be discarded locally before upload; transcription is displayed separately.
- Speech playback controls include pause/resume, seek, stop and speed.
- API URL is supplied through AIRCOB_API_URL; provider secrets remain server-side.

Validation still required: Flutter formatting/analyzer/tests and Android, iOS, Windows and macOS builds. End-to-end tests require a deployed Worker, configured provider credentials, Supabase migrations and two authenticated app sessions.
