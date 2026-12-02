create table if not exists public.call_sessions (
  id uuid primary key default gen_random_uuid(),
  initiator_id uuid not null references public.profiles(id) on delete cascade,
  scope_type text not null check(scope_type in ('conversation','group')),
  scope_id uuid not null,
  call_type text not null check(call_type in ('voice','video')),
  status text not null default 'ringing' check(status in ('ringing','active','ended','declined','missed')),
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create index if not exists call_sessions_created_idx on public.call_sessions(created_at desc);
create index if not exists call_sessions_scope_idx on public.call_sessions(scope_type,scope_id,created_at desc);

create table if not exists public.call_participants (
  call_id uuid not null references public.call_sessions(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check(role in ('host','member')),
  state text not null default 'ringing' check(state in ('ringing','joined','declined','left','missed')),
  joined_at timestamptz,
  primary key(call_id,user_id)
);
create index if not exists call_participants_user_state_idx on public.call_participants(user_id,state,call_id);

create or replace function private.enforce_call_participant_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.call_participants p where p.call_id=new.call_id) >= 4 then
    raise exception 'Connectly group calls are limited to four participants.';
  end if;
  return new;
end;
$$;
revoke all on function private.enforce_call_participant_limit() from public,anon,authenticated;
create trigger enforce_call_participant_limit
before insert on public.call_participants
for each row execute function private.enforce_call_participant_limit();


create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  call_id uuid not null references public.call_sessions(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  target_id uuid not null references public.profiles(id) on delete cascade,
  signal_type text not null check(signal_type in ('offer','answer','ice','renegotiate')),
  payload jsonb not null check(octet_length(payload::text)<=65536),
  created_at timestamptz not null default now(),
  check(sender_id<>target_id)
);
create index if not exists call_signals_target_idx on public.call_signals(call_id,target_id,created_at);

alter table public.call_sessions enable row level security;
alter table public.call_participants enable row level security;
alter table public.call_signals enable row level security;
revoke all on public.call_sessions,public.call_participants,public.call_signals from public,anon;
grant select,insert,update on public.call_sessions to authenticated;
grant select,insert,update on public.call_participants to authenticated;
grant select,insert,delete on public.call_signals to authenticated;

create or replace function private.is_call_participant(p_call_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists(select 1 from public.call_participants p where p.call_id=p_call_id and p.user_id=(select auth.uid()))
$$;
revoke all on function private.is_call_participant(uuid) from public,anon;
grant execute on function private.is_call_participant(uuid) to authenticated;

create policy "call participants read sessions" on public.call_sessions
for select to authenticated using (initiator_id=(select auth.uid()) or private.is_call_participant(id));
create policy "members create calls" on public.call_sessions
for insert to authenticated with check (
  initiator_id=(select auth.uid()) and (
    (scope_type='conversation' and exists(select 1 from public.conversation_members m where m.conversation_id=scope_id and m.user_id=(select auth.uid()))) or
    (scope_type='group' and private.is_chat_group_member(scope_id))
  )
);
create policy "participants update call state" on public.call_sessions
for update to authenticated using (
  private.is_call_participant(id)
) with check (
  private.is_call_participant(id)
);

create policy "participants read call roster" on public.call_participants
for select to authenticated using (
  private.is_call_participant(call_id)
);
create policy "call initiator invites eligible members" on public.call_participants
for insert to authenticated with check (
  exists(
    select 1 from public.call_sessions c where c.id=call_id and c.initiator_id=(select auth.uid()) and (
      (c.scope_type='conversation' and exists(select 1 from public.conversation_members m where m.conversation_id=c.scope_id and m.user_id=user_id)) or
      (c.scope_type='group' and exists(select 1 from public.chat_group_members gm where gm.group_id=c.scope_id and gm.user_id=user_id and gm.status='active'))
    )
  )
);
create policy "participants update own state" on public.call_participants
for update to authenticated using(user_id=(select auth.uid()))
with check(user_id=(select auth.uid()));

create policy "call members read addressed signals" on public.call_signals
for select to authenticated using (
  target_id=(select auth.uid()) and private.is_call_participant(call_id)
);
create policy "call members send signals to members" on public.call_signals
for insert to authenticated with check (
  sender_id=(select auth.uid()) and
  private.is_call_participant(call_id) and exists(select 1 from public.call_participants p where p.call_id=call_id and p.user_id=(select auth.uid()) and p.state='joined') and
  exists(select 1 from public.call_participants p where p.call_id=call_id and p.user_id=target_id and p.state in ('ringing','joined'))
);
create policy "recipients consume their signals" on public.call_signals
for delete to authenticated using(target_id=(select auth.uid()));

-- Realtime Postgres Changes is used for incoming-call alerts and WebRTC signaling.
do $$
begin
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='call_participants') then
    alter publication supabase_realtime add table public.call_participants;
  end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='call_signals') then
    alter publication supabase_realtime add table public.call_signals;
  end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='call_sessions') then
    alter publication supabase_realtime add table public.call_sessions;
  end if;
end $$;

-- Voice notes reuse the private media bucket and message attachment lifecycle.
alter table public.messages drop constraint if exists messages_message_type_check;
alter table public.messages add constraint messages_message_type_check
  check(message_type in ('text','sticker','image','video','audio','voice_note','document'));
alter table public.messages drop constraint if exists message_content_type_check;
alter table public.messages add constraint message_content_type_check
  check((message_type='text' and char_length(btrim(body))>0) or
        (message_type='sticker' and sticker_id is not null) or
        (message_type in ('image','video','audio','voice_note','document') and media_path is not null));
