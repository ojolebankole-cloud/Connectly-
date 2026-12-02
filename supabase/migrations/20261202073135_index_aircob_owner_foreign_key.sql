-- The composite foreign key is ordered (conversation_id, user_id), so its
-- supporting index must use the same leading column order.
drop index if exists public.ai_messages_owner_conversation_created_idx;
create index if not exists ai_messages_conversation_owner_created_idx
  on public.ai_messages (conversation_id, user_id, created_at);
