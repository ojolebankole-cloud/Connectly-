-- Fix direct conversation creation for either participant ordering.
create or replace function public.open_direct_conversation(p_other uuid)
returns uuid
language plpgsql security invoker set search_path=''
as $$
declare
  me uuid := auth.uid();
  participant_a uuid;
  participant_b uuid;
  cid uuid;
begin
  if me is null or p_other is null or p_other=me then
    raise exception 'Invalid conversation participants';
  end if;
  if exists(
    select 1 from public.user_blocks x
    where (x.blocker_id=me and x.blocked_id=p_other)
       or (x.blocker_id=p_other and x.blocked_id=me)
  ) then
    raise exception 'Messaging is unavailable for this user';
  end if;

  participant_a := least(me,p_other);
  participant_b := greatest(me,p_other);
  select id into cid from public.conversations
  where user_a=participant_a and user_b=participant_b
  limit 1;

  if cid is null then
    insert into public.conversations(user_a,user_b)
    values(participant_a,participant_b)
    returning id into cid;

    insert into public.conversation_members(conversation_id,user_id)
    values(cid,me),(cid,p_other)
    on conflict do nothing;
  end if;
  return cid;
end;
$$;
revoke all on function public.open_direct_conversation(uuid) from public,anon;
grant execute on function public.open_direct_conversation(uuid) to authenticated;

drop policy if exists "conversation create self" on public.conversations;
create policy "conversation create self" on public.conversations
for insert to authenticated
with check (
  ((user_a=(select auth.uid()) and user_b<> (select auth.uid()))
   or (user_b=(select auth.uid()) and user_a<>(select auth.uid())))
  and not exists(
    select 1 from public.user_blocks b
    where (b.blocker_id=conversations.user_a and b.blocked_id=conversations.user_b)
       or (b.blocker_id=conversations.user_b and b.blocked_id=conversations.user_a)
  )
);

drop policy if exists "member add" on public.conversation_members;
create policy "member add" on public.conversation_members
for insert to authenticated
with check (
  user_id=(select auth.uid())
  or exists(
    select 1 from public.conversations c
    where c.id=conversation_members.conversation_id
      and (
        (c.user_a=(select auth.uid()) and c.user_b=conversation_members.user_id)
        or (c.user_b=(select auth.uid()) and c.user_a=conversation_members.user_id)
      )
  )
);
