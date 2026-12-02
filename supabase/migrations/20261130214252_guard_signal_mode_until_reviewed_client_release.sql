create or replace function private.guard_e2ee_mode_activation()
returns trigger language plpgsql security definer set search_path=''
as $$ declare v_user uuid := (select auth.uid()); begin
 if new.encryption_mode is distinct from old.encryption_mode and v_user is not null and not private.is_platform_moderator() then
  raise exception 'End-to-end encryption is not enabled in this client release. Mode changes are restricted until the reviewed protocol client is shipped.' using errcode='42501';
 end if;
 return new;
end; $$;
revoke all on function private.guard_e2ee_mode_activation() from public,anon,authenticated;
create trigger connectly_guard_direct_e2ee_activation before update of encryption_mode on public.conversations for each row execute function private.guard_e2ee_mode_activation();
create trigger connectly_guard_group_e2ee_activation before update of encryption_mode on public.chat_groups for each row execute function private.guard_e2ee_mode_activation();
drop policy e2ee_group_envelopes_insert_sender on public.e2ee_group_key_envelopes;
create policy e2ee_group_envelopes_insert_sender on public.e2ee_group_key_envelopes for insert to authenticated with check(sender_user_id=(select auth.uid()) and exists(select 1 from public.chat_groups g where g.id=e2ee_group_key_envelopes.group_id and g.encryption_mode='signal_v1') and exists(select 1 from public.chat_group_members gm where gm.group_id=e2ee_group_key_envelopes.group_id and gm.user_id=(select auth.uid()) and gm.status='active') and exists(select 1 from public.chat_group_members gm where gm.group_id=e2ee_group_key_envelopes.group_id and gm.user_id=e2ee_group_key_envelopes.recipient_user_id and gm.status='active'));
