-- Persist whether a response used a backup provider so the UI can explain
-- fallback routing even after a conversation is reopened.
alter table public.ai_messages
  add column if not exists fallback_used boolean not null default false;
