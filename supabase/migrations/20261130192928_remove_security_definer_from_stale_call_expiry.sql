create or replace function private.protect_call_session_identity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id<>old.id or new.initiator_id<>old.initiator_id or new.scope_type<>old.scope_type or new.scope_id<>old.scope_id or new.call_type<>old.call_type or new.created_at<>old.created_at then
    raise exception 'Call identity and scope cannot be changed.';
  end if;
  if old.status in ('ended','declined','missed') and new.status<>old.status then
    raise exception 'A terminal call cannot be reopened.';
  end if;
  if old.status='active' and new.status='ringing' then
    raise exception 'An active call cannot return to ringing.';
  end if;
  if new.status='missed' and auth.uid() is distinct from old.initiator_id then
    if not exists(select 1 from public.call_participants p where p.call_id=old.id and p.user_id=(select auth.uid()))
       or old.created_at>now()-interval '45 seconds'
       or exists(select 1 from public.call_participants p where p.call_id=old.id and p.user_id<>old.initiator_id and p.state='joined') then
      raise exception 'Only a call participant can expire an unanswered call after the ringing timeout.';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.protect_call_session_identity() from public,anon,authenticated;

create or replace function public.expire_stale_call(p_call_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists(
    select 1 from public.call_participants p
    where p.call_id=p_call_id and p.user_id=(select auth.uid())
  ) then
    raise exception 'Only a call participant can expire this call.';
  end if;
  update public.call_sessions c
  set status='missed',ended_at=now()
  where c.id=p_call_id and c.status='ringing'
    and c.created_at<=now()-interval '45 seconds'
    and not exists(
      select 1 from public.call_participants p
      where p.call_id=c.id and p.user_id<>c.initiator_id and p.state='joined'
    );
end;
$$;
revoke all on function public.expire_stale_call(uuid) from public,anon;
grant execute on function public.expire_stale_call(uuid) to authenticated;
