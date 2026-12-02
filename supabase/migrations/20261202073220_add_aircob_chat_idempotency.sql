-- Give each client-originated chat turn an idempotency key. User and
-- assistant rows share the same key but remain unique by role.
alter table public.ai_messages
  add column if not exists client_request_id uuid;

create unique index if not exists ai_messages_user_client_request_role_uidx
  on public.ai_messages (user_id, client_request_id, role)
  where client_request_id is not null;
