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
    from public.conversation_members m
    where m.conversation_id=p_scope_id;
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
