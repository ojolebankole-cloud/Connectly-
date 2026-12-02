-- Strengthen Aircob conversation isolation at the database boundary.
-- Every AI message must belong to the same account that owns its conversation.
create unique index if not exists ai_conversations_id_user_unique_idx
  on public.ai_conversations (id, user_id);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.ai_messages'::regclass
      and conname = 'ai_messages_conversation_owner_fkey'
  ) then
    alter table public.ai_messages
      add constraint ai_messages_conversation_owner_fkey
      foreign key (conversation_id, user_id)
      references public.ai_conversations (id, user_id)
      on delete cascade
      not valid;
  end if;
end $$;

alter table public.ai_messages
  validate constraint ai_messages_conversation_owner_fkey;

-- The existing owner RLS policies remain in force. This index supports
-- account-scoped conversation history and message lookups.
create index if not exists ai_messages_owner_conversation_created_idx
  on public.ai_messages (user_id, conversation_id, created_at);
