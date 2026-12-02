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
        and (mutuals.count > 0 or followers.count > 0)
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
