create table public.e2ee_devices (
 user_id uuid not null references public.profiles(id) on delete cascade,
 device_id integer not null check(device_id between 1 and 2147483647),
 registration_id integer not null check(registration_id between 1 and 16380),
 identity_key text not null, signed_pre_key_id integer not null, signed_pre_key_public text not null,
 signed_pre_key_signature text not null, kyber_pre_key_id integer not null, kyber_pre_key_public text not null,
 kyber_pre_key_signature text not null, one_time_prekeys jsonb not null default '[]'::jsonb check(jsonb_typeof(one_time_prekeys)='array'),
 is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 primary key(user_id,device_id)
);
alter table public.e2ee_devices enable row level security;
revoke all on public.e2ee_devices from public,anon;
grant select,insert,update,delete on public.e2ee_devices to authenticated;
create policy e2ee_devices_read_own on public.e2ee_devices for select to authenticated using(user_id=(select auth.uid()));
create policy e2ee_devices_insert_own on public.e2ee_devices for insert to authenticated with check(user_id=(select auth.uid()));
create policy e2ee_devices_update_own on public.e2ee_devices for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy e2ee_devices_delete_own on public.e2ee_devices for delete to authenticated using(user_id=(select auth.uid()));

create or replace function public.connectly_claim_e2ee_bundle(p_user_id uuid,p_device_id integer)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_me uuid := (select auth.uid()); v_row public.e2ee_devices%rowtype; v_prekey jsonb;
begin
 if v_me is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if p_user_id is null or p_device_id is null or p_user_id=v_me then raise exception 'Invalid key bundle target' using errcode='22023'; end if;
 if exists(select 1 from public.user_blocks b where (b.blocker_id=v_me and b.blocked_id=p_user_id) or (b.blocker_id=p_user_id and b.blocked_id=v_me)) then raise exception 'Key bundle unavailable' using errcode='42501'; end if;
 select * into v_row from public.e2ee_devices where user_id=p_user_id and device_id=p_device_id and is_active for update;
 if not found then raise exception 'Key bundle unavailable' using errcode='P0002'; end if;
 select e.value into v_prekey from jsonb_array_elements(v_row.one_time_prekeys) e(value) limit 1;
 if v_prekey is not null then update public.e2ee_devices set one_time_prekeys=coalesce((select jsonb_agg(e.value) from jsonb_array_elements(v_row.one_time_prekeys) with ordinality e(value,ord) where e.ord>1),'[]'::jsonb),updated_at=now() where user_id=p_user_id and device_id=p_device_id; end if;
 return jsonb_build_object('user_id',v_row.user_id,'device_id',v_row.device_id,'registration_id',v_row.registration_id,'identity_key',v_row.identity_key,'signed_pre_key_id',v_row.signed_pre_key_id,'signed_pre_key_public',v_row.signed_pre_key_public,'signed_pre_key_signature',v_row.signed_pre_key_signature,'kyber_pre_key_id',v_row.kyber_pre_key_id,'kyber_pre_key_public',v_row.kyber_pre_key_public,'kyber_pre_key_signature',v_row.kyber_pre_key_signature,'one_time_prekey',v_prekey);
end; $$;
revoke all on function public.connectly_claim_e2ee_bundle(uuid,integer) from public,anon;
grant execute on function public.connectly_claim_e2ee_bundle(uuid,integer) to authenticated;

alter table public.conversations add column encryption_mode text not null default 'standard' check(encryption_mode in ('standard','signal_v1'));
alter table public.messages add column encrypted_payload text;
alter table public.messages add column encryption_version smallint;
alter table public.messages add column sender_device_id integer;
alter table public.messages add constraint messages_e2ee_envelope_check check(encryption_version is null or (encryption_version=1 and encrypted_payload is not null and char_length(encrypted_payload) between 1 and 2000000 and sender_device_id between 1 and 2147483647));
alter table public.chat_group_messages add column encrypted_payload text;
alter table public.chat_group_messages add column encryption_version smallint;
alter table public.chat_group_messages add column sender_device_id integer;
alter table public.chat_group_messages add constraint chat_group_messages_e2ee_envelope_check check(encryption_version is null or (encryption_version=1 and encrypted_payload is not null and char_length(encrypted_payload) between 1 and 2000000 and sender_device_id between 1 and 2147483647));
