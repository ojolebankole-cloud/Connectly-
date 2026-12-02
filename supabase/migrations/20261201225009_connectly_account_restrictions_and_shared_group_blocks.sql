create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

create or replace function private.is_account_restricted(p_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.account_restrictions r where r.user_id=p_user_id and r.starts_at<=now() and (r.restriction_type='banned' or r.expires_at>now())); $$;
revoke all on function private.is_account_restricted(uuid) from public,anon,authenticated;
create or replace function private.current_account_is_restricted()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce(private.is_account_restricted((select auth.uid())),false); $$;
revoke all on function private.current_account_is_restricted() from public,anon;
grant execute on function private.current_account_is_restricted() to authenticated,service_role;

do $$ declare t record; begin
 for t in select schemaname,tablename from pg_tables where schemaname='public' and rowsecurity=true loop
  execute format('drop policy if exists connectly_active_account_required on %I.%I',t.schemaname,t.tablename);
  execute format('create policy connectly_active_account_required on %I.%I as restrictive for all to authenticated using (not private.current_account_is_restricted()) with check (not private.current_account_is_restricted())',t.schemaname,t.tablename);
 end loop;
end $$;
drop policy if exists connectly_active_account_required on storage.objects;
create policy connectly_active_account_required on storage.objects as restrictive for all to authenticated
using (not private.current_account_is_restricted()) with check (not private.current_account_is_restricted());

drop policy if exists "group messages visible to active members" on public.chat_group_messages;
create policy "group messages visible to active members" on public.chat_group_messages for select to authenticated
using(private.is_chat_group_member(group_id) and not private.is_blocked_between(sender_id));
drop policy if exists "community messages visible to members" on public.community_messages;
create policy "community messages visible to members" on public.community_messages for select to authenticated
using(private.is_community_member(community_id) and exists(select 1 from public.community_channels c where c.id=community_messages.channel_id and c.community_id=community_messages.community_id) and not private.is_blocked_between(sender_id));
drop policy if exists "group admins or permitted members invite" on public.chat_group_members;
create policy "group admins or permitted members invite" on public.chat_group_members for insert to authenticated
with check(user_id<>(select auth.uid()) and role='member' and status='invited' and invited_by=(select auth.uid()) and not private.is_blocked_between(user_id) and (private.is_chat_group_admin(group_id) or (private.is_chat_group_member(group_id) and exists(select 1 from public.chat_groups g where g.id=group_id and g.members_can_add))));
drop policy if exists "users join or moderators invite community members" on public.community_members;
create policy "users join or moderators invite community members" on public.community_members for insert to authenticated
with check(((user_id=(select auth.uid()) and role='member' and private.can_request_community_join(community_id,status)) or (user_id<>(select auth.uid()) and private.is_community_moderator(community_id) and role='member' and status='invited' and invited_by=(select auth.uid()) and not private.is_blocked_between(user_id))));

drop policy if exists "group members read group media" on storage.objects;
create policy "group members read group media" on storage.objects for select to authenticated
using(bucket_id='group-media' and private.is_chat_group_member(((storage.foldername(name))[1])::uuid) and not private.is_blocked_between(((storage.foldername(name))[2])::uuid));
drop policy if exists "community members read community media" on storage.objects;
create policy "community members read community media" on storage.objects for select to authenticated
using(bucket_id='community-media' and private.is_community_member(((storage.foldername(name))[1])::uuid) and not private.is_blocked_between(((storage.foldername(name))[2])::uuid));
drop policy if exists "connectly media members read" on storage.objects;
create policy "connectly media members read" on storage.objects for select to authenticated using(bucket_id='connectly-media' and (
 ((storage.foldername(name))[1]='conversation' and exists(select 1 from public.conversation_members m where m.conversation_id=((storage.foldername(name))[2])::uuid and m.user_id=(select auth.uid())) and not private.is_blocked_between(((storage.foldername(name))[3])::uuid))
 or ((storage.foldername(name))[1]='group' and private.is_chat_group_member(((storage.foldername(name))[2])::uuid) and not private.is_blocked_between(((storage.foldername(name))[3])::uuid))
 or ((storage.foldername(name))[1]='community' and private.is_community_member(((storage.foldername(name))[2])::uuid) and not private.is_blocked_between(((storage.foldername(name))[3])::uuid))
));
