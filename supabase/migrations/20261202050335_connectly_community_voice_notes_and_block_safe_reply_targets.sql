alter table public.community_messages drop constraint if exists community_messages_message_type_check;
alter table public.community_messages add constraint community_messages_message_type_check
 check(message_type = any(array['text','image','video','audio','voice_note','document','file','announcement']::text[]));

create or replace function private.validate_connectly_message_reply()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_parent_scope uuid; v_parent_channel uuid; v_parent_sender uuid; v_parent_deleted timestamptz;
begin
 if new.reply_to_id is null then return new; end if;
 if tg_table_name='messages' then
   select conversation_id,sender_id,deleted_at into v_parent_scope,v_parent_sender,v_parent_deleted
   from public.messages where id=new.reply_to_id;
   if not found or v_parent_scope<>new.conversation_id then
     raise exception 'Reply target must belong to this conversation.' using errcode='23514';
   end if;
 elsif tg_table_name='chat_group_messages' then
   select group_id,sender_id,deleted_at into v_parent_scope,v_parent_sender,v_parent_deleted
   from public.chat_group_messages where id=new.reply_to_id;
   if not found or v_parent_scope<>new.group_id then
     raise exception 'Reply target must belong to this group.' using errcode='23514';
   end if;
 elsif tg_table_name='community_messages' then
   select community_id,channel_id,sender_id,deleted_at into v_parent_scope,v_parent_channel,v_parent_sender,v_parent_deleted
   from public.community_messages where id=new.reply_to_id;
   if not found or v_parent_scope<>new.community_id or v_parent_channel<>new.channel_id then
     raise exception 'Reply target must belong to this channel.' using errcode='23514';
   end if;
 end if;
 if v_parent_deleted is not null then
   raise exception 'You cannot reply to a removed message.' using errcode='23514';
 end if;
 if private.is_blocked_between(v_parent_sender) then
   raise exception 'You cannot reply to a message from a blocked member.' using errcode='42501';
 end if;
 return new;
end; $$;
