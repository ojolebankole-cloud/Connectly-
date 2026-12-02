create index if not exists messages_conversation_cursor_idx
  on public.messages(conversation_id,created_at desc,id desc);
create index if not exists chat_group_messages_group_cursor_idx
  on public.chat_group_messages(group_id,created_at desc,id desc);
create index if not exists community_messages_channel_cursor_idx
  on public.community_messages(community_id,channel_id,created_at desc,id desc);
create index if not exists message_receipts_unread_user_idx
  on public.message_receipts(user_id,message_id) where read_at is null;

alter table public.community_messages
  add column if not exists reply_to_id uuid references public.community_messages(id) on delete set null;
create index if not exists community_messages_reply_idx
  on public.community_messages(reply_to_id) where reply_to_id is not null;

create or replace function public.connectly_unread_message_count(p_conversation_id uuid)
returns bigint language sql stable security definer set search_path=''
as $$
 select count(*)
 from public.message_receipts r
 join public.messages m on m.id=r.message_id
 where r.user_id=(select auth.uid())
   and r.read_at is null
   and m.conversation_id=p_conversation_id
   and m.sender_id<>(select auth.uid())
   and exists(select 1 from public.conversation_members cm where cm.conversation_id=p_conversation_id and cm.user_id=(select auth.uid()));
$$;
revoke all on function public.connectly_unread_message_count(uuid) from public,anon;
grant execute on function public.connectly_unread_message_count(uuid) to authenticated;

drop policy if exists "message read member" on public.messages;
create policy "message read member" on public.messages for select to authenticated
using (
 exists(select 1 from public.conversation_members cm where cm.conversation_id=messages.conversation_id and cm.user_id=(select auth.uid()))
 and not private.is_blocked_between(messages.sender_id)
);

create or replace function private.validate_connectly_message_reply()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_parent_scope uuid; v_parent_sender uuid; v_parent_deleted timestamptz;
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
   select community_id,sender_id,deleted_at into v_parent_scope,v_parent_sender,v_parent_deleted
   from public.community_messages where id=new.reply_to_id;
   if not found or v_parent_scope<>new.community_id then
     raise exception 'Reply target must belong to this community.' using errcode='23514';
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
revoke all on function private.validate_connectly_message_reply() from public,anon,authenticated;
drop trigger if exists connectly_validate_direct_reply on public.messages;
create trigger connectly_validate_direct_reply before insert or update of reply_to_id on public.messages
for each row execute function private.validate_connectly_message_reply();
drop trigger if exists connectly_validate_group_reply on public.chat_group_messages;
create trigger connectly_validate_group_reply before insert or update of reply_to_id on public.chat_group_messages
for each row execute function private.validate_connectly_message_reply();
drop trigger if exists connectly_validate_community_reply on public.community_messages;
create trigger connectly_validate_community_reply before insert or update of reply_to_id on public.community_messages
for each row execute function private.validate_connectly_message_reply();

create table if not exists public.connectly_notification_preferences(
 user_id uuid primary key references public.profiles(id) on delete cascade,
 enabled boolean not null default true,
 direct_messages boolean not null default true,
 group_messages boolean not null default true,
 community_messages boolean not null default true,
 mentions_only boolean not null default false,
 updated_at timestamptz not null default now()
);
alter table public.connectly_notification_preferences enable row level security;
revoke all on public.connectly_notification_preferences from public,anon;
grant select,insert,update on public.connectly_notification_preferences to authenticated;
drop policy if exists connectly_notification_preferences_self on public.connectly_notification_preferences;
create policy connectly_notification_preferences_self on public.connectly_notification_preferences
for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));

create table if not exists public.connectly_push_devices(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 platform text not null check(platform in ('android','ios')),
 token text not null check(char_length(token) between 32 and 4096),
 updated_at timestamptz not null default now(),
 unique(token)
);
create index if not exists connectly_push_devices_user_idx on public.connectly_push_devices(user_id,updated_at desc);
alter table public.connectly_push_devices enable row level security;
revoke all on public.connectly_push_devices from public,anon,authenticated;

create table if not exists public.connectly_message_notification_outbox(
 id uuid primary key default gen_random_uuid(),
 message_id uuid not null,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 sender_id uuid not null references public.profiles(id) on delete cascade,
 scope_type text not null check(scope_type in ('direct','group','community')),
 conversation_id uuid,
 group_id uuid,
 community_id uuid,
 channel_id uuid,
 title text not null,
 body text not null,
 payload jsonb not null default '{}'::jsonb,
 status text not null default 'pending' check(status in ('pending','processing','sent','dead')),
 attempts integer not null default 0,
 next_attempt_at timestamptz not null default now(),
 last_error text,
 created_at timestamptz not null default now(),
 delivered_at timestamptz,
 unique(message_id,recipient_id)
);
create index if not exists connectly_message_notification_pending_idx
 on public.connectly_message_notification_outbox(next_attempt_at,created_at)
 where status='pending';
alter table public.connectly_message_notification_outbox enable row level security;
revoke all on public.connectly_message_notification_outbox from public,anon,authenticated;

create or replace function private.enqueue_connectly_message_notifications()
returns trigger language plpgsql security definer set search_path=''
as $$
declare
 v_scope text; v_scope_id uuid; v_conversation uuid; v_group uuid; v_community uuid; v_channel uuid;
 v_sender uuid:=new.sender_id; v_message uuid:=new.id; v_reply uuid:=new.reply_to_id;
 v_body text:=coalesce(new.body,''); v_sender_name text; v_scope_name text;
 v_parent_sender uuid; v_rec record; v_mention boolean; v_is_reply boolean;
 v_pref public.connectly_notification_preferences%rowtype;
 v_enabled boolean; v_mentions_only boolean; v_title text; v_notice text;
begin
 if tg_table_name='messages' then
  v_scope:='direct';v_conversation:=new.conversation_id;v_scope_id:=new.conversation_id;
 elsif tg_table_name='chat_group_messages' then
  v_scope:='group';v_group:=new.group_id;v_scope_id:=new.group_id;
 else
  v_scope:='community';v_community:=new.community_id;v_channel:=new.channel_id;v_scope_id:=new.community_id;
 end if;
 select coalesce(display_name,username,'Connectly member') into v_sender_name
 from public.profiles where id=v_sender;
 if v_scope='direct' then
  v_title:=v_sender_name; v_notice:='Sent you a message';
  if v_reply is not null then select sender_id into v_parent_sender from public.messages where id=v_reply; end if;
  for v_rec in
   select cm.user_id,p.username from public.conversation_members cm join public.profiles p on p.id=cm.user_id
   where cm.conversation_id=v_conversation and cm.user_id<>v_sender
  loop
   if private.is_blocked_between(v_rec.user_id) then continue; end if;
   v_mention:=v_rec.username is not null and position('@'||lower(v_rec.username) in lower(v_body))>0;
   v_is_reply:=v_parent_sender=v_rec.user_id;
   select * into v_pref from public.connectly_notification_preferences where user_id=v_rec.user_id;
   v_enabled:=coalesce(v_pref.enabled,true) and coalesce(v_pref.direct_messages,true);
   v_mentions_only:=coalesce(v_pref.mentions_only,false);
   if v_enabled and (not v_mentions_only or v_mention or v_is_reply) then
    insert into public.connectly_message_notification_outbox(message_id,recipient_id,sender_id,scope_type,conversation_id,title,body,payload)
    values(v_message,v_rec.user_id,v_sender,v_scope,v_conversation,v_title,
      case when v_mention then 'Mentioned you' when v_is_reply then 'Replied to your message' else v_notice end,
      jsonb_build_object('type','connectly_message','scope_type','direct','conversation_id',v_conversation,'message_id',v_message))
    on conflict(message_id,recipient_id) do nothing;
   end if;
  end loop;
 elsif v_scope='group' then
  select name into v_scope_name from public.chat_groups where id=v_group;
  v_title:=coalesce(v_scope_name,'Group chat');
  if v_reply is not null then select sender_id into v_parent_sender from public.chat_group_messages where id=v_reply; end if;
  for v_rec in
   select gm.user_id,p.username from public.chat_group_members gm join public.profiles p on p.id=gm.user_id
   where gm.group_id=v_group and gm.status='active' and gm.user_id<>v_sender
  loop
   if private.is_blocked_between(v_rec.user_id) then continue; end if;
   v_mention:=v_rec.username is not null and position('@'||lower(v_rec.username) in lower(v_body))>0;
   v_is_reply:=v_parent_sender=v_rec.user_id;
   select * into v_pref from public.connectly_notification_preferences where user_id=v_rec.user_id;
   v_enabled:=coalesce(v_pref.enabled,true) and coalesce(v_pref.group_messages,true);
   v_mentions_only:=coalesce(v_pref.mentions_only,false);
   if v_enabled and (not v_mentions_only or v_mention or v_is_reply) then
    insert into public.connectly_message_notification_outbox(message_id,recipient_id,sender_id,scope_type,group_id,title,body,payload)
    values(v_message,v_rec.user_id,v_sender,v_scope,v_group,v_title,
      case when v_mention then v_sender_name||' mentioned you' when v_is_reply then v_sender_name||' replied to you' else v_sender_name||' sent a message' end,
      jsonb_build_object('type','connectly_message','scope_type','group','group_id',v_group,'message_id',v_message))
    on conflict(message_id,recipient_id) do nothing;
   end if;
  end loop;
 else
  select coalesce(name,'Community') into v_scope_name from public.communities where id=v_community;
  select sender_id into v_parent_sender from public.community_messages where id=v_reply;
  v_title:=coalesce(v_scope_name,'Community');
  for v_rec in
   select cm.user_id,p.username from public.community_members cm join public.profiles p on p.id=cm.user_id
   where cm.community_id=v_community and cm.status='active' and cm.user_id<>v_sender
  loop
   if private.is_blocked_between(v_rec.user_id) then continue; end if;
   v_mention:=v_rec.username is not null and position('@'||lower(v_rec.username) in lower(v_body))>0;
   v_is_reply:=v_parent_sender=v_rec.user_id;
   select * into v_pref from public.connectly_notification_preferences where user_id=v_rec.user_id;
   v_enabled:=coalesce(v_pref.enabled,true) and coalesce(v_pref.community_messages,true);
   v_mentions_only:=coalesce(v_pref.mentions_only,false);
   if v_enabled and (not v_mentions_only or v_mention or v_is_reply) then
    insert into public.connectly_message_notification_outbox(message_id,recipient_id,sender_id,scope_type,community_id,channel_id,title,body,payload)
    values(v_message,v_rec.user_id,v_sender,v_scope,v_community,v_channel,v_title,
      case when v_mention then v_sender_name||' mentioned you' when v_is_reply then v_sender_name||' replied to you' else v_sender_name||' posted in a channel' end,
      jsonb_build_object('type','connectly_message','scope_type','community','community_id',v_community,'channel_id',v_channel,'message_id',v_message))
    on conflict(message_id,recipient_id) do nothing;
   end if;
  end loop;
 end if;
 return new;
end; $$;
revoke all on function private.enqueue_connectly_message_notifications() from public,anon,authenticated;
drop trigger if exists connectly_notify_direct_message on public.messages;
create trigger connectly_notify_direct_message after insert on public.messages
for each row when (new.deleted_at is null) execute function private.enqueue_connectly_message_notifications();
drop trigger if exists connectly_notify_group_message on public.chat_group_messages;
create trigger connectly_notify_group_message after insert on public.chat_group_messages
for each row when (new.deleted_at is null) execute function private.enqueue_connectly_message_notifications();
drop trigger if exists connectly_notify_community_message on public.community_messages;
create trigger connectly_notify_community_message after insert on public.community_messages
for each row when (new.deleted_at is null) execute function private.enqueue_connectly_message_notifications();

create or replace function public.connectly_claim_message_notification_batch(p_limit integer default 100)
returns setof public.connectly_message_notification_outbox
language plpgsql security definer set search_path=''
as $$
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
 return query
 with candidates as (
  select id from public.connectly_message_notification_outbox
  where status='pending' and next_attempt_at<=now() and attempts<8
  order by created_at for update skip locked limit greatest(1,least(p_limit,200))
 )
 update public.connectly_message_notification_outbox o
 set status='processing',attempts=attempts+1
 from candidates c where o.id=c.id
 returning o.*;
end; $$;
revoke all on function public.connectly_claim_message_notification_batch(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_message_notification_batch(integer) to service_role;

create or replace function public.connectly_finish_message_notification(p_id uuid,p_success boolean,p_error text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
 update public.connectly_message_notification_outbox
 set status=case when p_success then 'sent' when attempts>=8 then 'dead' else 'pending' end,
     delivered_at=case when p_success then now() else null end,
     last_error=case when p_success then null else left(coalesce(p_error,'Delivery failed'),1000) end,
     next_attempt_at=now()+make_interval(mins=>least(360,power(2,least(attempts,8))::integer))
 where id=p_id and status='processing';
end; $$;
revoke all on function public.connectly_finish_message_notification(uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.connectly_finish_message_notification(uuid,boolean,text) to service_role;
