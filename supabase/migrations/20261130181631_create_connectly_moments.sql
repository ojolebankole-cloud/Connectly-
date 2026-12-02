create table public.moments (
 id uuid primary key default gen_random_uuid(), creator_id uuid not null references public.profiles(id) on delete cascade,
 caption text not null default '' check (char_length(caption)<=2200), media_type text not null check(media_type in ('video','photo')),
 storage_path text not null unique, mime_type text not null, file_size_bytes bigint not null check(file_size_bytes>0 and file_size_bytes<=104857600),
 visibility text not null default 'public' check(visibility in ('public','followers')),
 moderation_status text not null default 'visible' check(moderation_status in ('visible','limited','removed')),
 moderation_note text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 like_count integer not null default 0 check(like_count>=0), comment_count integer not null default 0 check(comment_count>=0), share_count integer not null default 0 check(share_count>=0), view_count bigint not null default 0 check(view_count>=0)
);
create index moments_created_idx on public.moments(created_at desc,id desc) where moderation_status='visible';
create index moments_creator_idx on public.moments(creator_id,created_at desc);
create index moments_trending_idx on public.moments((like_count*3+comment_count*4+share_count*5+view_count/20),created_at desc) where moderation_status='visible';
create table public.moment_hashtags(moment_id uuid not null references public.moments(id) on delete cascade, tag text not null check(tag ~ '^[a-z0-9_]{1,40}$'), primary key(moment_id,tag));
create index moment_hashtags_tag_idx on public.moment_hashtags(tag,moment_id);
create table public.moment_mentions(moment_id uuid not null references public.moments(id) on delete cascade, mentioned_user_id uuid not null references public.profiles(id) on delete cascade, primary key(moment_id,mentioned_user_id));
create table public.moment_likes(moment_id uuid not null references public.moments(id) on delete cascade,user_id uuid not null references public.profiles(id) on delete cascade,created_at timestamptz not null default now(),primary key(moment_id,user_id));
create table public.moment_comments(id uuid primary key default gen_random_uuid(),moment_id uuid not null references public.moments(id) on delete cascade,author_id uuid not null references public.profiles(id) on delete cascade,body text not null check(char_length(btrim(body)) between 1 and 1000),created_at timestamptz not null default now());
create index moment_comments_idx on public.moment_comments(moment_id,created_at desc);
create table public.moment_bookmarks(moment_id uuid not null references public.moments(id) on delete cascade,user_id uuid not null references public.profiles(id) on delete cascade,created_at timestamptz not null default now(),primary key(moment_id,user_id));
create table public.moment_reports(id uuid primary key default gen_random_uuid(),moment_id uuid not null references public.moments(id) on delete cascade,reporter_id uuid not null references public.profiles(id) on delete cascade,reason text not null check(reason in ('spam','nudity','violence','harassment','hate','misinformation','copyright','other')),details text not null default '' check(char_length(details)<=1000),status text not null default 'open' check(status in ('open','reviewed','actioned','dismissed')),created_at timestamptz not null default now(),unique(moment_id,reporter_id));

create or replace function private.can_view_moment(mid uuid, owner_id uuid, audience text, status text)
returns boolean language sql stable security definer set search_path='' as $$
 select (select auth.uid()) is not null and status='visible' and not exists(select 1 from public.user_blocks b where (b.blocker_id=owner_id and b.blocked_id=(select auth.uid())) or (b.blocker_id=(select auth.uid()) and b.blocked_id=owner_id)) and (owner_id=(select auth.uid()) or (audience='public' and not exists(select 1 from public.profiles p where p.id=owner_id and p.is_private)) or exists(select 1 from public.user_follows f where f.follower_id=(select auth.uid()) and f.followed_id=owner_id and f.status='accepted'));
$$;
revoke all on function private.can_view_moment(uuid,uuid,text,text) from public,anon; grant execute on function private.can_view_moment(uuid,uuid,text,text) to authenticated;

alter table public.moments enable row level security; alter table public.moment_hashtags enable row level security; alter table public.moment_mentions enable row level security; alter table public.moment_likes enable row level security; alter table public.moment_comments enable row level security; alter table public.moment_bookmarks enable row level security; alter table public.moment_reports enable row level security;
create policy moments_read on public.moments for select to authenticated using(private.can_view_moment(id,creator_id,visibility,moderation_status));
create policy moments_insert on public.moments for insert to authenticated with check(creator_id=(select auth.uid()) and moderation_status='visible' and like_count=0 and comment_count=0 and share_count=0 and view_count=0);
create policy moments_update on public.moments for update to authenticated using(creator_id=(select auth.uid())) with check(creator_id=(select auth.uid()));
create policy moments_delete on public.moments for delete to authenticated using(creator_id=(select auth.uid()));
create policy moment_hashtags_read on public.moment_hashtags for select to authenticated using(exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_hashtags_insert on public.moment_hashtags for insert to authenticated with check(exists(select 1 from public.moments m where m.id=moment_id and m.creator_id=(select auth.uid())));
create policy moment_mentions_read on public.moment_mentions for select to authenticated using(exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_mentions_insert on public.moment_mentions for insert to authenticated with check(exists(select 1 from public.moments m where m.id=moment_id and m.creator_id=(select auth.uid())));
create policy moment_likes_read on public.moment_likes for select to authenticated using(exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_likes_insert on public.moment_likes for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_likes_delete on public.moment_likes for delete to authenticated using(user_id=(select auth.uid()));
create policy moment_comments_read on public.moment_comments for select to authenticated using(exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_comments_insert on public.moment_comments for insert to authenticated with check(author_id=(select auth.uid()) and exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_comments_delete on public.moment_comments for delete to authenticated using(author_id=(select auth.uid()) or exists(select 1 from public.moments m where m.id=moment_id and m.creator_id=(select auth.uid())));
create policy moment_bookmarks_self on public.moment_bookmarks for all to authenticated using(user_id=(select auth.uid()) and exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status))) with check(user_id=(select auth.uid()) and exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_reports_insert on public.moment_reports for insert to authenticated with check(reporter_id=(select auth.uid()) and exists(select 1 from public.moments m where m.id=moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moment_reports_own_read on public.moment_reports for select to authenticated using(reporter_id=(select auth.uid()));
revoke all on public.moments,public.moment_hashtags,public.moment_mentions,public.moment_likes,public.moment_comments,public.moment_bookmarks,public.moment_reports from public,anon,authenticated;
grant select,insert,update,delete on public.moments to authenticated;
grant select,insert on public.moment_hashtags,public.moment_mentions to authenticated;
grant select,insert,delete on public.moment_likes to authenticated;
grant select,insert,delete on public.moment_comments to authenticated;
grant select,insert,delete on public.moment_bookmarks to authenticated;
grant select,insert on public.moment_reports to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('moments-media','moments-media',false,104857600,array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','video/webm']) on conflict(id) do update set public=false,file_size_limit=104857600,allowed_mime_types=excluded.allowed_mime_types;
create policy moments_media_read on storage.objects for select to authenticated using(bucket_id='moments-media' and exists(select 1 from public.moments m where m.storage_path=name and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)));
create policy moments_media_insert on storage.objects for insert to authenticated with check(bucket_id='moments-media' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy moments_media_delete on storage.objects for delete to authenticated using(bucket_id='moments-media' and (storage.foldername(name))[1]=(select auth.uid())::text);

create or replace function private.sync_moment_counters() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='moment_likes' then
  if tg_op='INSERT' then update public.moments set like_count=like_count+1 where id=new.moment_id; return new; else update public.moments set like_count=greatest(0,like_count-1) where id=old.moment_id; return old; end if;
 elsif tg_table_name='moment_comments' then
  if tg_op='INSERT' then update public.moments set comment_count=comment_count+1 where id=new.moment_id; return new; else update public.moments set comment_count=greatest(0,comment_count-1) where id=old.moment_id; return old; end if;
 end if; return null;
end; $$;
revoke all on function private.sync_moment_counters() from public,anon,authenticated;
create trigger moment_like_count after insert or delete on public.moment_likes for each row execute function private.sync_moment_counters();
create trigger moment_comment_count after insert or delete on public.moment_comments for each row execute function private.sync_moment_counters();
create or replace function private.increment_moment_view_count(target_moment_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin if (select auth.uid()) is null then raise exception 'Authentication required'; end if; if not exists(select 1 from public.moments m where m.id=target_moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)) then raise exception 'Moment unavailable'; end if; update public.moments set view_count=view_count+1 where id=target_moment_id; end; $$;
create or replace function private.increment_moment_share_count(target_moment_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin if (select auth.uid()) is null then raise exception 'Authentication required'; end if; if not exists(select 1 from public.moments m where m.id=target_moment_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status)) then raise exception 'Moment unavailable'; end if; update public.moments set share_count=share_count+1 where id=target_moment_id; end; $$;
revoke all on function private.increment_moment_view_count(uuid),private.increment_moment_share_count(uuid) from public,anon,authenticated;
create or replace function public.increment_moment_view_count(target_moment_id uuid) returns void language sql security definer set search_path='' as $$ select private.increment_moment_view_count(target_moment_id); $$;
create or replace function public.increment_moment_share_count(target_moment_id uuid) returns void language sql security definer set search_path='' as $$ select private.increment_moment_share_count(target_moment_id); $$;
revoke all on function public.increment_moment_view_count(uuid),public.increment_moment_share_count(uuid) from public,anon; grant execute on function public.increment_moment_view_count(uuid),public.increment_moment_share_count(uuid) to authenticated;
