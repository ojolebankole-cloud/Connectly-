create or replace function private.is_call_conversation_member(p_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    exists(select 1 from public.conversation_members self
      where self.conversation_id=p_conversation_id and self.user_id=(select auth.uid()))
    and not exists(
      select 1
      from public.conversation_members a
      join public.conversation_members b on b.conversation_id=a.conversation_id
      join public.user_blocks x
        on (x.blocker_id=a.user_id and x.blocked_id=b.user_id)
        or (x.blocker_id=b.user_id and x.blocked_id=a.user_id)
      where a.conversation_id=p_conversation_id
        and a.user_id=(select auth.uid())
        and b.user_id<>a.user_id
    )
$$;

create or replace function private.call_conversation_member_ids(p_conversation_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id
  from public.conversation_members m
  where m.conversation_id=p_conversation_id
    and private.is_call_conversation_member(p_conversation_id)
$$;

create or replace function private.can_invite_call_conversation_member(p_conversation_id uuid,p_target_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_call_conversation_member(p_conversation_id)
    and exists(select 1 from public.conversation_members target
      where target.conversation_id=p_conversation_id and target.user_id=p_target_id)
    and not exists(
      select 1 from public.user_blocks x
      where (x.blocker_id=(select auth.uid()) and x.blocked_id=p_target_id)
         or (x.blocker_id=p_target_id and x.blocked_id=(select auth.uid()))
    )
$$;

revoke all on function private.is_call_conversation_member(uuid),private.call_conversation_member_ids(uuid),private.can_invite_call_conversation_member(uuid,uuid) from public,anon;
grant execute on function private.is_call_conversation_member(uuid),private.call_conversation_member_ids(uuid),private.can_invite_call_conversation_member(uuid,uuid) to authenticated;

drop policy if exists "members create calls" on public.call_sessions;
create policy "members create calls" on public.call_sessions
for insert to authenticated with check (
  initiator_id=(select auth.uid()) and (
    (scope_type='conversation' and private.is_call_conversation_member(scope_id)) or
    (scope_type='group' and private.is_chat_group_member(scope_id))
  )
);

drop policy if exists "call initiator invites eligible members" on public.call_participants;
create policy "call initiator invites eligible members" on public.call_participants
for insert to authenticated with check (
  exists(
    select 1 from public.call_sessions c where c.id=call_id and c.initiator_id=(select auth.uid()) and (
      (c.scope_type='conversation' and private.can_invite_call_conversation_member(c.scope_id,user_id)) or
      (c.scope_type='group' and exists(select 1 from public.chat_group_members gm where gm.group_id=c.scope_id and gm.user_id=user_id and gm.status='active'))
    )
  )
);

create or replace function public.start_connectly_call(
  p_scope_type text,
  p_scope_id uuid,
  p_call_type text
)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_call_id uuid;
  v_participant_count integer;
begin
  if v_uid is null then
    raise exception 'Sign in is required to start a call.';
  end if;
  if p_scope_type not in ('conversation','group') or p_call_type not in ('voice','video') then
    raise exception 'Unsupported call destination or type.';
  end if;

  insert into public.call_sessions(initiator_id,scope_type,scope_id,call_type,status)
  values(v_uid,p_scope_type,p_scope_id,p_call_type,'ringing')
  returning id into v_call_id;

  if p_scope_type='conversation' then
    insert into public.call_participants(call_id,user_id,role,state,joined_at)
    select v_call_id,m.user_id,
      case when m.user_id=v_uid then 'host' else 'member' end,
      case when m.user_id=v_uid then 'joined' else 'ringing' end,
      case when m.user_id=v_uid then now() else null end
    from private.call_conversation_member_ids(p_scope_id) m;
  else
    insert into public.call_participants(call_id,user_id,role,state,joined_at)
    select v_call_id,m.user_id,
      case when m.user_id=v_uid then 'host' else 'member' end,
      case when m.user_id=v_uid then 'joined' else 'ringing' end,
      case when m.user_id=v_uid then now() else null end
    from public.chat_group_members m
    where m.group_id=p_scope_id and m.status='active';
  end if;

  select count(*) into v_participant_count
  from public.call_participants p where p.call_id=v_call_id;
  if v_participant_count<2 then
    raise exception 'At least one other eligible member is required to start a call.';
  end if;
  return v_call_id;
end;
$$;
revoke all on function public.start_connectly_call(text,uuid,text) from public,anon;
grant execute on function public.start_connectly_call(text,uuid,text) to authenticated;
