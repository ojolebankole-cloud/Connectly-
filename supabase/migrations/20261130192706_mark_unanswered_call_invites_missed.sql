create or replace function private.cleanup_terminal_call_signals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status in ('ended','declined','missed') and old.status is distinct from new.status then
    update public.call_participants
      set state='missed'
      where call_id=new.id and state='ringing';
    delete from public.call_signals where call_id=new.id;
  end if;
  return new;
end;
$$;
revoke all on function private.cleanup_terminal_call_signals() from public,anon,authenticated;
