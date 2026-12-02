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
  return new;
end;
$$;
revoke all on function private.protect_call_session_identity() from public,anon,authenticated;
