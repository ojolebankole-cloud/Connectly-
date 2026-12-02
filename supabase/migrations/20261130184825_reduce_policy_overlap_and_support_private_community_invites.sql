
-- Consolidate overlapping RLS policies and support explicit private-community invitations.
alter table public.community_members drop constraint if exists community_members_status_check;
alter table public.community_members add constraint community_members_status_check check(status in ('pending','invited','active','banned','left'));

create or replace function private.can_view_community(p_community_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.communities c where c.id=p_community_id and (c.privacy='public' or exists(select 1 from public.community_members m where m.community_id=c.id and m.user_id=(select auth.uid()) and m.status in ('active','pending','invited')))) $$;

drop policy if exists "users accept own group invite" on public.chat_group_members;
drop policy if exists "group admins manage members" on public.chat_group_members;
create policy "group membership update own invite or admin" on public.chat_group_members
for update to authenticated
using ((user_id=(select auth.uid()) and status='invited') or (private.is_chat_group_admin(group_id) and role<>'owner'))
with check ((user_id=(select auth.uid()) and status='active' and role='member') or (private.is_chat_group_admin(group_id) and role<>'owner'));

drop policy if exists "sender edits own group messages" on public.chat_group_messages;
drop policy if exists "group admins moderate messages" on public.chat_group_messages;
create policy "group sender or admin updates messages" on public.chat_group_messages
for update to authenticated
using ((sender_id=(select auth.uid()) and deleted_at is null and private.is_chat_group_member(group_id)) or private.is_chat_group_admin(group_id))
with check ((sender_id=(select auth.uid()) and private.is_chat_group_member(group_id)) or private.is_chat_group_admin(group_id));

drop policy if exists "users join or request public community" on public.community_members;
drop policy if exists "community moderators invite members" on public.community_members;
create policy "users join or moderators invite community members" on public.community_members
for insert to authenticated
with check (
  (user_id=(select auth.uid()) and role='member' and private.can_request_community_join(community_id,status))
  or
  (user_id<>(select auth.uid()) and private.is_community_moderator(community_id) and role='member' and status='invited' and invited_by=(select auth.uid()))
);

drop policy if exists "community moderators manage members" on public.community_members;
create policy "community moderators or invitee update membership" on public.community_members
for update to authenticated
using ((user_id=(select auth.uid()) and status='invited') or (private.is_community_moderator(community_id) and role<>'owner'))
with check ((user_id=(select auth.uid()) and status='active' and role='member') or (private.is_community_moderator(community_id) and role<>'owner'));

drop policy if exists "community members leave" on public.community_members;
drop policy if exists "community moderators remove members" on public.community_members;
create policy "community members leave or moderators remove" on public.community_members
for delete to authenticated
using ((user_id=(select auth.uid()) and role<>'owner') or (private.is_community_moderator(community_id) and role<>'owner'));

drop policy if exists "authors edit own community messages" on public.community_messages;
drop policy if exists "community moderators manage messages" on public.community_messages;
create policy "community authors or moderators update messages" on public.community_messages
for update to authenticated
using ((sender_id=(select auth.uid()) and private.is_community_member(community_id) and deleted_at is null) or private.is_community_moderator(community_id))
with check ((sender_id=(select auth.uid()) and private.is_community_member(community_id)) or private.is_community_moderator(community_id));

drop policy if exists "members update own group reactions" on public.chat_group_message_reactions;
create policy "members update own group reactions" on public.chat_group_message_reactions
for update to authenticated
using (user_id=(select auth.uid()) and exists(select 1 from public.chat_group_messages m where m.id=message_id and private.is_chat_group_member(m.group_id)))
with check (user_id=(select auth.uid()) and exists(select 1 from public.chat_group_messages m where m.id=message_id and private.is_chat_group_member(m.group_id)));
