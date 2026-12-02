create unique index if not exists messages_sender_client_nonce_uidx
 on public.messages(sender_id,client_nonce);
create index if not exists messages_conversation_unread_idx
 on public.messages(conversation_id,created_at,sender_id);

create or replace function public.connectly_unread_message_count(p_conversation_id uuid)
returns bigint language sql stable security definer set search_path=''
as $$
 select count(*)
 from public.messages m
 join public.conversation_members cm on cm.conversation_id=m.conversation_id and cm.user_id=(select auth.uid())
 where m.conversation_id=p_conversation_id
   and m.sender_id<>(select auth.uid())
   and m.created_at>coalesce(cm.last_read_at,'epoch'::timestamptz)
   and not private.is_blocked_between(m.sender_id);
$$;
