create or replace function public.expire_stale_call(p_call_id uuid)
returns void
language plpgsql
security definer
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
