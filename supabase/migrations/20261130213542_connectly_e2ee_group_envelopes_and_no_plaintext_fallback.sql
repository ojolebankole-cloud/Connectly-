alter table public.chat_groups add column encryption_mode text not null default 'standard' check(encryption_mode in ('standard','signal_v1'));
create table public.e2ee_group_key_envelopes (
 group_id uuid not null references public.chat_groups(id) on delete cascade, epoch bigint not null check(epoch>0),
 sender_user_id uuid not null references public.profiles(id) on delete cascade, sender_device_id integer not null check(sender_device_id between 1 and 2147483647),
 recipient_user_id uuid not null references public.profiles(id) on delete cascade, recipient_device_id integer not null check(recipient_device_id between 1 and 2147483647),
 encrypted_sender_key text not null check(char_length(encrypted_sender_key) between 1 and 200000), created_at timestamptz not null default now(),
 primary key(group_id,epoch,sender_user_id,sender_device_id,recipient_user_id,recipient_device_id),
 check(sender_user_id<>recipient_user_id or sender_device_id<>recipient_device_id)
);
create index e2ee_group_key_envelopes_recipient_idx on public.e2ee_group_key_envelopes(recipient_user_id,recipient_device_id,created_at desc);
alter table public.e2ee_group_key_envelopes enable row level security;
revoke all on public.e2ee_group_key_envelopes from public,anon;
grant select,insert,delete on public.e2ee_group_key_envelopes to authenticated;
create policy e2ee_group_envelopes_read_recipient on public.e2ee_group_key_envelopes for select to authenticated using(recipient_user_id=(select auth.uid()) and exists(select 1 from public.chat_group_members gm where gm.group_id=e2ee_group_key_envelopes.group_id and gm.user_id=(select auth.uid()) and gm.status='active'));
create policy e2ee_group_envelopes_insert_sender on public.e2ee_group_key_envelopes for insert to authenticated with check(sender_user_id=(select auth.uid()) and exists(select 1 from public.chat_group_members gm where gm.group_id=e2ee_group_key_envelopes.group_id and gm.user_id=(select auth.uid()) and gm.status='active') and exists(select 1 from public.chat_group_members gm where gm.group_id=e2ee_group_key_envelopes.group_id and gm.user_id=e2ee_group_key_envelopes.recipient_user_id and gm.status='active'));
create policy e2ee_group_envelopes_delete_sender on public.e2ee_group_key_envelopes for delete to authenticated using(sender_user_id=(select auth.uid()));

create or replace function private.enforce_direct_message_encryption_mode() returns trigger language plpgsql security definer set search_path=''
as $$ declare v_mode text; begin select encryption_mode into v_mode from public.conversations where id=new.conversation_id; if v_mode='signal_v1' and (new.encryption_version is distinct from 1 or new.encrypted_payload is null or new.sender_device_id is null) then raise exception 'This conversation requires a Signal Protocol encrypted message. Plaintext fallback is disabled.' using errcode='42501'; end if; return new; end; $$;
revoke all on function private.enforce_direct_message_encryption_mode() from public,anon,authenticated;
create trigger connectly_require_e2ee_direct_message before insert or update on public.messages for each row execute function private.enforce_direct_message_encryption_mode();
create or replace function private.enforce_group_message_encryption_mode() returns trigger language plpgsql security definer set search_path=''
as $$ declare v_mode text; begin select encryption_mode into v_mode from public.chat_groups where id=new.group_id; if v_mode='signal_v1' and (new.encryption_version is distinct from 1 or new.encrypted_payload is null or new.sender_device_id is null) then raise exception 'This group requires a Signal Protocol encrypted message. Plaintext fallback is disabled.' using errcode='42501'; end if; return new; end; $$;
revoke all on function private.enforce_group_message_encryption_mode() from public,anon,authenticated;
create trigger connectly_require_e2ee_group_message before insert or update on public.chat_group_messages for each row execute function private.enforce_group_message_encryption_mode();
