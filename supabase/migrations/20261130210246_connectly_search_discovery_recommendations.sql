
-- Connectly Milestone 17: Search, Discovery and Recommendations
-- Search is executed as the signed-in caller. Existing RLS policies remain the
-- source of truth for posts, Moments, profiles and community visibility.

create extension if not exists pg_trgm with schema extensions;
grant usage on schema extensions to authenticated;

create table if not exists public.discovery_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  profile_searchable boolean not null default true,
  recommendations_enabled boolean not null default true,
  search_history_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.discovery_settings enable row level security;
drop policy if exists discovery_settings_read_own on public.discovery_settings;
create policy discovery_settings_read_own on public.discovery_settings
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists discovery_settings_insert_own on public.discovery_settings;
create policy discovery_settings_insert_own on public.discovery_settings
  for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists discovery_settings_update_own on public.discovery_settings;
create policy discovery_settings_update_own on public.discovery_settings
  for update to authenticated using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
grant select, insert, update on public.discovery_settings to authenticated;

create table if not exists public.search_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  query_text text not null check (char_length(btrim(query_text)) between 2 and 100),
  created_at timestamptz not null default now()
);
create index if not exists search_history_user_created_idx
  on public.search_history(user_id, created_at desc);
alter table public.search_history enable row level security;
drop policy if exists search_history_read_own on public.search_history;
create policy search_history_read_own on public.search_history
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists search_history_insert_own on public.search_history;
create policy search_history_insert_own on public.search_history
  for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists search_history_delete_own on public.search_history;
create policy search_history_delete_own on public.search_history
  for delete to authenticated using (user_id = (select auth.uid()));
grant select, insert, delete on public.search_history to authenticated;

create table if not exists public.creator_recommendation_feedback (
  user_id uuid not null references auth.users(id) on delete cascade,
  creator_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null default 'not_interested'
    check (reason in ('not_interested','already_known')),
  created_at timestamptz not null default now(),
  primary key(user_id, creator_id)
);
alter table public.creator_recommendation_feedback enable row level security;
drop policy if exists creator_feedback_read_own on public.creator_recommendation_feedback;
create policy creator_feedback_read_own on public.creator_recommendation_feedback
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists creator_feedback_insert_own on public.creator_recommendation_feedback;
create policy creator_feedback_insert_own on public.creator_recommendation_feedback
  for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists creator_feedback_delete_own on public.creator_recommendation_feedback;
create policy creator_feedback_delete_own on public.creator_recommendation_feedback
  for delete to authenticated using (user_id = (select auth.uid()));
grant select, insert, delete on public.creator_recommendation_feedback to authenticated;

-- A normalized, owner-scoped hashtag index for feed posts.
create table if not exists public.post_hashtags (
  post_id uuid not null references public.posts(id) on delete cascade,
  tag text not null check (tag ~ '^[a-z0-9_]{1,40}$'),
  created_at timestamptz not null default now(),
  primary key(post_id, tag)
);
create index if not exists post_hashtags_tag_post_idx on public.post_hashtags(tag, post_id);
alter table public.post_hashtags enable row level security;
drop policy if exists post_hashtags_read_visible on public.post_hashtags;
create policy post_hashtags_read_visible on public.post_hashtags
  for select to authenticated using (
    exists (select 1 from public.posts p where p.id = post_id)
  );
drop policy if exists post_hashtags_insert_own on public.post_hashtags;
create policy post_hashtags_insert_own on public.post_hashtags
  for insert to authenticated with check (
    exists (select 1 from public.posts p where p.id = post_id and p.author_id = (select auth.uid()))
  );
drop policy if exists post_hashtags_delete_own on public.post_hashtags;
create policy post_hashtags_delete_own on public.post_hashtags
  for delete to authenticated using (
    exists (select 1 from public.posts p where p.id = post_id and p.author_id = (select auth.uid()))
  );
grant select, insert, delete on public.post_hashtags to authenticated;

create or replace function public.sync_post_hashtags()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_catalog
as $$
begin
  delete from public.post_hashtags where post_id = new.id;
  insert into public.post_hashtags(post_id, tag)
  select new.id, lower(matches.match[2])
  from regexp_matches(coalesce(new.body, ''), '(^|[^A-Za-z0-9_])#([A-Za-z0-9_]{1,40})', 'g') as matches(match)
  on conflict (post_id, tag) do nothing;
  return new;
end;
$$;
drop trigger if exists posts_sync_hashtags on public.posts;
create trigger posts_sync_hashtags
  after insert or update of body on public.posts
  for each row execute function public.sync_post_hashtags();
revoke all on function public.sync_post_hashtags() from public, anon, authenticated;

-- Generated full-text vectors and GIN/trigram indexes keep search on Postgres
-- and avoid an external paid search service.
alter table public.profiles
  add column if not exists discovery_search_vector tsvector
  generated always as (
    setweight(to_tsvector('simple', coalesce(username, '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(display_name, '')), 'B') ||
    setweight(to_tsvector('simple', coalesce(bio, '')), 'C')
  ) stored;
create index if not exists profiles_discovery_search_gin
  on public.profiles using gin(discovery_search_vector);
create index if not exists profiles_username_prefix_idx
  on public.profiles(lower(username) text_pattern_ops);
create index if not exists profiles_username_trgm_idx
  on public.profiles using gin(lower(username) extensions.gin_trgm_ops);
create index if not exists profiles_display_name_trgm_idx
  on public.profiles using gin(lower(display_name) extensions.gin_trgm_ops);

alter table public.posts
  add column if not exists discovery_search_vector tsvector
  generated always as (
    setweight(to_tsvector('simple', coalesce(body, '')), 'A')
  ) stored;
create index if not exists posts_discovery_search_gin
  on public.posts using gin(discovery_search_vector);
create index if not exists posts_body_trgm_idx
  on public.posts using gin(lower(body) extensions.gin_trgm_ops);

alter table public.moments
  add column if not exists discovery_search_vector tsvector
  generated always as (
    setweight(to_tsvector('simple', coalesce(caption, '')), 'A')
  ) stored;
create index if not exists moments_discovery_search_gin
  on public.moments using gin(discovery_search_vector);
create index if not exists moments_caption_trgm_idx
  on public.moments using gin(lower(caption) extensions.gin_trgm_ops);

alter table public.communities
  add column if not exists discovery_search_vector tsvector
  generated always as (
    setweight(to_tsvector('simple', coalesce(name, '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(description, '')), 'B')
  ) stored;
create index if not exists communities_discovery_search_gin
  on public.communities using gin(discovery_search_vector);
create index if not exists communities_name_trgm_idx
  on public.communities using gin(lower(name) extensions.gin_trgm_ops);

create or replace function public.connectly_search(
  p_query text,
  p_category text default 'all',
  p_limit integer default 20,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security invoker
set search_path = public, extensions, pg_catalog
as $$
declare
  v_uid uuid := (select auth.uid());
  v_query text := lower(btrim(coalesce(p_query, '')));
  v_tag text;
  v_tsquery tsquery;
  v_limit integer := greatest(1, least(coalesce(p_limit, 20), 30));
  v_offset integer := greatest(0, least(coalesce(p_offset, 0), 500));
  v_each integer;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if p_category not in ('all','users','posts','moments','hashtags','communities') then
    raise exception 'Unsupported search category' using errcode = '22023';
  end if;
  if char_length(v_query) < 2 or char_length(v_query) > 100 then
    return jsonb_build_object('query', v_query, 'category', p_category,
      'users','[]'::jsonb,'posts','[]'::jsonb,'moments','[]'::jsonb,
      'hashtags','[]'::jsonb,'communities','[]'::jsonb);
  end if;
  v_tag := regexp_replace(v_query, '^#', '');
  v_tsquery := plainto_tsquery('simple', v_query);
  v_each := case when p_category = 'all' then 5 else v_limit end;

  -- History is private, optional, and only records searches initiated by this
  -- signed-in user. Message and Journal searches are not part of this engine.
  if v_offset = 0 and coalesce((
    select s.search_history_enabled from public.discovery_settings s
    where s.user_id = v_uid
  ), true) and not exists (
    select 1 from public.search_history h
    where h.user_id = v_uid
      and lower(h.query_text) = lower(btrim(p_query))
      and h.created_at > now() - interval '5 minutes'
  ) then
    insert into public.search_history(user_id, query_text)
    values (v_uid, left(btrim(p_query), 100));
    delete from public.search_history h
    where h.user_id = v_uid
      and h.id not in (
        select recent.id from public.search_history recent
        where recent.user_id = v_uid
        order by recent.created_at desc, recent.id desc
        offset 30
      );
  end if;

  select jsonb_build_object(
    'query', v_query,
    'category', p_category,
    'users', case when p_category in ('all','users') then coalesce((
      select jsonb_agg(q.item order by q.score desc, q.username)
      from (
        select jsonb_build_object(
          'id', p.id, 'username', p.username, 'display_name', p.display_name,
          'avatar_path', p.avatar_path, 'is_verified', p.is_verified,
          'is_private', p.is_private
        ) as item,
        (case when lower(coalesce(p.username,'')) = regexp_replace(v_query, '^@', '') then 100 else 0 end
          + case when lower(coalesce(p.username,'')) like regexp_replace(v_query, '^@', '') || '%' then 30 else 0 end
          + extensions.similarity(lower(coalesce(p.username,'')), regexp_replace(v_query, '^@', '')) * 20
          + extensions.similarity(lower(coalesce(p.display_name,'')), v_query) * 10) as score,
        coalesce(p.username,'') as username
        from public.profiles p
        where p.id <> v_uid
          and coalesce((select ds.profile_searchable from public.discovery_settings ds where ds.user_id=p.id), true)
          and (
            p.discovery_search_vector @@ v_tsquery
            or lower(coalesce(p.username,'')) like regexp_replace(v_query, '^@', '') || '%'
            or lower(coalesce(p.username,'')) OPERATOR(extensions.%) regexp_replace(v_query, '^@', '')
            or lower(coalesce(p.display_name,'')) OPERATOR(extensions.%) v_query
          )
        order by score desc, p.username
        limit v_each offset v_offset
      ) q
    ), '[]'::jsonb) else '[]'::jsonb end,
    'posts', case when p_category in ('all','posts') then coalesce((
      select jsonb_agg(q.item order by q.score desc, q.created_at desc)
      from (
        select jsonb_build_object(
          'id', p.id, 'author_id', p.author_id, 'body', p.body,
          'visibility', p.visibility, 'created_at', p.created_at,
          'profiles', jsonb_build_object('id', pr.id, 'username', pr.username,
            'display_name', pr.display_name, 'avatar_path', pr.avatar_path,
            'is_verified', pr.is_verified)
        ) as item,
        ts_rank(p.discovery_search_vector, v_tsquery) * 10
          + extensions.similarity(lower(p.body), v_query) * 2 as score,
        p.created_at
        from public.posts p
        join public.profiles pr on pr.id = p.author_id
        where p.discovery_search_vector @@ v_tsquery
          or lower(p.body) OPERATOR(extensions.%) v_query
          or exists (select 1 from public.post_hashtags ph
            where ph.post_id=p.id and ph.tag like v_tag || '%')
        order by score desc, p.created_at desc, p.id desc
        limit v_each offset v_offset
      ) q
    ), '[]'::jsonb) else '[]'::jsonb end,
    'moments', case when p_category in ('all','moments') then coalesce((
      select jsonb_agg(q.item order by q.score desc, q.created_at desc)
      from (
        select jsonb_build_object(
          'id', m.id, 'creator_id', m.creator_id, 'caption', m.caption,
          'media_type', m.media_type, 'storage_path', m.storage_path,
          'mime_type', m.mime_type, 'visibility', m.visibility,
          'soundtrack', m.soundtrack, 'created_at', m.created_at,
          'like_count', m.like_count, 'comment_count', m.comment_count,
          'profiles', jsonb_build_object('id', pr.id, 'username', pr.username,
            'display_name', pr.display_name, 'avatar_path', pr.avatar_path,
            'is_verified', pr.is_verified)
        ) as item,
        ts_rank(m.discovery_search_vector, v_tsquery) * 10
          + extensions.similarity(lower(m.caption), v_query) * 2 as score,
        m.created_at
        from public.moments m
        join public.profiles pr on pr.id = m.creator_id
        where (m.discovery_search_vector @@ v_tsquery
          or lower(m.caption) OPERATOR(extensions.%) v_query
          or exists (select 1 from public.moment_hashtags mh
            where mh.moment_id=m.id and mh.tag like v_tag || '%'))
        order by score desc, m.created_at desc, m.id desc
        limit v_each offset v_offset
      ) q
    ), '[]'::jsonb) else '[]'::jsonb end,
    'hashtags', case when p_category in ('all','hashtags') then coalesce((
      select jsonb_agg(q.item order by q.content_count desc, q.tag)
      from (
        select h.tag,
          jsonb_build_object('tag', h.tag, 'content_count', h.content_count) as item
        from (
          select combined.tag, count(distinct combined.content_key)::integer as content_count
          from (
            select ph.tag, ('p:' || p.id::text) as content_key
            from public.post_hashtags ph
            join public.posts p on p.id=ph.post_id
            where ph.tag like v_tag || '%'
            union all
            select mh.tag, ('m:' || m.id::text) as content_key
            from public.moment_hashtags mh
            join public.moments m on m.id=mh.moment_id
            where mh.tag like v_tag || '%'
          ) combined
          group by combined.tag
        ) h
        order by h.content_count desc, h.tag
        limit v_each offset v_offset
      ) q
    ), '[]'::jsonb) else '[]'::jsonb end,
    'communities', case when p_category in ('all','communities') then coalesce((
      select jsonb_agg(q.item order by q.score desc, q.created_at desc)
      from (
        select jsonb_build_object(
          'id', c.id, 'name', c.name, 'slug', c.slug,
          'description', c.description, 'avatar_path', c.avatar_path,
          'banner_path', c.banner_path, 'privacy', c.privacy,
          'member_count', (select count(*)::integer from public.community_members cm
            where cm.community_id=c.id and cm.status='active')
        ) as item,
        ts_rank(c.discovery_search_vector, v_tsquery) * 10
          + extensions.similarity(lower(c.name), v_query) * 2 as score,
        c.created_at
        from public.communities c
        where c.privacy='public' and c.discoverable=true
          and (c.discovery_search_vector @@ v_tsquery
            or lower(c.name) OPERATOR(extensions.%) v_query)
        order by score desc, c.created_at desc, c.id
        limit v_each offset v_offset
      ) q
    ), '[]'::jsonb) else '[]'::jsonb end
  ) into v_result;

  return v_result;
end;
$$;

revoke all on function public.connectly_search(text,text,integer,integer) from public, anon;
grant execute on function public.connectly_search(text,text,integer,integer) to authenticated;

create or replace function public.connectly_discovery_home()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions, pg_catalog
as $$
declare
  v_uid uuid := (select auth.uid());
  v_trending jsonb := '[]'::jsonb;
  v_creators jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  with visible_tags as (
    select ph.tag, ('p:' || p.id::text) as content_key, p.author_id as creator_id
    from public.post_hashtags ph
    join public.posts p on p.id=ph.post_id
    where p.created_at >= now() - interval '7 days'
    union all
    select mh.tag, ('m:' || m.id::text) as content_key, m.creator_id
    from public.moment_hashtags mh
    join public.moments m on m.id=mh.moment_id
    where m.created_at >= now() - interval '7 days'
  ), tag_stats as (
    select tag, count(distinct content_key)::integer as content_count,
      count(distinct creator_id)::integer as creator_count
    from visible_tags
    group by tag
    having count(distinct content_key) >= 3 and count(distinct creator_id) >= 2
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'tag', tag, 'content_count', content_count, 'creator_count', creator_count,
    'window_days', 7
  ) order by content_count desc, creator_count desc, tag), '[]'::jsonb)
  into v_trending
  from (select * from tag_stats order by content_count desc, creator_count desc, tag limit 12) t;

  if coalesce((select ds.recommendations_enabled from public.discovery_settings ds
      where ds.user_id=v_uid), true) then
    select coalesce(jsonb_agg(q.item order by q.score desc, q.username), '[]'::jsonb)
    into v_creators
    from (
      select jsonb_build_object(
        'id', p.id, 'username', p.username, 'display_name', p.display_name,
        'avatar_path', p.avatar_path, 'is_verified', p.is_verified,
        'mutual_count', mutuals.count, 'follower_count', followers.count
      ) as item,
      (mutuals.count * 5.0 + ln(followers.count + 1.0)) as score,
      coalesce(p.username,'') as username
      from public.profiles p
      cross join lateral (
        select count(*)::integer as count
        from public.user_follows mine
        join public.user_follows their on their.follower_id=mine.followed_id
        where mine.follower_id=v_uid and mine.status='accepted'
          and their.followed_id=p.id and their.status='accepted'
      ) mutuals
      cross join lateral (
        select count(*)::integer as count
        from public.user_follows f
        where f.followed_id=p.id and f.status='accepted'
      ) followers
      where p.id <> v_uid
        and not p.is_private
        and coalesce((select ds.profile_searchable from public.discovery_settings ds where ds.user_id=p.id), true)
        and coalesce((select ds.recommendations_enabled from public.discovery_settings ds where ds.user_id=p.id), true)
        and not private.is_blocked_between(p.id)
        and not exists (select 1 from public.user_follows f
          where f.follower_id=v_uid and f.followed_id=p.id)
        and not exists (select 1 from public.creator_recommendation_feedback cf
          where cf.user_id=v_uid and cf.creator_id=p.id)
      order by score desc, p.username
      limit 12
    ) q;
  end if;

  return jsonb_build_object('trending',v_trending,'creators',v_creators);
end;
$$;
revoke all on function public.connectly_discovery_home() from public, anon;
grant execute on function public.connectly_discovery_home() to authenticated;
