# Milestone 8 — Private Messaging

## Implemented in source
- One-to-one conversation creation and conversation list, with archived and pinned views/settings.
- Persisted direct messages, reply references, forwarding references, sender editing and soft deletion.
- Message reactions, built-in emoji sticker pack, in-conversation search.
- Realtime Postgres message change subscription and private-channel typing broadcasts.
- Delivered/read receipt records, automatic recipient receipt rows, and read-state updates when the chat is opened.
- Device-local pending text queue with retry on the next chat session.
- Participant-only RLS, block-aware conversation creation and send checks; private Realtime channel policies.
- Responsive Messages destination and dedicated conversation screen.

## Supabase migrations applied to Connectly
- `20261130182921_create_connectly_private_messaging`
- `20261130182934_add_messaging_stickers_and_realtime_authorization`
- `20261130183054_add_secure_direct_conversation_creator`
- `20261130183220_harden_direct_conversation_creation_as_invoker`
- `20261130183232_harden_messaging_update_row_security`
- `20261130183237_simplify_member_update_authorization`
- `20261130183330_enable_realtime_message_reactions`
- `20261130185723_fix_direct_conversation_canonical_order`

The Milestone 8 base migration file in the incoming ZIP had accidentally contained a copy of the Flutter messaging screen instead of SQL. It has been reconstructed as the proper historical schema migration in this project archive. The additional canonical-order migration fixes direct-chat creation for either participant ordering while retaining invoker permissions and block checks.

## Important acceptance gaps
- The app has not been compiled or tested with Flutter/Dart because the authoring environment has no Flutter SDK. Android, iOS, Windows and macOS builds remain pending in GitHub Actions.
- No two-account end-to-end test has been run. Real-time delivery, receipts, RLS and block behavior need validation with two authenticated accounts.
- Typing broadcasts and conversation-scoped online presence are wired. Online is scoped to the active chat, not a global last-seen service.
- Offline handling queues text and retries when a conversation is opened. The queue is stored using platform secure storage; legacy SharedPreferences queue entries are migrated on first access.
- Message forwarding includes a destination-conversation picker.
- Search is per-conversation, capped at 50 matches.
- Stickers are built-in emoji stickers, not uploaded animated/image sticker packs.
- No end-to-end encrypted message payload protocol, push notification delivery, attachments/voice notes, group chats, message expiry, or account-level multi-device cryptographic key management.
- The Supabase Free plan has service quotas and is not a production availability guarantee.

## Security notes
- Conversation data is protected by RLS and authenticated grants.
- Direct conversation creation is performed by a narrowly scoped RPC that checks `auth.uid()`, self-messaging and block relationships.
- Realtime typing channels are private and participant-authorized.
- Messaging is server-mediated, not end-to-end encrypted. HTTPS/WSS transport, authenticated access, and conversation-member RLS protect it; the server can process message content.
