-- Connectly Milestone 6: private, audience-aware 24-hour Stories.

alter table public.profiles
  add column if not exists story_archive_enabled boolean not null default true;

create table if not exists public.stories (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  caption text not null default '' check (char_length(caption) <= 500),
  visibility text not null default 'public' check (visibility in ('public','followers')),
  reply_mode text not null default 'everyone' check (reply_mode in ('everyone','followers','none')),
  archive_enabled boolean not null default true,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  constraint stories_expiry_window check (expires_at > created_at and expires_at <= created_at + interval '24 hours 1 minute')
);
create index if not exists stories_active_expiry_idx on public.stories(expires_at, created_at desc);
create index if not exists stories_author_archive_idx on public.stories(author_id, expires_at desc) where archive_enabled;

create table if not exists public.story_media (
  id uuid primary key default gen_random_uuid(),
  story_id uuid not null references public.stories(id) on delete cascade,
  storage_path text not null unique,
  media_type text not null check (media_type in ('image','video')),
  mime_type text not null,
  file_size_bytes bigint not null check (file_size_bytes > 0 and file_size_bytes <= 52428800),
  position smallint not null default 0 check (position = 0),
  created_at timestamptz not null default now()
);
create index if not exists story_media_story_idx on public.story_media(story_id, position);

create table if not exists public.story_views (
  story_id uuid not null references public.stories(id) on delete cascade,
  viewer_id uuid not null references public.profiles(id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key(story_id, viewer_id)
);
create index if not exists story_views_viewer_idx on public.story_views(viewer_id, viewed_at desc);

create table if not exists public.story_reactions (
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  reaction text not null check (reaction in ('❤️','😂','😮','😢','👏','🔥')),
  created_at timestamptz not null default now(),
  primary key(story_id, user_id)
);

create table if not exists public.story_replies (
  id uuid primary key default gen_random_uuid(),
  story_id uuid not null references public.stories(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists story_replies_story_idx on public.story_replies(story_id, created_at desc);

create or replace function private.can_view_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    target_author_id = (select auth.uid())
    or (
      target_expires_at > now()
      and not exists (
        select 1 from public.user_blocks b
        where (b.blocker_id = target_author_id and b.blocked_id = (select auth.uid()))
           or (b.blocker_id = (select auth.uid()) and b.blocked_id = target_author_id)
      )
      and (
        (target_visibility = 'public' and not exists(select 1 from public.profiles p where p.id = target_author_id and p.is_private))
        or exists(select 1 from public.user_follows f where f.follower_id = (select auth.uid()) and f.followed_id = target_author_id and f.status = 'accepted')
      )
    )
  );
$$;
revoke all on function private.can_view_story(uuid,uuid,text,timestamptz) from public, anon;
grant execute on function private.can_view_story(uuid,uuid,text,timestamptz) to authenticated;

create or replace function private.can_reply_to_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz, target_reply_mode text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.can_view_story(target_story_id,target_author_id,target_visibility,target_expires_at)
    and target_author_id <> (select auth.uid())
    and target_reply_mode <> 'none'
    and (target_reply_mode = 'everyone' or exists(
      select 1 from public.user_follows f where f.follower_id = (select auth.uid()) and f.followed_id = target_author_id and f.status = 'accepted'
    ));
$$;
revoke all on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text) from public, anon;
grant execute on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text) to authenticated;

alter table public.stories enable row level security;
alter table public.story_media enable row level security;
alter table public.story_views enable row level security;
alter table public.story_reactions enable row level security;
alter table public.story_replies enable row level security;

create policy stories_read_visible_or_owner on public.stories for select to authenticated
using (private.can_view_story(id,author_id,visibility,expires_at));
create policy stories_insert_own on public.stories for insert to authenticated
with check (author_id = (select auth.uid()) and expires_at > now() and expires_at <= created_at + interval '24 hours 1 minute');
create policy stories_delete_own on public.stories for delete to authenticated
using (author_id = (select auth.uid()));

create policy story_media_read_visible on public.story_media for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));
create policy story_media_insert_own on public.story_media for insert to authenticated
with check (exists(select 1 from public.stories s where s.id = story_id and s.author_id = (select auth.uid()) and s.expires_at > now()));
create policy story_media_delete_own on public.story_media for delete to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and s.author_id = (select auth.uid())));

create policy story_views_read_author_or_self on public.story_views for select to authenticated
using (viewer_id = (select auth.uid()) or exists(select 1 from public.stories s where s.id = story_id and s.author_id = (select auth.uid())));
create policy story_views_insert_visible on public.story_views for insert to authenticated
with check (viewer_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and s.author_id <> (select auth.uid()) and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));

create policy story_reactions_read_visible_or_owner on public.story_reactions for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));
create policy story_reactions_insert_visible on public.story_reactions for insert to authenticated
with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));
create policy story_reactions_update_own on public.story_reactions for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));
create policy story_reactions_delete_own on public.story_reactions for delete to authenticated
using (user_id = (select auth.uid()));

create policy story_replies_read_visible_or_owner on public.story_replies for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)));
create policy story_replies_insert_allowed on public.story_replies for insert to authenticated
with check (author_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_reply_to_story(s.id,s.author_id,s.visibility,s.expires_at,s.reply_mode)));

revoke all on public.stories, public.story_media, public.story_views, public.story_reactions, public.story_replies from public, anon;
grant select, insert, delete on public.stories to authenticated;
grant select, insert, delete on public.story_media to authenticated;
grant select, insert on public.story_views to authenticated;
grant select, insert, update, delete on public.story_reactions to authenticated;
grant select, insert on public.story_replies to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('stories-media','stories-media',false,52428800,array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm'])
on conflict(id) do update set public=false,file_size_limit=52428800,allowed_mime_types=excluded.allowed_mime_types;
create policy stories_media_read_visible on storage.objects for select to authenticated
using (bucket_id = 'stories-media' and exists(
  select 1 from public.stories s where s.id::text = (storage.foldername(name))[2]
    and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at)
));
create policy stories_media_insert_own on storage.objects for insert to authenticated
with check (bucket_id = 'stories-media' and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists(select 1 from public.stories s where s.id::text = (storage.foldername(name))[2] and s.author_id = (select auth.uid()) and s.expires_at > now()));
create policy stories_media_delete_own on storage.objects for delete to authenticated
using (bucket_id = 'stories-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
