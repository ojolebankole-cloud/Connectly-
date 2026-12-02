-- Connectly calling: background push registrations and active-call liveness.
alter table public.call_participants
  add column if not exists last_seen_at timestamptz;

create index if not exists call_participants_liveness_idx
  on public.call_participants(call_id, state, last_seen_at);

create or replace function private.prevent_rejoining_terminal_connectly_call()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.state='joined' and old.state<>'joined' and exists (
    select 1 from public.call_sessions c
     where c.id=new.call_id and c.status in ('ended','declined','missed')
  ) then
    raise exception 'A terminal call cannot be joined again.';
  end if;
  if old.state in ('declined','missed','left') and new.state='joined' then
    raise exception 'A participant who left a call cannot rejoin the same call.';
  end if;
  return new;
end;
$$;
revoke all on function private.prevent_rejoining_terminal_connectly_call() from public, anon, authenticated;
drop trigger if exists prevent_rejoining_terminal_connectly_call on public.call_participants;
create trigger prevent_rejoining_terminal_connectly_call
before update of state on public.call_participants
for each row execute function private.prevent_rejoining_terminal_connectly_call();


create table if not exists public.call_device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null check (platform in ('android','ios')),
  token_type text not null check (token_type in ('fcm','apns_voip')),
  token text not null check (char_length(token) between 32 and 4096),
  updated_at timestamptz not null default now(),
  unique (token_type, token),
  check ((platform='android' and token_type='fcm') or
         (platform='ios' and token_type in ('fcm','apns_voip')))
);

create index if not exists call_device_tokens_user_idx
  on public.call_device_tokens(user_id, platform, token_type);

-- One-use nonces prevent replay of short-lived, server-signed native CallKit
-- actions when the Flutter process is suspended or terminated.
create table if not exists public.call_action_tokens (
  nonce uuid primary key,
  call_id uuid not null references public.call_sessions(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz not null default now()
);
create index if not exists call_action_tokens_expiry_idx
  on public.call_action_tokens(expires_at);
alter table public.call_action_tokens enable row level security;
revoke all on public.call_action_tokens from public, anon, authenticated;
grant all on public.call_action_tokens to service_role;

alter table public.call_device_tokens enable row level security;
revoke all on public.call_device_tokens from public, anon, authenticated;
grant all on public.call_device_tokens to service_role;

create or replace function public.heartbeat_connectly_call(p_call_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required.';
  end if;
  update public.call_participants
     set last_seen_at = now()
   where call_id = p_call_id
     and user_id = (select auth.uid())
     and state = 'joined';
  if not found then
    raise exception 'You are not an active participant in this call.';
  end if;
end;
$$;
revoke all on function public.heartbeat_connectly_call(uuid) from public, anon;
grant execute on function public.heartbeat_connectly_call(uuid) to authenticated;

-- Existing clients opportunistically call this RPC. It now also reaps
-- participants whose process/network disappeared without sending a leave.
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

  update public.call_sessions
     set status='missed', ended_at=now()
   where id=p_call_id and status='ringing'
     and created_at<=now()-interval '45 seconds';

  update public.call_participants
     set state='left'
   where call_id=p_call_id
     and state='joined'
     and coalesce(last_seen_at, joined_at) < now()-interval '75 seconds';

  update public.call_sessions c
     set status='ended', ended_at=now()
   where c.id=p_call_id
     and c.status='active'
     and not exists (
       select 1 from public.call_participants p
        where p.call_id=c.id
          and p.user_id<>c.initiator_id
          and p.state in ('joined','ringing')
     );
end;
$$;
revoke all on function public.expire_stale_call(uuid) from public, anon;
grant execute on function public.expire_stale_call(uuid) to authenticated;


-- Reap ringing calls and abandoned active participants even if every app
-- process was killed. pg_cron is available as a Supabase Postgres extension;
-- if it is not enabled in this project, the client-side opportunistic cleanup
-- above remains as a fallback.
create or replace function private.reap_stale_connectly_calls()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.call_action_tokens
   where expires_at < now()-interval '7 days';

  update public.call_sessions
     set status='missed', ended_at=now()
   where status='ringing'
     and created_at<=now()-interval '45 seconds';

  update public.call_participants
     set state='left'
   where state='joined'
     and coalesce(last_seen_at, joined_at) < now()-interval '75 seconds';

  update public.call_sessions c
     set status='ended', ended_at=now()
   where c.status='active'
     and not exists (
       select 1 from public.call_participants p
        where p.call_id=c.id
          and p.user_id<>c.initiator_id
          and p.state in ('joined','ringing')
     );
end;
$$;
revoke all on function private.reap_stale_connectly_calls() from public, anon, authenticated;

do $$
begin
  begin
    create extension if not exists pg_cron with schema pg_catalog;
  exception when others then
    raise notice 'pg_cron was not enabled automatically; enable it from Supabase Integrations > Cron to schedule stale-call cleanup.';
  end;

  if exists (select 1 from pg_extension where extname='pg_cron')
     and to_regclass('cron.job') is not null then
    begin
      execute $job$
        select cron.schedule(
          'connectly-call-liveness',
          '* * * * *',
          'select private.reap_stale_connectly_calls()'
        )
      $job$;
    exception when others then
      raise notice 'Could not schedule Connectly call cleanup automatically: %', sqlerrm;
    end;
  end if;
end;
$$;
