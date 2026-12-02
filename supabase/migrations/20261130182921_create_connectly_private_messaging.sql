-- Connectly Milestone 8: private one-to-one messaging foundation.
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  user_a uuid not null references public.profiles(id) on delete cascade,
  user_b uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  last_message_at timestamptz,
  constraint conversations_check check (user_a < user_b),
  constraint conversations_user_a_user_b_key unique (user_a,user_b)
);

create table public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz default now(),
  last_read_at timestamptz,
  primary key (conversation_id,user_id)
);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id),
  client_nonce uuid,
  body text not null default '',
  reply_to_id uuid references public.messages(id) on delete set null,
  forwarded_from_id uuid references public.messages(id) on delete set null,
  edited_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  constraint messages_body_check check (char_length(body) <= 5000 and char_length(btrim(body)) > 0),
  constraint messages_sender_id_client_nonce_key unique (sender_id,client_nonce)
);

create table public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  reaction text not null check (reaction in ('❤️','😂','😮','😢','👏','🔥','👍','👎')),
  created_at timestamptz default now(),
  primary key (message_id,user_id)
);

create table public.message_receipts (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  primary key (message_id,user_id)
);

create table public.stickers (
  id uuid primary key default gen_random_uuid(),
  pack text not null,
  label text not null,
  emoji text not null,
  sort_order smallint default 0,
  active boolean default true,
  unique(pack,label)
);

create table public.conversation_user_settings (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  archived_at timestamptz,
  pinned_at timestamptz,
  muted_until timestamptz,
  primary key (conversation_id,user_id)
);

create index messages_conversation_created_idx on public.messages(conversation_id,created_at desc,id desc);
create unique index conversations_unique_unordered_pair on public.conversations(least(user_a,user_b),greatest(user_a,user_b));

alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.message_receipts enable row level security;
alter table public.stickers enable row level security;
alter table public.conversation_user_settings enable row level security;

revoke all on public.conversations,public.conversation_members,public.messages,public.message_reactions,public.message_receipts,public.stickers,public.conversation_user_settings from anon,public;
grant select,insert,update,delete on public.conversations,public.conversation_members,public.messages,public.message_reactions,public.message_receipts,public.stickers,public.conversation_user_settings to authenticated;

create policy "conversation create self" on public.conversations for insert to authenticated
with check (user_a=(select auth.uid()) and not exists(
  select 1 from public.user_blocks b
  where (b.blocker_id=conversations.user_a and b.blocked_id=conversations.user_b)
     or (b.blocker_id=conversations.user_b and b.blocked_id=conversations.user_a)
));
create policy "conversation read member" on public.conversations for select to authenticated
using (exists(select 1 from public.conversation_members m where m.conversation_id=conversations.id and m.user_id=(select auth.uid())));

create policy "member add" on public.conversation_members for insert to authenticated
with check (
  user_id=(select auth.uid())
  or exists(select 1 from public.conversations c where c.id=conversation_members.conversation_id and c.user_a=(select auth.uid()) and c.user_b=conversation_members.user_id)
);
create policy "member read self" on public.conversation_members for select to authenticated
using (user_id=(select auth.uid()));
create policy "member update self" on public.conversation_members for update to authenticated
using (user_id=(select auth.uid()))
with check (user_id=(select auth.uid()));

create policy "settings owner" on public.conversation_user_settings for all to authenticated
using (user_id=(select auth.uid()) and exists(select 1 from public.conversation_members m where m.conversation_id=conversation_user_settings.conversation_id and m.user_id=(select auth.uid())))
with check (user_id=(select auth.uid()) and exists(select 1 from public.conversation_members m where m.conversation_id=conversation_user_settings.conversation_id and m.user_id=(select auth.uid())));

create policy "message send member" on public.messages for insert to authenticated
with check (
  sender_id=(select auth.uid())
  and exists(select 1 from public.conversation_members m where m.conversation_id=messages.conversation_id and m.user_id=(select auth.uid()))
  and not exists(
    select 1 from public.conversation_members a
    join public.conversation_members b on b.conversation_id=a.conversation_id
    join public.user_blocks x on
      (x.blocker_id=a.user_id and x.blocked_id=b.user_id)
      or (x.blocker_id=b.user_id and x.blocked_id=a.user_id)
    where a.conversation_id=messages.conversation_id and a.user_id=(select auth.uid()) and b.user_id<>a.user_id
  )
);
create policy "message read member" on public.messages for select to authenticated
using (exists(select 1 from public.conversation_members m where m.conversation_id=messages.conversation_id and m.user_id=(select auth.uid())));
create policy "message delete own" on public.messages for delete to authenticated
using (sender_id=(select auth.uid()));

create policy "reaction manage self" on public.message_reactions for all to authenticated
using (user_id=(select auth.uid()) and exists(
  select 1 from public.messages x join public.conversation_members m on m.conversation_id=x.conversation_id
  where x.id=message_reactions.message_id and m.user_id=(select auth.uid())
))
with check (user_id=(select auth.uid()) and exists(
  select 1 from public.messages x join public.conversation_members m on m.conversation_id=x.conversation_id
  where x.id=message_reactions.message_id and m.user_id=(select auth.uid())
));

create policy "receipt insert self" on public.message_receipts for insert to authenticated
with check (user_id=(select auth.uid()));
create policy "receipt read member" on public.message_receipts for select to authenticated
using (exists(
  select 1 from public.messages x join public.conversation_members m on m.conversation_id=x.conversation_id
  where x.id=message_receipts.message_id and m.user_id=(select auth.uid())
));
create policy "receipt update self" on public.message_receipts for update to authenticated
using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()));

create policy "stickers read active" on public.stickers for select to authenticated using(active);

create or replace function private.sync_conversation_message()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  update public.conversations set updated_at=now(),last_message_at=now() where id=new.conversation_id;
  insert into public.message_receipts(message_id,user_id)
  select new.id,m.user_id from public.conversation_members m
  where m.conversation_id=new.conversation_id and m.user_id<>new.sender_id
  on conflict do nothing;
  return new;
end;
$$;
revoke all on function private.sync_conversation_message() from public,anon,authenticated;
create trigger messages_sync_conversation after insert on public.messages
for each row execute function private.sync_conversation_message();

insert into public.stickers(pack,label,emoji,sort_order,active) values
('Connectly Essentials','Love','❤️',1,true),
('Connectly Essentials','Laugh','😂',2,true),
('Connectly Essentials','Wow','😮',3,true),
('Connectly Essentials','Sad','😢',4,true),
('Connectly Essentials','Applause','👏',5,true),
('Connectly Essentials','Fire','🔥',6,true),
('Connectly Essentials','Thumbs up','👍',7,true),
('Connectly Essentials','Thinking','🤔',8,true),
('Connectly Essentials','Party','🎉',9,true),
('Connectly Essentials','Wave','👋',10,true),
('Connectly Essentials','Heart eyes','😍',11,true),
('Connectly Essentials','Cool','😎',12,true);

do $$
declare t text;
begin
  foreach t in array array['messages','message_reactions','message_receipts'] loop
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table public.%I',t);
    end if;
  end loop;
end $$;
