drop policy if exists "group members list visible" on public.chat_group_members;
create policy "active group members or invitee see membership" on public.chat_group_members
for select to authenticated
using (private.is_chat_group_member(group_id) or user_id=(select auth.uid()));

drop policy if exists "community member list visibility" on public.community_members;
create policy "active community members or public roster visibility" on public.community_members
for select to authenticated
using (
  user_id=(select auth.uid())
  or private.is_community_member(community_id)
  or exists(select 1 from public.communities c where c.id=community_members.community_id and c.privacy='public' and c.discoverable)
);
