create or replace function private.enforce_call_participant_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1 from public.call_sessions c where c.id=new.call_id for update;
  if (select count(*) from public.call_participants p where p.call_id=new.call_id) >= 4 then
    raise exception 'Connectly group calls are limited to four participants.';
  end if;
  return new;
end;
$$;
revoke all on function private.enforce_call_participant_limit() from public,anon,authenticated;

create or replace function private.protect_call_session_identity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id<>old.id or new.initiator_id<>old.initiator_id or new.scope_type<>old.scope_type or new.scope_id<>old.scope_id or new.call_type<>old.call_type or new.created_at<>old.created_at then
    raise exception 'Call identity and scope cannot be changed.';
  end if;
  return new;
end;
$$;
revoke all on function private.protect_call_session_identity() from public,anon,authenticated;
create trigger protect_call_session_identity
before update on public.call_sessions
for each row execute function private.protect_call_session_identity();

create or replace function private.protect_call_participant_identity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.call_id<>old.call_id or new.user_id<>old.user_id or new.role<>old.role then
    raise exception 'Call participant identity cannot be changed.';
  end if;
  return new;
end;
$$;
revoke all on function private.protect_call_participant_identity() from public,anon,authenticated;
create trigger protect_call_participant_identity
before update on public.call_participants
for each row execute function private.protect_call_participant_identity();

create or replace function private.cleanup_terminal_call_signals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status in ('ended','declined','missed') and old.status is distinct from new.status then
    delete from public.call_signals where call_id=new.id;
  end if;
  return new;
end;
$$;
revoke all on function private.cleanup_terminal_call_signals() from public,anon,authenticated;
create trigger cleanup_terminal_call_signals
after update of status on public.call_sessions
for each row execute function private.cleanup_terminal_call_signals();

drop policy if exists "members create calls" on public.call_sessions;
create policy "members create calls" on public.call_sessions
for insert to authenticated with check (
  initiator_id=(select auth.uid()) and (
    (scope_type='conversation' and
      exists(select 1 from public.conversation_members m where m.conversation_id=scope_id and m.user_id=(select auth.uid())) and
      not exists(
        select 1 from public.conversation_members a
        join public.conversation_members b on b.conversation_id=a.conversation_id
        join public.user_blocks x on (x.blocker_id=a.user_id and x.blocked_id=b.user_id) or (x.blocker_id=b.user_id and x.blocked_id=a.user_id)
        where a.conversation_id=scope_id and a.user_id=(select auth.uid()) and b.user_id<>a.user_id
      )
    ) or
    (scope_type='group' and private.is_chat_group_member(scope_id))
  )
);
