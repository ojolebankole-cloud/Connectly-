
-- Connectly Milestone 9: group messaging and communities
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create table if not exists public.chat_groups (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete restrict,
  name text not null check (char_length(btrim(name)) between 2 and 80),
  description text not null default '' check (char_length(description) <= 500),
  avatar_path text,
  members_can_send boolean not null default true,
  members_can_add boolean not null default false,
  media_enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_message_at timestamptz
);

create table if not exists public.chat_group_members (
  group_id uuid not null references public.chat_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  status text not null default 'active' check (status in ('invited','active','left','banned')),
  invited_by uuid references public.profiles(id) on delete set null,
  joined_at timestamptz not null default now(),
  last_read_at timestamptz,
  primary key (group_id,user_id)
);

create table if not exists public.chat_group_messages (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.chat_groups(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null default '' check (char_length(body) <= 5000),
  message_type text not null default 'text' check (message_type in ('text','image','video','file')),
  media_path text,
  reply_to_id uuid references public.chat_group_messages(id) on delete set null,
  edited_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint chat_group_message_content check (char_length(btrim(body)) > 0 or media_path is not null)
);

create table if not exists public.chat_group_message_reactions (
  message_id uuid not null references public.chat_group_messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  reaction text not null check (reaction in ('❤️','😂','😮','😢','👏','🔥','👍','👎')),
  created_at timestamptz not null default now(),
  primary key (message_id,user_id)
);

create table if not exists public.communities (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete restrict,
  name text not null check (char_length(btrim(name)) between 2 and 80),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,38}[a-z0-9]$'),
  description text not null default '' check (char_length(description) <= 1000),
  avatar_path text,
  banner_path text,
  privacy text not null default 'public' check (privacy in ('public','private')),
  discoverable boolean not null default true,
  join_approval boolean not null default false,
  members_can_post boolean not null default true,
  members_can_create_channels boolean not null default false,
  media_enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.community_members (
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','moderator','member')),
  status text not null default 'active' check (status in ('pending','active','banned','left')),
  invited_by uuid references public.profiles(id) on delete set null,
  joined_at timestamptz not null default now(),
  primary key (community_id,user_id)
);

create table if not exists public.community_channels (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  name text not null check (name ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  description text not null default '' check (char_length(description) <= 300),
  channel_type text not null default 'chat' check (channel_type in ('chat','announcement')),
  position integer not null default 0,
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique(community_id,name)
);

create table if not exists public.community_messages (
  id uuid primary key default gen_random_uuid(),
  channel_id uuid not null references public.community_channels(id) on delete cascade,
  community_id uuid not null references public.communities(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null default '' check (char_length(body) <= 5000),
  message_type text not null default 'text' check (message_type in ('text','image','video','file','announcement')),
  media_path text,
  is_pinned boolean not null default false,
  edited_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint community_message_content check (char_length(btrim(body)) > 0 or media_path is not null)
);

create table if not exists public.community_reports (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  message_id uuid references public.community_messages(id) on delete cascade,
  reported_user_id uuid references public.profiles(id) on delete cascade,
  reason text not null check (reason in ('spam','harassment','hate','violence','misinformation','other')),
  details text not null default '' check (char_length(details) <= 1000),
  status text not null default 'open' check (status in ('open','reviewed','actioned','dismissed')),
  created_at timestamptz not null default now()
);

create table if not exists public.community_moderation_actions (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  moderator_id uuid not null references public.profiles(id) on delete restrict,
  target_user_id uuid references public.profiles(id) on delete set null,
  message_id uuid references public.community_messages(id) on delete set null,
  action text not null check (action in ('warn','remove_message','mute_member','ban_member','unban_member','resolve_report')),
  reason text not null default '' check (char_length(reason) <= 1000),
  created_at timestamptz not null default now()
);

create index if not exists chat_group_messages_timeline_idx on public.chat_group_messages(group_id,created_at desc);
create index if not exists chat_group_members_user_idx on public.chat_group_members(user_id,status);
create index if not exists community_discovery_idx on public.communities(discoverable,privacy,created_at desc);
create index if not exists community_members_user_idx on public.community_members(user_id,status);
create index if not exists community_channels_order_idx on public.community_channels(community_id,position);
create index if not exists community_messages_timeline_idx on public.community_messages(channel_id,created_at desc);
create index if not exists community_reports_queue_idx on public.community_reports(community_id,status,created_at desc);

create or replace function private.can_view_chat_group(p_group_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.chat_group_members m where m.group_id=p_group_id and m.user_id=(select auth.uid()) and m.status in ('active','invited')) $$;

create or replace function private.is_chat_group_member(p_group_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.chat_group_members m where m.group_id=p_group_id and m.user_id=(select auth.uid()) and m.status='active') $$;

create or replace function private.is_chat_group_admin(p_group_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.chat_group_members m where m.group_id=p_group_id and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin')) $$;

create or replace function private.is_community_member(p_community_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.community_members m where m.community_id=p_community_id and m.user_id=(select auth.uid()) and m.status='active') $$;

create or replace function private.can_view_community(p_community_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.communities c where c.id=p_community_id and (c.privacy='public' or exists(select 1 from public.community_members m where m.community_id=c.id and m.user_id=(select auth.uid()) and m.status in ('active','pending')))) $$;

create or replace function private.is_community_moderator(p_community_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.community_members m where m.community_id=p_community_id and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin','moderator')) $$;

create or replace function private.can_request_community_join(p_community_id uuid,p_status text)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.communities c where c.id=p_community_id and c.privacy='public' and c.discoverable and ((c.join_approval and p_status='pending') or (not c.join_approval and p_status='active'))) $$;

create or replace function private.seed_chat_group_owner()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  insert into public.chat_group_members(group_id,user_id,role,status) values(new.id,new.owner_id,'owner','active');
  return new;
end $$;

create or replace function private.seed_community_owner_and_general()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  insert into public.community_members(community_id,user_id,role,status) values(new.id,new.owner_id,'owner','active');
  insert into public.community_channels(community_id,name,description,channel_type,position,created_by)
  values(new.id,'general','A place for everyone in the community to talk.','chat',0,new.owner_id);
  insert into public.community_channels(community_id,name,description,channel_type,position,created_by)
  values(new.id,'announcements','Official updates from community moderators.','announcement',1,new.owner_id);
  return new;
end $$;


create or replace function private.guard_group_member_identity()
returns trigger language plpgsql security invoker set search_path = ''
as $$ begin
  if new.group_id is distinct from old.group_id or new.user_id is distinct from old.user_id or new.invited_by is distinct from old.invited_by or new.joined_at is distinct from old.joined_at then
    raise exception 'Group membership identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_community_member_identity()
returns trigger language plpgsql security invoker set search_path = ''
as $$ begin
  if new.community_id is distinct from old.community_id or new.user_id is distinct from old.user_id or new.invited_by is distinct from old.invited_by or new.joined_at is distinct from old.joined_at then
    raise exception 'Community membership identity fields cannot be changed';
  end if;
  return new;
end $$;
drop trigger if exists guard_group_member_identity on public.chat_group_members;
create trigger guard_group_member_identity before update on public.chat_group_members for each row execute function private.guard_group_member_identity();
drop trigger if exists guard_community_member_identity on public.community_members;
create trigger guard_community_member_identity before update on public.community_members for each row execute function private.guard_community_member_identity();
revoke all on function private.guard_group_member_identity() from public,anon,authenticated;
revoke all on function private.guard_community_member_identity() from public,anon,authenticated;

drop trigger if exists chat_group_seed_owner on public.chat_groups;
create trigger chat_group_seed_owner after insert on public.chat_groups for each row execute function private.seed_chat_group_owner();
drop trigger if exists community_seed_owner on public.communities;
create trigger community_seed_owner after insert on public.communities for each row execute function private.seed_community_owner_and_general();

revoke all on function private.can_view_chat_group(uuid) from public, anon;
revoke all on function private.is_chat_group_member(uuid) from public, anon;
revoke all on function private.is_chat_group_admin(uuid) from public, anon;
revoke all on function private.is_community_member(uuid) from public, anon;
revoke all on function private.can_view_community(uuid) from public, anon;
revoke all on function private.is_community_moderator(uuid) from public, anon;
revoke all on function private.can_request_community_join(uuid,text) from public, anon;
revoke all on function private.seed_chat_group_owner() from public, anon, authenticated;
revoke all on function private.seed_community_owner_and_general() from public, anon, authenticated;
grant execute on function private.can_view_chat_group(uuid) to authenticated;
grant execute on function private.is_chat_group_member(uuid) to authenticated;
grant execute on function private.is_chat_group_admin(uuid) to authenticated;
grant execute on function private.is_community_member(uuid) to authenticated;
grant execute on function private.can_view_community(uuid) to authenticated;
grant execute on function private.is_community_moderator(uuid) to authenticated;
grant execute on function private.can_request_community_join(uuid,text) to authenticated;

alter table public.chat_groups enable row level security;
alter table public.chat_group_members enable row level security;
alter table public.chat_group_messages enable row level security;
alter table public.chat_group_message_reactions enable row level security;
alter table public.communities enable row level security;
alter table public.community_members enable row level security;
alter table public.community_channels enable row level security;
alter table public.community_messages enable row level security;
alter table public.community_reports enable row level security;
alter table public.community_moderation_actions enable row level security;

grant select,insert,update,delete on public.chat_groups to authenticated;
grant select,insert,update,delete on public.chat_group_members to authenticated;
grant select,insert,update,delete on public.chat_group_messages to authenticated;
grant select,insert,update,delete on public.chat_group_message_reactions to authenticated;
grant select,insert,update,delete on public.communities to authenticated;
grant select,insert,update,delete on public.community_members to authenticated;
grant select,insert,update,delete on public.community_channels to authenticated;
grant select,insert,update,delete on public.community_messages to authenticated;
grant select,insert on public.community_reports to authenticated;
grant update(status) on public.community_reports to authenticated;
grant select,insert on public.community_moderation_actions to authenticated;

create policy "chat groups visible to members" on public.chat_groups for select to authenticated using(private.can_view_chat_group(id));
create policy "users create groups as owner" on public.chat_groups for insert to authenticated with check(owner_id=(select auth.uid()));
create policy "group admins update group" on public.chat_groups for update to authenticated using(private.is_chat_group_admin(id)) with check(private.is_chat_group_admin(id));
create policy "group owner deletes group" on public.chat_groups for delete to authenticated using(owner_id=(select auth.uid()));

create policy "group members list visible" on public.chat_group_members for select to authenticated using(private.can_view_chat_group(group_id));
create policy "group admins invite members" on public.chat_group_members for insert to authenticated with check(private.is_chat_group_admin(group_id) and role='member' and status='invited' and invited_by=(select auth.uid()));
create policy "users accept own group invite" on public.chat_group_members for update to authenticated using(user_id=(select auth.uid()) and status='invited') with check(user_id=(select auth.uid()) and status='active' and role='member');
create policy "group admins manage members" on public.chat_group_members for update to authenticated using(private.is_chat_group_admin(group_id) and role<>'owner') with check(private.is_chat_group_admin(group_id) and role<>'owner');
create policy "members leave or admins remove" on public.chat_group_members for delete to authenticated using((user_id=(select auth.uid()) and role<>'owner') or (private.is_chat_group_admin(group_id) and role<>'owner'));

create policy "group messages visible to active members" on public.chat_group_messages for select to authenticated using(private.is_chat_group_member(group_id));
create policy "members send group messages" on public.chat_group_messages for insert to authenticated with check(sender_id=(select auth.uid()) and private.is_chat_group_member(group_id) and exists(select 1 from public.chat_groups g where g.id=group_id and (g.members_can_send or private.is_chat_group_admin(g.id))) and (media_path is null or exists(select 1 from public.chat_groups g where g.id=group_id and g.media_enabled)));
create policy "sender edits own group messages" on public.chat_group_messages for update to authenticated using(sender_id=(select auth.uid()) and deleted_at is null and private.is_chat_group_member(group_id)) with check(sender_id=(select auth.uid()) and private.is_chat_group_member(group_id));
create policy "group admins moderate messages" on public.chat_group_messages for update to authenticated using(private.is_chat_group_admin(group_id)) with check(private.is_chat_group_admin(group_id));
create policy "sender or admin deletes group messages" on public.chat_group_messages for delete to authenticated using((sender_id=(select auth.uid()) and private.is_chat_group_member(group_id)) or private.is_chat_group_admin(group_id));

create policy "group reactions visible to members" on public.chat_group_message_reactions for select to authenticated using(exists(select 1 from public.chat_group_messages m where m.id=message_id and private.is_chat_group_member(m.group_id)));
create policy "members react to group messages" on public.chat_group_message_reactions for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.chat_group_messages m where m.id=message_id and private.is_chat_group_member(m.group_id)));
create policy "members remove own group reactions" on public.chat_group_message_reactions for delete to authenticated using(user_id=(select auth.uid()) and exists(select 1 from public.chat_group_messages m where m.id=message_id and private.is_chat_group_member(m.group_id)));

create policy "public discoverable or joined communities visible" on public.communities for select to authenticated using((privacy='public' and discoverable) or private.can_view_community(id));
create policy "authenticated users create communities" on public.communities for insert to authenticated with check(owner_id=(select auth.uid()));
create policy "community moderators update settings" on public.communities for update to authenticated using(private.is_community_moderator(id)) with check(private.is_community_moderator(id));
create policy "community owner deletes community" on public.communities for delete to authenticated using(owner_id=(select auth.uid()));

create policy "community member list visibility" on public.community_members for select to authenticated using(private.can_view_community(community_id) or user_id=(select auth.uid()));
create policy "users join or request public community" on public.community_members for insert to authenticated with check(user_id=(select auth.uid()) and role='member' and private.can_request_community_join(community_id,status));
create policy "community moderators invite members" on public.community_members for insert to authenticated with check(private.is_community_moderator(community_id) and role='member' and status='active' and invited_by=(select auth.uid()));
create policy "community moderators manage members" on public.community_members for update to authenticated using(private.is_community_moderator(community_id) and role<>'owner') with check(private.is_community_moderator(community_id) and role<>'owner');
create policy "community members leave" on public.community_members for delete to authenticated using(user_id=(select auth.uid()) and role<>'owner');
create policy "community moderators remove members" on public.community_members for delete to authenticated using(private.is_community_moderator(community_id) and role<>'owner');

create policy "channels visible to community members" on public.community_channels for select to authenticated using(private.is_community_member(community_id));
create policy "moderators create channels" on public.community_channels for insert to authenticated with check(created_by=(select auth.uid()) and private.is_community_moderator(community_id));
create policy "moderators update channels" on public.community_channels for update to authenticated using(private.is_community_moderator(community_id)) with check(private.is_community_moderator(community_id));
create policy "moderators delete channels" on public.community_channels for delete to authenticated using(private.is_community_moderator(community_id) and name not in ('general','announcements'));

create policy "community messages visible to members" on public.community_messages for select to authenticated using(private.is_community_member(community_id) and exists(select 1 from public.community_channels c where c.id=channel_id and c.community_id=community_id));
create policy "members post in allowed channels" on public.community_messages for insert to authenticated with check(
  sender_id=(select auth.uid())
  and private.is_community_member(community_messages.community_id)
  and exists(
    select 1 from public.community_channels c
    join public.communities co on co.id=c.community_id
    where c.id=community_messages.channel_id
      and c.community_id=community_messages.community_id
      and (
        (c.channel_type='chat' and (co.members_can_post or private.is_community_moderator(community_messages.community_id)))
        or (c.channel_type='announcement' and private.is_community_moderator(community_messages.community_id))
      )
  )
  and (media_path is null or exists(select 1 from public.communities co where co.id=community_messages.community_id and co.media_enabled))
  and (message_type<>'announcement' or private.is_community_moderator(community_messages.community_id))
);
create policy "authors edit own community messages" on public.community_messages for update to authenticated using(sender_id=(select auth.uid()) and private.is_community_member(community_id) and deleted_at is null) with check(sender_id=(select auth.uid()) and private.is_community_member(community_id));
create policy "community moderators manage messages" on public.community_messages for update to authenticated using(private.is_community_moderator(community_id)) with check(private.is_community_moderator(community_id));
create policy "authors or moderators delete community messages" on public.community_messages for delete to authenticated using((sender_id=(select auth.uid()) and private.is_community_member(community_id)) or private.is_community_moderator(community_id));

create policy "community members report content" on public.community_reports for insert to authenticated with check(reporter_id=(select auth.uid()) and private.is_community_member(community_id));
create policy "reporters and moderators read reports" on public.community_reports for select to authenticated using(reporter_id=(select auth.uid()) or private.is_community_moderator(community_id));
create policy "moderators update reports" on public.community_reports for update to authenticated using(private.is_community_moderator(community_id)) with check(private.is_community_moderator(community_id));
create policy "moderators read action log" on public.community_moderation_actions for select to authenticated using(private.is_community_moderator(community_id));
create policy "moderators write action log" on public.community_moderation_actions for insert to authenticated with check(moderator_id=(select auth.uid()) and private.is_community_moderator(community_id));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('group-media','group-media',false,52428800,array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('community-media','community-media',false,52428800,array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

create policy "group members read group media" on storage.objects for select to authenticated using(bucket_id='group-media' and private.is_chat_group_member((storage.foldername(name))[1]::uuid));
create policy "group members upload own group media" on storage.objects for insert to authenticated with check(bucket_id='group-media' and (storage.foldername(name))[2]=(select auth.uid())::text and private.is_chat_group_member((storage.foldername(name))[1]::uuid));
create policy "owners delete own group media" on storage.objects for delete to authenticated using(bucket_id='group-media' and (storage.foldername(name))[2]=(select auth.uid())::text);

create policy "community members read community media" on storage.objects for select to authenticated using(bucket_id='community-media' and private.is_community_member((storage.foldername(name))[1]::uuid));
create policy "community members upload own community media" on storage.objects for insert to authenticated with check(bucket_id='community-media' and (storage.foldername(name))[2]=(select auth.uid())::text and private.is_community_member((storage.foldername(name))[1]::uuid));
create policy "owners delete own community media" on storage.objects for delete to authenticated using(bucket_id='community-media' and (storage.foldername(name))[2]=(select auth.uid())::text);

drop policy if exists "connectly group channel read" on realtime.messages;
create policy "connectly group channel read" on realtime.messages for select to authenticated using(
  extension in ('broadcast','presence') and split_part(realtime.topic(),':',1)='group'
  and private.is_chat_group_member(split_part(realtime.topic(),':',2)::uuid)
);
drop policy if exists "connectly group channel write" on realtime.messages;
create policy "connectly group channel write" on realtime.messages for insert to authenticated with check(
  extension in ('broadcast','presence') and split_part(realtime.topic(),':',1)='group'
  and private.is_chat_group_member(split_part(realtime.topic(),':',2)::uuid)
);
drop policy if exists "connectly community channel read" on realtime.messages;
create policy "connectly community channel read" on realtime.messages for select to authenticated using(
  extension in ('broadcast','presence') and split_part(realtime.topic(),':',1)='community'
  and private.is_community_member(split_part(realtime.topic(),':',2)::uuid)
);
drop policy if exists "connectly community channel write" on realtime.messages;
create policy "connectly community channel write" on realtime.messages for insert to authenticated with check(
  extension in ('broadcast','presence') and split_part(realtime.topic(),':',1)='community'
  and private.is_community_member(split_part(realtime.topic(),':',2)::uuid)
);
