create table public.posts (
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references public.profiles(id) on delete cascade,
 body text not null default '',
 visibility text not null default 'public' check (visibility in ('public','followers')),
 shared_post_id uuid references public.posts(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 constraint posts_body_length check (char_length(body) <= 5000)
);
create index posts_created_id_idx on public.posts(created_at desc,id desc);
create index posts_author_created_idx on public.posts(author_id,created_at desc,id desc);
create index posts_shared_post_idx on public.posts(shared_post_id) where shared_post_id is not null;

create table public.post_media (
 id uuid primary key default gen_random_uuid(),
 post_id uuid not null references public.posts(id) on delete cascade,
 storage_path text not null unique,
 media_type text not null check(media_type in ('image','video')),
 mime_type text not null,
 file_size_bytes bigint not null check(file_size_bytes > 0 and file_size_bytes <= 52428800),
 width integer, height integer, duration_ms integer,
 position smallint not null default 0 check(position between 0 and 9),
 created_at timestamptz not null default now(),
 unique(post_id,position)
);
create index post_media_post_position_idx on public.post_media(post_id,position);

create table public.post_reactions (
 post_id uuid not null references public.posts(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 reaction text not null default 'like' check(reaction in ('like','love','laugh','wow','sad','angry')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 primary key(post_id,user_id)
);
create index post_reactions_user_idx on public.post_reactions(user_id,created_at desc);

create table public.post_comments (
 id uuid primary key default gen_random_uuid(),
 post_id uuid not null references public.posts(id) on delete cascade,
 author_id uuid not null references public.profiles(id) on delete cascade,
 parent_comment_id uuid references public.post_comments(id) on delete cascade,
 body text not null check(char_length(btrim(body)) between 1 and 2000),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index post_comments_post_created_idx on public.post_comments(post_id,created_at asc);
create index post_comments_parent_created_idx on public.post_comments(parent_comment_id,created_at asc);
create index post_comments_author_idx on public.post_comments(author_id,created_at desc);

create table public.saved_posts (
 user_id uuid not null references public.profiles(id) on delete cascade,
 post_id uuid not null references public.posts(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(user_id,post_id)
);
create index saved_posts_post_idx on public.saved_posts(post_id);

create or replace function private.can_view_post(target_author_id uuid, target_visibility text)
returns boolean language sql stable security definer set search_path = '' as $$
 select
  (select auth.uid()) is not null
  and not exists (
   select 1 from public.user_blocks b
   where (b.blocker_id=target_author_id and b.blocked_id=(select auth.uid()))
      or (b.blocker_id=(select auth.uid()) and b.blocked_id=target_author_id)
  )
  and (
   target_author_id=(select auth.uid())
   or (
    not exists(select 1 from public.profiles p where p.id=target_author_id and p.is_private)
    and target_visibility='public'
   )
   or exists(select 1 from public.user_follows f
     where f.follower_id=(select auth.uid()) and f.followed_id=target_author_id and f.status='accepted')
  );
$$;
revoke all on function private.can_view_post(uuid,text) from public,anon;
grant execute on function private.can_view_post(uuid,text) to authenticated;

alter table public.posts enable row level security;
alter table public.post_media enable row level security;
alter table public.post_reactions enable row level security;
alter table public.post_comments enable row level security;
alter table public.saved_posts enable row level security;

create policy posts_read_visible on public.posts for select to authenticated
using(private.can_view_post(author_id,visibility));
create policy posts_insert_own on public.posts for insert to authenticated
with check(author_id=(select auth.uid()) and (shared_post_id is null or exists(select 1 from public.posts p where p.id=shared_post_id and private.can_view_post(p.author_id,p.visibility))));
create policy posts_update_own on public.posts for update to authenticated
using(author_id=(select auth.uid())) with check(author_id=(select auth.uid()));
create policy posts_delete_own on public.posts for delete to authenticated using(author_id=(select auth.uid()));

create policy post_media_read_visible on public.post_media for select to authenticated
using(exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility)));
create policy post_media_insert_own on public.post_media for insert to authenticated
with check(exists(select 1 from public.posts p where p.id=post_id and p.author_id=(select auth.uid())));
create policy post_media_delete_own on public.post_media for delete to authenticated
using(exists(select 1 from public.posts p where p.id=post_id and p.author_id=(select auth.uid())));

create policy post_reactions_read_visible on public.post_reactions for select to authenticated
using(exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility)));
create policy post_reactions_insert_own on public.post_reactions for insert to authenticated
with check(user_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility)));
create policy post_reactions_update_own on public.post_reactions for update to authenticated
using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy post_reactions_delete_own on public.post_reactions for delete to authenticated using(user_id=(select auth.uid()));

create policy post_comments_read_visible on public.post_comments for select to authenticated
using(exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility)));
create policy post_comments_insert_own on public.post_comments for insert to authenticated
with check(author_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility))
 and (parent_comment_id is null or exists(select 1 from public.post_comments c where c.id=parent_comment_id and c.post_id=post_id)));
create policy post_comments_update_own on public.post_comments for update to authenticated
using(author_id=(select auth.uid())) with check(author_id=(select auth.uid()));
create policy post_comments_delete_own on public.post_comments for delete to authenticated using(author_id=(select auth.uid()));

create policy saved_posts_read_own on public.saved_posts for select to authenticated using(user_id=(select auth.uid()));
create policy saved_posts_insert_own on public.saved_posts for insert to authenticated
with check(user_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_view_post(p.author_id,p.visibility)));
create policy saved_posts_delete_own on public.saved_posts for delete to authenticated using(user_id=(select auth.uid()));

grant select,insert,update,delete on public.posts to authenticated;
grant select,insert,delete on public.post_media to authenticated;
grant select,insert,update,delete on public.post_reactions to authenticated;
grant select,insert,update,delete on public.post_comments to authenticated;
grant select,insert,delete on public.saved_posts to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('feed-media','feed-media',true,52428800,array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm'])
on conflict(id) do update set public=true,file_size_limit=52428800,allowed_mime_types=excluded.allowed_mime_types;
create policy feed_media_public_read on storage.objects for select to public using(bucket_id='feed-media');
create policy feed_media_insert_own on storage.objects for insert to authenticated
with check(bucket_id='feed-media' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy feed_media_delete_own on storage.objects for delete to authenticated
using(bucket_id='feed-media' and (storage.foldername(name))[1]=(select auth.uid())::text);

create or replace view public.feed_post_stats with (security_invoker=true) as
select p.id as post_id,
 (select count(*) from public.post_reactions r where r.post_id=p.id) as reaction_count,
 (select count(*) from public.post_comments c where c.post_id=p.id) as comment_count,
 (select count(*) from public.posts s where s.shared_post_id=p.id) as share_count,
 (extract(epoch from (now()-p.created_at))/3600.0) as age_hours,
 (
  ln(1 + (select count(*) from public.post_reactions r where r.post_id=p.id))*2.0
  + ln(1 + (select count(*) from public.post_comments c where c.post_id=p.id))*2.5
  + ln(1 + (select count(*) from public.posts s where s.shared_post_id=p.id))*1.5
  + case when p.created_at > now()-interval '24 hours' then 2.0 else 0.0 end
 ) as ranking_score
from public.posts p;
grant select on public.feed_post_stats to authenticated;
